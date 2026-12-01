import Foundation
import Security

/// One generic password per provider, keyed by the provider's raw value, plus the ChatGPT session.
/// Reads are cached in memory: the UI asks on every render, and each Keychain query is a round trip
/// to securityd (and a permission prompt on ad-hoc builds).
/// ponytail: edits made in Keychain Access show up after a relaunch.
enum Keychain {
    private static var cache: [String: Data?] = [:]

    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "Parley", kSecAttrAccount as String: account]
    }

    static func readData(account: String) -> Data? {
        if let cached = cache[account] { return cached }
        var query = query(account)
        query[kSecReturnData as String] = true
        var out: CFTypeRef?
        let data = SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
        cache[account] = .some(data) // a miss is cached too
        return data
    }

    /// nil deletes the entry.
    static func saveData(_ data: Data?, account: String) {
        cache[account] = .some(data)
        SecItemDelete(query(account) as CFDictionary)
        guard let data else { return }
        var item = query(account)
        item[kSecValueData as String] = data
        SecItemAdd(item as CFDictionary, nil)
    }

    static func read(_ provider: Provider) -> String? {
        readData(account: provider.rawValue).flatMap { String(data: $0, encoding: .utf8) }.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// An empty key deletes the stored one.
    static func save(_ key: String, for provider: Provider) {
        saveData(key.isEmpty ? nil : Data(key.utf8), account: provider.rawValue)
    }
}
