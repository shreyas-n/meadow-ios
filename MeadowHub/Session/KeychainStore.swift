//
//  KeychainStore.swift
//  MeadowHub
//

import Foundation
import Security

/// Stores the auth token and KEK in the Keychain (this device only, after first unlock).
nonisolated enum KeychainStore {
    private static let service = "so.meadow.MeadowHub"
    private static let authTokenAccount = "authToken"

    static var authToken: String? {
        get { read(account: authTokenAccount) }
        set {
            if let newValue { save(newValue, account: authTokenAccount) } else { delete(account: authTokenAccount) }
        }
    }

    /// The user's key-encryption key (base64) and its id, saved at login like
    /// the Android app does, so encrypted media opens without the network.
    static var kek: String? {
        get { read(account: kekAccount) }
        set {
            if let newValue { save(newValue, account: kekAccount) } else { delete(account: kekAccount) }
        }
    }

    static var kekId: String? {
        get { read(account: kekIdAccount) }
        set {
            if let newValue { save(newValue, account: kekIdAccount) } else { delete(account: kekIdAccount) }
        }
    }

    private static let kekAccount = "kek"
    private static let kekIdAccount = "kekId"

    private static func baseQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    private static func read(account: String) -> String? {
        var query = baseQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func save(_ value: String, account: String) {
        delete(account: account)
        var query = baseQuery(account: account)
        query[kSecValueData as String] = Data(value.utf8)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(query as CFDictionary, nil)
    }

    private static func delete(account: String) {
        SecItemDelete(baseQuery(account: account) as CFDictionary)
    }
}
