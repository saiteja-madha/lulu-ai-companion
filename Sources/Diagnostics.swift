import Foundation

struct DiagnosticEvent: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    let level: String
    let category: String
    let message: String
}

// Callers supply only controlled diagnostic metadata, never headers, bodies or tokens.
final class Diagnostics {
    static let shared = Diagnostics()
    private let lock = NSLock()
    private var events: [DiagnosticEvent] = []
    private let file: URL?
    private var storageFailed = false
    private init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appendingPathComponent("LuLu AI Companion", isDirectory: true)
        file = dir?.appendingPathComponent("diagnostics.json")
        if let dir = dir { try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
        if let file = file, let data = try? Data(contentsOf: file), let old = try? JSONDecoder().decode([DiagnosticEvent].self, from: data) { events = Array(old.prefix(500)) }
    }
    func add(_ category: String, _ message: String, level: String = "Info") {
        lock.lock(); defer { lock.unlock() }
        events.insert(DiagnosticEvent(level: level, category: category, message: message), at: 0)
        events = Array(events.prefix(500)); persist()
    }
    func snapshot() -> [DiagnosticEvent] { lock.lock(); defer { lock.unlock() }; return events }
    func failed() -> Bool { lock.lock(); defer { lock.unlock() }; return storageFailed }
    func clear() { lock.lock(); defer { lock.unlock() }; events = []; persist() }
    private func persist() {
        do {
            guard let file = file else { storageFailed = true; return }
            try JSONEncoder().encode(events).write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            storageFailed = false
        } catch { storageFailed = true }
    }
}

func diagnosticError(_ error: Error) -> String {
    // Do not log localized descriptions or decoder debugDescription: they can contain response data.
    if let e = error as? DecodingError {
        let kind: String; let path: [CodingKey]
        switch e {
        case .keyNotFound(let key, let context): kind = "Missing key"; path = context.codingPath + [key]
        case .typeMismatch(_, let context): kind = "Type mismatch"; path = context.codingPath
        case .valueNotFound(_, let context): kind = "Missing value"; path = context.codingPath
        case .dataCorrupted(let context): kind = "Invalid JSON or enum value"; path = context.codingPath
        @unknown default: return "Unknown decoding error"
        }
        let allowed = ["action", "reason", "category", "regex", "output", "content", "type", "status", "response"]
        let safe = path.map { key in key.intValue.map { "[\($0)]" } ?? (allowed.contains(key.stringValue) ? key.stringValue : "<field>") }.joined(separator: ".")
        return "\(kind) at \(safe.isEmpty ? "root" : safe)"
    }
    if let e = error as? URLError { return "Network error code \(e.errorCode)" }
    if error is PlanStreamError { return "ChatGPT stream missing a valid completed response" }
    return "\(String(describing: type(of: error))) (code \((error as NSError).code))"
}
