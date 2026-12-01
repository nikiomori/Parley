import Foundation
import Security

/// One generic password per provider, keyed by the provider's raw value.
enum Keychain {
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
