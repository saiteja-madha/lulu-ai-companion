import Foundation
import Network

struct Connection: Codable, Hashable {
    let name: String, path: String, pid: String, endpoint: String, ip: String, port: String, timestamp: String
    var label: String { "\(name) → \(endpoint) · \(port)" }
    var normalizedHost: String { endpoint.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) }
    var researchable: Bool {
        guard destinationScope(ip).isPublic else { return false }
        let h = normalizedHost
        guard h.count <= 253, h.range(of: #"^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$"#, options: .regularExpression) != nil else { return false }
        return ![".local", ".localhost", ".internal", ".lan", ".home", ".arpa", ".test", ".example", ".invalid", ".onion", ".ts.net", ".corp"].contains { h.hasSuffix($0) }
    }
}
extension Connection {
    var publicResearchIP: String? {
        guard destinationScope(ip).isPublic else { return nil }
        if let address = IPv4Address(endpoint), address == IPv4Address(ip) {
            return "\(address)"
        }
        if let address = IPv6Address(endpoint), address == IPv6Address(ip) {
            return "\(address)"
        }
        return nil
    }
}

func destinationScope(_ ip: String) -> (label: String, isPublic: Bool) {
    if let address = IPv4Address(ip) {
        let bytes = Array(address.rawValue)
        switch (bytes[0], bytes[1], bytes[2]) {
        case (10, _, _), (172, 16...31, _), (192, 168, _), (127, _, _), (169, 254, _):
            return ("Local or private destination.", false)
        case (0, _, _), (100, 64...127, _), (192, 0, 0), (192, 0, 2), (192, 88, 99),
             (198, 18...19, _), (198, 51, 100), (203, 0, 113), (224...255, _, _):
            return ("Special-use IPv4 destination.", false)
        default:
            return ("Public-looking IPv4 destination.", true)
        }
    }
    if let address = IPv6Address(ip) {
        let bytes = Array(address.rawValue)
        if address.isLoopback || address.isLinkLocal || bytes[0] & 0xfe == 0xfc {
            return ("Local or private destination.", false)
        }
        if bytes[0...3].elementsEqual([0x20, 0x01, 0x0d, 0xb8]) ||
            (bytes[0] == 0x20 && ((bytes[1] == 1 && bytes[2] < 2) || bytes[1] == 2)) ||
            (bytes[0] == 0x3f && bytes[1] == 0xff) || bytes[0] & 0xe0 != 0x20 {
            return ("Special-use or non-global IPv6 destination.", false)
        }
        return ("Public-looking IPv6 destination.", true)
    }
    return ("Destination IP scope could not be determined.", false)
}

enum Verdict: String, Codable, CaseIterable { case allow, block, review }
enum RuleDuration: String, Codable {
    case once, always
    case processLifetime = "process_lifetime"

    var label: String {
        switch self {
        case .once: return "Once"
        case .always: return "Always"
        case .processLifetime: return "Process lifetime"
        }
    }
}
struct ResearchReport: Codable, Equatable {
    let destination: String?
    let purpose: String?
    let blockingImpact: String?
    let uncertainty: String?

    var sections: [(String, String)] {
        [("Destination evidence", destination), ("Likely purpose", purpose),
         ("If blocked", blockingImpact), ("What remains unknown", uncertainty)].compactMap { title, value in
            guard let value else { return nil }
            let text = String(value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1500))
            return text.isEmpty ? nil : (title, text)
        }
    }
}

struct Advice: Codable, Equatable {
    let action: Verdict
    let reason: String
    let category: String
    let regex: String?
    var sources: [String] = []
    var duration: RuleDuration?
    var unverifiedVerdict: Verdict?
    var report: ResearchReport?

    var modelVerdict: Verdict { unverifiedVerdict ?? action }
    static func review(_ reason: String) -> Advice { .init(action: .review, reason: reason, category: "Unverified", regex: nil) }
}
struct DecisionKey: Codable, Hashable {
    let path: String, fingerprint: String, endpoint: String, port: String
    init(_ c: Connection, fingerprint: String) { path = c.path; self.fingerprint = fingerprint; endpoint = c.normalizedHost; port = c.port }
}
struct Approval: Codable { let key: DecisionKey; let action: Verdict; let expires: Date }
struct Audit: Codable, Identifiable { var id = UUID(); var date = Date(); let label: String; let action: String; let detail: String; var advice: Advice? = nil; var alertID: UUID? = nil }
func approvedAction(_ approvals: [Approval], key: DecisionKey?, now: Date = Date()) -> Verdict? {
    guard let key = key, !key.fingerprint.isEmpty else { return nil }
    return approvals.last(where: { $0.key == key && $0.expires > now && $0.action != .review })?.action
}
func decodeAdvice(_ text: String, sources: [String]) throws -> Advice {
    let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let body = cleaned.hasPrefix("```") ? cleaned.components(separatedBy: "\n").dropFirst().dropLast().joined(separator: "\n") : cleaned
    struct Wire: Decodable { let action: Verdict; let reason: String; let category: String; let regex: String?; let duration: RuleDuration?; let report: ResearchReport? }
    let w = try JSONDecoder().decode(Wire.self, from: Data(body.utf8))
    let valid = Array(Set(sources.filter { URL(string: $0)?.scheme == "https" })).sorted().prefix(12)
    return Advice(action: w.action, reason: String(w.reason.prefix(1800)), category: String(w.category.prefix(80)), regex: w.regex.map { String($0.prefix(500)) }, sources: Array(valid), duration: w.action == .review ? nil : w.duration, report: w.report)
}

// Notification approvals must match the live recommendation; no implicit opposite action.
func canApproveRecommendation(_ advice: Advice?, expected: Verdict?, paused: Bool, rejected: Bool, submitted: Bool) -> Bool {
    guard !paused, !rejected, !submitted, let advice = advice, advice.action != .review else { return false }
    return expected == nil || expected == advice.action
}

// Accept only a completed SSE response, never partial recommendations.
func completedPlanResponse(_ data:Data) throws -> [String:Any] {
    var completed:[String:Any]?
    for line in String(decoding:data,as:UTF8.self).components(separatedBy:.newlines) where line.hasPrefix("data:") {
        let payload = line.dropFirst(5).trimmingCharacters(in:.whitespaces)
        if payload == "[DONE]" { continue }
        guard let event = try JSONSerialization.jsonObject(with:Data(payload.utf8)) as? [String:Any] else { throw PlanStreamError(message:"Invalid ChatGPT stream.") }
        switch event["type"] as? String {
        case "response.completed": completed = event["response"] as? [String:Any]
        case "response.failed", "response.incomplete", "error": throw PlanStreamError(message:"ChatGPT research did not complete.")
        default: break
        }
    }
    guard let root = completed, root["status"] as? String == "completed" else { throw PlanStreamError(message:"ChatGPT stream ended before completion.") }; return root
}

struct PlanStreamError: LocalizedError { let message:String; var errorDescription:String? { message } }
