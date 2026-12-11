import Foundation
import AppKit
import Security
import CryptoKit
import Network

struct PlanAccount: Codable, Identifiable {
    var id: String { client }
    let client: String, subject: String, email: String
    var access: String, refresh: String, identity: String, expiry: Date
}
struct PlanModel: Identifiable { let id: String; let name: String }
private func planError(_ message: String) -> ActionError { ActionError(message: message) }
private extension Data {
    var base64url: String { base64EncodedString().replacingOccurrences(of:"+",with:"-").replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:"=",with:"") }
    init?(url64: String) { var s = url64.replacingOccurrences(of:"-",with:"+").replacingOccurrences(of:"_",with:"/"); s += String(repeating:"=",count:(4-s.count%4)%4); self.init(base64Encoded:s) }
}
// All callback state is confined to a serial queue; listener is bound to IPv4 loopback only.
private final class PlanCallback {
    let queue = DispatchQueue(label:"local.lulu.oauth.callback")
    let listener: NWListener
    let state: String
    private var completion: CheckedContinuation<[String:String],Error>?
    private var ready: CheckedContinuation<UInt16,Error>?
    private var result: Result<[String:String],Error>?
    init(state: String) throws {
        self.state = state
        let p = NWParameters.tcp
        p.requiredLocalEndpoint = .hostPort(host:"127.0.0.1",port:.any)
        listener = try NWListener(using:p)
    }
    func start() async throws -> UInt16 {
        try await withCheckedThrowingContinuation { cont in
            queue.async {
                self.ready = cont
                self.listener.stateUpdateHandler = { [weak self] status in
                    guard let self = self else { return }
                    switch status {
                    case .ready: if let port = self.listener.port?.rawValue { self.ready?.resume(returning:port); self.ready = nil }
                    case .failed, .cancelled: self.ready?.resume(throwing:planError("OAuth callback listener stopped.")); self.ready = nil; self.finish(.failure(planError("OAuth callback listener stopped.")))
                    default: break
                    }
                }
                self.listener.newConnectionHandler = { [weak self] conn in guard let self = self else { conn.cancel(); return }; conn.start(queue:self.queue); self.read(conn,Data()) }
                self.listener.start(queue:self.queue)
                self.queue.asyncAfter(deadline:.now()+300) { [weak self] in self?.finish(.failure(planError("Sign-in timed out."))) }
            }
        }
    }
    func wait() async throws -> [String:String] { try await withCheckedThrowingContinuation { cont in queue.async { if let result = self.result { cont.resume(with:result) } else { self.completion = cont } } } }
    func cancel() { queue.async { self.finish(.failure(planError("Sign-in cancelled."))) } }
    private func finish(_ r: Result<[String:String],Error>) { guard result == nil else { return }; result = r; completion?.resume(with:r); completion = nil; listener.cancel() }
    private func read(_ conn:NWConnection,_ previous:Data) {
        conn.receive(minimumIncompleteLength:1,maximumLength:8192) { [weak self] data,_,done,error in
            guard let self = self else { conn.cancel(); return }; var buffer = previous; if let data = data { buffer.append(data) }
            guard buffer.count <= 16384, error == nil else { conn.cancel(); return }
            guard let text = String(data:buffer,encoding:.utf8), text.contains("\r\n\r\n") else { if done { conn.cancel() } else { self.read(conn,buffer) }; return }
            let parts = text.components(separatedBy:"\r\n").first?.split(separator:" ") ?? []
            var values:[String:String] = [:]; var valid = false
            if parts.count == 3, parts[0] == "GET", parts[1].hasPrefix("/auth/callback?"), let u = URLComponents(string:"http://127.0.0.1"+String(parts[1])), u.path == "/auth/callback" {
                var duplicate = false
                for item in u.queryItems ?? [] { if values[item.name] != nil { duplicate = true }; values[item.name] = item.value ?? "" }
                valid = !duplicate && values["state"] == self.state && self.result == nil
            }
            let body = valid ? "Return to LuLu AI Companion to finish sign-in." : "Invalid callback."
            let response = "HTTP/1.1 \(valid ? "200 OK" : "400 Bad Request")\r\nContent-Type: text/plain; charset=utf-8\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
            conn.send(content:Data(response.utf8),completion:.contentProcessed { _ in conn.cancel(); if valid { self.finish(.success(values)) } })
        }
    }
}
actor ChatGPTPlan {
    static let shared = ChatGPTPlan()
    private let storage = "chatgpt-plan-accounts-v1"
    private let resource = "https://api.openai.com/v1"
    private var working = false
    private var callback: PlanCallback?
    private var refreshTask: Task<PlanAccount,Error>?
    private func records() -> [PlanAccount] { (try? JSONDecoder().decode([PlanAccount].self,from:Data(Keychain.get(storage).utf8))) ?? [] }
    func accounts() -> [PlanAccount] { records().map { a in var b = a; b.access = ""; b.refresh = ""; b.identity = ""; return b } }
    private func save(_ a:PlanAccount) throws { var list = records(); list.removeAll{$0.client == a.client}; list.append(a); try Keychain.save(String(decoding:try JSONEncoder().encode(list),as:UTF8.self),provider:storage) }
    private func random() throws -> String { var bytes = [UInt8](repeating:0,count:32); guard SecRandomCopyBytes(kSecRandomDefault,bytes.count,&bytes) == errSecSuccess else { throw planError("Random generation failed.") }; return Data(bytes).base64url }
    private func request(_ url:String, form:[String:String]? = nil, bearer:String? = nil) async throws -> [String:Any] {
        var req = URLRequest(url:URL(string:url)!); req.timeoutInterval = 30
        if let bearer = bearer { req.setValue("Bearer \(bearer)",forHTTPHeaderField:"Authorization") }
        if let form = form { req.httpMethod = "POST"; req.setValue("application/x-www-form-urlencoded",forHTTPHeaderField:"Content-Type"); let allowed = CharacterSet(charactersIn:"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"); req.httpBody = Data(form.sorted{$0.key<$1.key}.map{ "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters:allowed) ?? "")" }.joined(separator:"&").utf8) }
        let config = URLSessionConfiguration.ephemeral; config.httpShouldSetCookies = false; config.urlCache = nil
        let session = URLSession(configuration:config,delegate:NoRedirect(),delegateQueue:nil); defer { session.finishTasksAndInvalidate() }
        Diagnostics.shared.add("Authentication", "ChatGPT request to \(req.url?.host == "auth.openai.com" ? "auth.openai.com" : "api.openai.com")")
        let (data,response) = try await session.data(for:req)
        Diagnostics.shared.add("Authentication", "HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0) · \(data.count) bytes", level: ((response as? HTTPURLResponse)?.statusCode ?? 0) >= 400 ? "Error" : "Info")
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { throw planError("ChatGPT request failed (HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)). Check sign-in, plan access and firewall.") }
        if data.isEmpty { return [:] }
        guard data.count < 2_000_000, let json = try JSONSerialization.jsonObject(with:data) as? [String:Any] else { throw planError("Invalid ChatGPT response.") }; return json
    }
    private func validate(_ jwt:String, client:String, nonce:String) async throws -> [String:Any] {
        let p = jwt.components(separatedBy:".")
        guard p.count == 3, let h = Data(url64:p[0]), let payload = Data(url64:p[1]), let sig = Data(url64:p[2]), let header = try JSONSerialization.jsonObject(with:h) as? [String:Any], header["alg"] as? String == "RS256", let kid = header["kid"] as? String, let claims = try JSONSerialization.jsonObject(with:payload) as? [String:Any] else { throw planError("Unsupported ID token.") }
        let jwks = try await request("https://auth.openai.com/.well-known/jwks.json")
        guard let key = (jwks["keys"] as? [[String:Any]])?.first(where:{$0["kid"] as? String == kid && $0["kty"] as? String == "RSA"}), let ns = key["n"] as? String, let es = key["e"] as? String, let n = Data(url64:ns), let e = Data(url64:es), n.count >= 256 else { throw planError("ID token signing key unavailable.") }
        func der(_ tag:UInt8,_ value:Data) -> Data { var out = Data([tag]); if value.count < 128 { out.append(UInt8(value.count)) } else { var len = value.count; var bytes:[UInt8] = []; while len > 0 { bytes.insert(UInt8(len & 255),at:0); len >>= 8 }; out.append(128 | UInt8(bytes.count)); out.append(contentsOf:bytes) }; out.append(value); return out }
        func integer(_ d:Data) -> Data { var v = Data(d.drop(while:{$0 == 0})); if v.isEmpty || (v.first! & 128) != 0 { v.insert(0,at:0) }; return der(2,v) }
        let attrs:[String:Any] = [kSecAttrKeyType as String:kSecAttrKeyTypeRSA,kSecAttrKeyClass as String:kSecAttrKeyClassPublic,kSecAttrKeySizeInBits as String:n.count*8]
        guard let publicKey = SecKeyCreateWithData(der(48,integer(n)+integer(e)) as CFData,attrs as CFDictionary,nil), SecKeyVerifySignature(publicKey,.rsaSignatureMessagePKCS1v15SHA256,Data((p[0]+"."+p[1]).utf8) as CFData,sig as CFData,nil) else { throw planError("ID token signature validation failed.") }
        let aud = (claims["aud"] as? [String]) ?? [claims["aud"] as? String ?? ""]
        guard claims["iss"] as? String == "https://auth.openai.com", aud.contains(client), (aud.count == 1 || claims["azp"] as? String == client), claims["nonce"] as? String == nonce, let exp = claims["exp"] as? Double, exp > Date().timeIntervalSince1970, let sub = claims["sub"] as? String, !sub.isEmpty else { throw planError("ID token claims validation failed.") }; return claims
    }
    func signIn(existing:String?) async throws -> String {
        guard !working, refreshTask == nil else { throw planError("Another account operation is in progress.") }; working = true; defer { working = false; callback?.cancel(); callback = nil }
        let old = records().first{$0.client == existing}; if existing != nil && old == nil { throw planError("Account not found.") }
        let state = try random(), nonce = try random(), verifier = try random()
        let defaults = UserDefaults.standard; let host = defaults.string(forKey:"planHostID") ?? "urn:uuid:"+UUID().uuidString.lowercased(); defaults.set(host,forKey:"planHostID")
        let cb = try PlanCallback(state:state); callback = cb; let port = try await cb.start(); let redirect = "http://127.0.0.1:\(port)/auth/callback"
        var query = ["client_id":old?.client ?? "dynamic_agent_client","ext_agent_host_id":host,"response_type":"code","redirect_uri":redirect,"scope":"openid profile email offline_access resource.invoke chatgpt.tokens.use.direct","resource":resource,"state":state,"nonce":nonce,"code_challenge_method":"S256","code_challenge":Data(SHA256.hash(data:Data(verifier.utf8))).base64url]
        if let old = old { if !old.identity.isEmpty { query["id_token_hint"] = old.identity } } else { query["agent_name_hint"] = "LuLu AI Companion" }
        var url = URLComponents(string:"https://auth.openai.com/api/accounts/authorize")!; url.queryItems = query.map{URLQueryItem(name:$0.key,value:$0.value)}; let authURL = url.url!
        guard await MainActor.run(body:{NSWorkspace.shared.open(authURL)}) else { throw planError("Could not open browser.") }
        let result = try await cb.wait(); guard result["error"] == nil, let code = result["code"], !code.isEmpty, let client = result["client_id"] ?? old?.client, client.hasPrefix("oaiapp_"), old == nil || old?.client == client else { throw planError("Sign-in declined or registration incomplete.") }
        let tokens = try await request("https://auth.openai.com/api/accounts/oauth/token",form:["grant_type":"authorization_code","client_id":client,"code":code,"code_verifier":verifier,"redirect_uri":redirect,"resource":resource])
        guard let jwt = tokens["id_token"] as? String else { throw planError("Missing ID token.") }; let claims = try await validate(jwt,client:client,nonce:nonce); let sub = claims["sub"] as! String
        guard old == nil || old?.subject == sub, !records().contains(where:{$0.client == client && $0.subject != sub}) else { throw planError("Account identity mismatch.") }
        guard let scope = tokens["scope"] as? String, scope.split(separator:" ").contains("chatgpt.tokens.use.direct"), let access = tokens["access_token"] as? String, let refresh = tokens["refresh_token"] as? String, let expiry = tokens["expires_in"] as? Double, expiry > 0 else { throw planError("ChatGPT plan permission or renewable credentials missing.") }
        try save(PlanAccount(client:client,subject:sub,email:claims["email"] as? String ?? "ChatGPT account",access:access,refresh:refresh,identity:jwt,expiry:Date().addingTimeInterval(expiry))); return client
    }
    func cancelSignIn() { callback?.cancel() }
    func token(_ id:String) async throws -> String {
        guard !working, let a = records().first(where:{$0.client == id}), !a.access.isEmpty else { throw planError("Sign in with ChatGPT in Settings.") }
        if a.expiry.timeIntervalSinceNow > 90 { return a.access }
        // One in-flight refresh at a time, across all account operations.
        if let task = refreshTask { let updated = try await task.value; guard updated.client == id else { throw planError("Another account is refreshing; retry.") }; return updated.access }
        let task = Task { () throws -> PlanAccount in
            let t = try await self.request("https://auth.openai.com/api/accounts/oauth/token",form:["grant_type":"refresh_token","client_id":a.client,"refresh_token":a.refresh,"resource":self.resource])
            guard let access = t["access_token"] as? String, let expiry = t["expires_in"] as? Double, expiry > 0 else { throw planError("Refresh failed; sign in again.") }
            if let scope = t["scope"] as? String, !scope.split(separator:" ").contains("chatgpt.tokens.use.direct") { throw planError("Plan permission revoked; sign in again.") }
            var b = a; b.access = access; b.refresh = t["refresh_token"] as? String ?? a.refresh; b.expiry = Date().addingTimeInterval(expiry); try self.save(b); return b
        }; refreshTask = task; defer { refreshTask = nil }; return try await task.value.access
    }
    func models(_ id:String) async throws -> [PlanModel] { let token = try await token(id); let json = try await request(resource+"/models",bearer:token); guard let list = json["models"] as? [[String:Any]] else { throw planError("Model catalog unavailable.") }; return list.compactMap { m in guard m["visibility"] as? String == "list", let slug = m["slug"] as? String, let name = m["display_name"] as? String else { return nil }; return PlanModel(id:slug,name:name) } }
    func signOut(_ id:String) async throws { guard !working, refreshTask == nil, var a = records().first(where:{$0.client == id}) else { throw planError("Account operation in progress or account missing.") }; working = true; defer { working = false }; var confirmed = a.refresh.isEmpty; if !confirmed { do { let config = try await request("https://auth.openai.com/.well-known/openid-configuration"); if let url = config["revocation_endpoint"] as? String, URL(string:url)?.scheme == "https", URL(string:url)?.host == "auth.openai.com" { _ = try await request(url,form:["token":a.refresh,"token_type_hint":"refresh_token","client_id":a.client]); confirmed = true } } catch {} }; a.access = ""; a.refresh = ""; a.identity = ""; a.expiry = .distantPast; try save(a); if !confirmed { throw planError("Signed out locally; remote revocation unconfirmed. Disconnect in ChatGPT Settings.") } }
}
