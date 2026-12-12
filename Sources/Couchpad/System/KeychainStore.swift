import Foundation
import Security

/// Which Apple TV service a credential belongs to.
enum PairingProtocol: String {
    case companion, airplay
}

/// Pairing credentials, kept as generic passwords in the login keychain.
struct KeychainStore {

    struct KeychainError: LocalizedError {
        let status: OSStatus
        var errorDescription: String? {
            let message = SecCopyErrorMessageString(status, nil) as String? ?? "status \(status)"
            return "Keychain error: \(message)"
        }
    }

    private let service = "app.couchpad.pairing"

    private func account(_ deviceID: String, _ proto: PairingProtocol) -> String {
        "\(deviceID).\(proto.rawValue)"
    }

    private func query(_ deviceID: String, _ proto: PairingProtocol) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account(deviceID, proto)
        ]
    }

    func save(_ credentials: String, deviceID: String, protocol proto: PairingProtocol) throws {
        let data = Data(credentials.utf8)
        let base = query(deviceID, proto)
        let status = SecItemUpdate(base as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var add = base
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let addStatus = SecItemAdd(add as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw KeychainError(status: addStatus) }
        } else if status != errSecSuccess {
            throw KeychainError(status: status)
        }
    }

    func load(deviceID: String, protocol proto: PairingProtocol) throws -> String? {
        var search = query(deviceID, proto)
        search[kSecReturnData as String] = true
        search[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(search as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            return (result as? Data).map { String(decoding: $0, as: UTF8.self) }
        case errSecItemNotFound:
            return nil
        default:
            throw KeychainError(status: status)
        }
    }

    func delete(deviceID: String) {
        delete(deviceID: deviceID, protocol: .companion)
        delete(deviceID: deviceID, protocol: .airplay)
    }

    func delete(deviceID: String, protocol proto: PairingProtocol) {
        SecItemDelete(query(deviceID, proto) as CFDictionary)
    }
}
