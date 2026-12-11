import AppKit
import ApplicationServices

func attr(_ e: AXUIElement, _ key: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(e, key as CFString, &v) == .success ? v : nil
}
func str(_ e: AXUIElement, _ key: String) -> String {
    guard let v = attr(e,key) else { return "" }
    if let s = v as? String { return s }
    if let n = v as? NSNumber { return n.stringValue }
    return ""
}
func children(_ e: AXUIElement, _ key: String) -> [AXUIElement] {
    return attr(e,key) as? [AXUIElement] ?? []
}
func descendants(_ root: AXUIElement, _ depth: Int = 0) -> [AXUIElement] {
    guard depth < 8 else { return [root] }
    return [root] + children(root, "AXChildren").flatMap { descendants($0, depth + 1) }
}
func find(_ nodes: [AXUIElement], _ id: String, _ role: String) -> AXUIElement? {
    let matches = nodes.filter { str($0,"AXIdentifier") == id && str($0,"AXRole") == role }
    return matches.count == 1 ? matches.first : nil
}
func snapshot(_ w: AXUIElement) -> Connection? {
    guard str(w,"AXTitle") == "LuLu Alert", str(w,"AXIdentifier") == "Alert" else { return nil }
    let n = descendants(w)
    func value(_ id: String, _ role: String = "AXStaticText") -> String {
        guard let e = find(n,id,role) else { return "" }; return str(e,"AXValue")
    }
    let text = value("_NS:45","AXTextArea"), prefix = "is connecting to "
    guard text.hasPrefix(prefix) else { return nil }
    let s = Connection(name:value("_NS:514"),path:value("_NS:400","AXTextArea"),pid:value("_NS:230"),endpoint:String(text.dropFirst(prefix.count)),ip:value("_NS:185"),port:value("_NS:343"),timestamp:value("_NS:461"))
    guard [s.name,s.path,s.pid,s.endpoint,s.ip,s.port,s.timestamp].allSatisfy({ !$0.isEmpty }) else { return nil }
    return s
}
import Security

struct LiveAlert: Identifiable {
    let id: UUID
    let window: AXUIElement
    let connection: Connection
    let localReview: String?
}

private func localReviewEvidence(_ connection: Connection) -> String {
    let signature = signingFingerprint(connection)
        .flatMap { $0.split(separator: ":").first }
        .map { "Signature verified (Team ID \($0))." }
        ?? "Process signature could not be verified."
    return "\(destinationScope(connection.ip).label) \(signature) Destination ownership and purpose are unverified."
}

func luluRoot() -> AXUIElement? {
    let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.objective-see.lulu.app")
    guard apps.count == 1, let app = apps.first else { return nil }
    let root = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(root, 0.35)
    return root
}
func scanAlerts(previous: [LiveAlert]) -> (items: [LiveAlert], unreadable: Int) {
    guard AXIsProcessTrusted(), let root = luluRoot() else { return ([],0) }
    var items: [LiveAlert] = []; var unreadable = 0
    for w in children(root,"AXWindows") where str(w,"AXTitle") == "LuLu Alert" && str(w,"AXIdentifier") == "Alert" {
        // Never manipulate an unreadable alert automatically. Expand details manually if needed.
        guard let c = snapshot(w) else { unreadable += 1; continue }
        let old = previous.first { CFEqual($0.window,w) && $0.connection == c }
        let localReview = old?.localReview ?? (c.researchable ? nil : localReviewEvidence(c))
        items.append(LiveAlert(id: old?.id ?? UUID(), window: w, connection: c, localReview: localReview))
    }
    return (items,unreadable)
}
func signingFingerprint(_ c: Connection) -> String? {
    // Bind approvals to the running process's verified code directory hash, not its display name.
    guard let pid = Int32(c.pid), pid > 0 else { return nil }
    var code: SecCode?
    let attributes = [kSecGuestAttributePid as String: NSNumber(value: pid)] as CFDictionary
    guard SecCodeCopyGuestWithAttributes(nil, attributes, SecCSFlags(rawValue: 0), &code) == errSecSuccess, let code = code,
          SecCodeCheckValidity(code, SecCSFlags(rawValue: 0), nil) == errSecSuccess else { return nil }
    var staticCode: SecStaticCode?
    guard SecCodeCopyStaticCode(code, SecCSFlags(rawValue: 0), &staticCode) == errSecSuccess,
          let staticCode = staticCode else { return nil }
    var info: CFDictionary?
    guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
          let dict = info as? [String: Any], let hash = dict[kSecCodeInfoUnique as String] as? Data, !hash.isEmpty,
          let team = dict[kSecCodeInfoTeamIdentifier as String] as? String, !team.isEmpty else { return nil }
    return team + ":" + hash.map { String(format: "%02x", $0) }.joined()
}
struct ActionError: LocalizedError { let message: String; var errorDescription: String? { message } }

func focusedLuLuAlert(in alerts: [LiveAlert]) -> LiveAlert? {
    guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.objective-see.lulu.app",
          let root = luluRoot(), let focused = attr(root, "AXFocusedWindow") else { return nil }
    return alerts.first { CFEqual($0.window, focused) }
}

func luLuAlertFrame(_ window: AXUIElement) -> CGRect? {
    guard let point = attr(window, "AXPosition"), CFGetTypeID(point) == AXValueGetTypeID(),
          let size = attr(window, "AXSize"), CFGetTypeID(size) == AXValueGetTypeID(),
          let primaryScreen = NSScreen.screens.first else { return nil }
    var origin = CGPoint.zero
    var dimensions = CGSize.zero
    guard AXValueGetValue(point as! AXValue, .cgPoint, &origin),
          AXValueGetValue(size as! AXValue, .cgSize, &dimensions),
          dimensions.width > 0, dimensions.height > 0 else { return nil }
    return CGRect(x: origin.x, y: primaryScreen.frame.maxY - origin.y - dimensions.height,
                  width: dimensions.width, height: dimensions.height)
}
