import Foundation
import Security

/// One generic password per provider, keyed by the provider's raw value, plus the ChatGPT session.
enum Keychain {
    static func readData(account: String) -> Data? {
        var query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "Parley", kSecAttrAccount as String: account]
        query[kSecReturnData as String] = true
        var out: CFTypeRef?
        return SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
    }

    /// nil deletes the entry.
    static func saveData(_ data: Data?, account: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "Parley", kSecAttrAccount as String: account]
        SecItemDelete(base as CFDictionary)
        guard let data else { return }
        var item = base
        item[kSecValueData as String] = data
        SecItemAdd(item as CFDictionary, nil)
    }

    private static func base(_ provider: Provider) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "Parley", kSecAttrAccount as String: provider.rawValue]
    }

    static func read(_ provider: Provider) -> String? {
        var query = base(provider)
        query[kSecReturnData as String] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data, let key = String(data: data, encoding: .utf8), !key.isEmpty
        else { return nil }
        return key
    }

    /// An empty key deletes the stored one.
    static func save(_ key: String, for provider: Provider) {
        SecItemDelete(base(provider) as CFDictionary)
        guard !key.isEmpty else { return }
        var item = base(provider)
        item[kSecValueData as String] = Data(key.utf8)
        SecItemAdd(item as CFDictionary, nil)
    }
}
