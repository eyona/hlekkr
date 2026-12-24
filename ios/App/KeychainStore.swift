import Core
import Foundation
import Security

/// The device's secrets (identity, folder keys) in the system's Keychain,
/// one item each, on this phone only (docs/CRYPTO.md §1).
final class KeychainStore: NSObject, MobileSecretStoreProtocol {
    private let service: String

    init(service: String) { self.service = service }

    private func item(_ name: String?) -> [CFString: Any] {
        var q: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service]
        if let name { q[kSecAttrAccount] = name }
        return q
    }

    /// Empty when the secret does not exist. Any other failure is an error:
    /// taken for an absence, it would make a new identity.
    func load(_ name: String?) throws -> Data {
        var q = item(name ?? "")
        q[kSecReturnData] = true
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound { return Data() }
        guard status == errSecSuccess, let data = out as? Data else { throw failure(status, name) }
        return data
    }

    func save(_ name: String?, data: Data?) throws {
        let q = item(name ?? "")
        guard let data, !data.isEmpty else {
            let status = SecItemDelete(q as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw failure(status, name) }
            return
        }
        let values: [CFString: Any] = [
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var status = SecItemUpdate(q as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(q.merging(values) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw failure(status, name) }
    }

    /// Deletes every secret: those of an earlier installation, which the
    /// Keychain keeps when the application is deleted.
    func clear() throws {
        let status = SecItemDelete(item(nil) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw failure(status, nil) }
    }

    private func failure(_ status: OSStatus, _ name: String?) -> NSError {
        let why = SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)"
        return NSError(domain: NSOSStatusErrorDomain, code: Int(status),
                       userInfo: [NSLocalizedDescriptionKey: "keychain, \(name ?? "all secrets"): \(why)"])
    }
}
