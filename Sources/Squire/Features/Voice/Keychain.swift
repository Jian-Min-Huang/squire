import Foundation
import Security
import SquireKit

/// Stores provider API keys as generic passwords in the login keychain, one item per provider
/// name (the account) under Squire's service name. config.json never holds them.
///
/// Keys saved by PhemeMurmur sit under its own service. The first time Squire finds no key of its
/// own for a provider it copies PhemeMurmur's, which macOS lets through once the user allows it
/// (another app's item); PhemeMurmur's item stays.
@MainActor
enum Keychain {
    private static let service = "com.jianminhuang.Squire"
    private static let legacyService = "com.purefuncinc.PhemeMurmur"
    /// Providers whose PhemeMurmur key was already looked for, so a denied or failed read isn't
    /// asked again every time the settings change.
    private static var legacyChecked: Set<String> = []

    /// The stored API key for `provider`, or nil if none is saved.
    static func apiKey(for provider: String) -> String? {
        let (key, status) = read(service: service, account: provider)
        if let key { return key }
        guard status == errSecItemNotFound else {
            ErrorLog.append(context: "keychain-read", message: "\(provider): \(message(for: status))")
            return nil
        }
        return importFromPhemeMurmur(provider)
    }

    /// Creates or replaces the API key for `provider`. Returns the Security framework status.
    @discardableResult
    static func saveAPIKey(_ apiKey: String, for provider: String) -> OSStatus {
        let query = itemQuery(service: service, account: provider)
        let value = [kSecValueData as String: Data(apiKey.utf8)]
        let status = SecItemUpdate(query as CFDictionary, value as CFDictionary)
        guard status == errSecItemNotFound else { return status }
        return SecItemAdd(query.merging(value) { $1 } as CFDictionary, nil)
    }

    static func message(for status: OSStatus) -> String {
        SecCopyErrorMessageString(status, nil) as String? ?? "OSStatus \(status)"
    }

    private static func importFromPhemeMurmur(_ provider: String) -> String? {
        guard legacyChecked.insert(provider).inserted else { return nil }
        let (key, readStatus) = read(service: legacyService, account: provider)
        guard let key else {
            if readStatus != errSecItemNotFound {
                ErrorLog.append(context: "keychain-read", message: "\(provider): can't read PhemeMurmur's key: \(message(for: readStatus))")
            }
            return nil
        }
        let status = saveAPIKey(key, for: provider)
        if status == errSecSuccess {
            print("Copied PhemeMurmur's API key for \(provider) into Squire's keychain item")
        } else {
            ErrorLog.append(context: "keychain-save", message: "\(provider): can't copy PhemeMurmur's key: \(message(for: status))")
        }
        return key
    }

    /// The key, or nil and why not.
    private static func read(service: String, account: String) -> (key: String?, status: OSStatus) {
        var query = itemQuery(service: service, account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return (nil, status) }
        guard let data = result as? Data, let key = String(data: data, encoding: .utf8) else { return (nil, errSecDecode) }
        return (key, status)
    }

    private static func itemQuery(service: String, account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}
