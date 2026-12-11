import Foundation
import Security
import SQLite3

struct Keychain {
    static func query(_ provider: String) -> [String: Any] { [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"local.lulu.ai-companion",kSecAttrAccount as String:provider] }
    static func get(_ provider: String) -> String {
        var q = query(provider); q[kSecReturnData as String] = true; q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?; guard SecItemCopyMatching(q as CFDictionary,&result) == errSecSuccess, let data = result as? Data else { return "" }; return String(data:data,encoding:.utf8) ?? ""
    }
    static func save(_ key: String, provider: String) throws {
        let q = query(provider)
        if key.isEmpty { let status = SecItemDelete(q as CFDictionary); guard status == errSecSuccess || status == errSecItemNotFound else { throw ActionError(message:"Keychain delete failed (\(status)).") }; return }
        let data = Data(key.utf8); var status = SecItemUpdate(q as CFDictionary,[kSecValueData as String:data] as CFDictionary)
        if status == errSecItemNotFound { var add = q; add[kSecValueData as String] = data; status = SecItemAdd(add as CFDictionary,nil) }
        guard status == errSecSuccess else { throw ActionError(message:"Keychain save failed (\(status)).") }
    }
}
final class Store {
    private var db: OpaquePointer?
    init() throws {
        let dir = try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true).appendingPathComponent("LuLu AI Companion",isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        guard sqlite3_open(dir.appendingPathComponent("companion.sqlite").path,&db) == SQLITE_OK else { throw ActionError(message:"Cannot open local database.") }
        guard sqlite3_exec(db,"CREATE TABLE IF NOT EXISTS state (key TEXT PRIMARY KEY, value BLOB NOT NULL)",nil,nil,nil) == SQLITE_OK else { throw ActionError(message:"Cannot initialize local database.") }
    }
    deinit { sqlite3_close(db) }
    func read<T: Decodable>(_ key: String, as type: T.Type) throws -> T? {
        var stmt: OpaquePointer?; guard sqlite3_prepare_v2(db,"SELECT value FROM state WHERE key=?",-1,&stmt,nil) == SQLITE_OK else { throw ActionError(message:"Database read failed.") }; defer { sqlite3_finalize(stmt) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        guard sqlite3_bind_text(stmt,1,key,-1,transient) == SQLITE_OK else { throw ActionError(message:"Database bind failed.") }
        let result = sqlite3_step(stmt); if result == SQLITE_DONE { return nil }
        guard result == SQLITE_ROW, let p = sqlite3_column_blob(stmt,0) else { throw ActionError(message:"Database read failed.") }
        return try JSONDecoder().decode(T.self,from:Data(bytes:p,count:Int(sqlite3_column_bytes(stmt,0))))
    }
    func write<T: Encodable>(_ key: String, _ value: T) throws {
        let data = try JSONEncoder().encode(value); var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db,"INSERT OR REPLACE INTO state VALUES (?,?)",-1,&stmt,nil) == SQLITE_OK else { throw ActionError(message:"Database write failed.") }; defer { sqlite3_finalize(stmt) }
        let transient = unsafeBitCast(-1,to:sqlite3_destructor_type.self)
        guard sqlite3_bind_text(stmt,1,key,-1,transient) == SQLITE_OK, data.withUnsafeBytes({ sqlite3_bind_blob(stmt,2,$0.baseAddress,Int32($0.count),transient) }) == SQLITE_OK, sqlite3_step(stmt) == SQLITE_DONE else { throw ActionError(message:"Database write failed.") }
    }
}
