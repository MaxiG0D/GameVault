import Foundation
import Security

struct IGDBAccessToken: Codable, Equatable, Sendable {
    let accessToken: String
    let expiresAt: Date
}

protocol IGDBCredentialProviding: Sendable {
    func resolveCredentials() -> (credentials: IGDBCredentials?, source: IGDBCredentialSource)
    func loadCachedToken(forFingerprint fingerprint: String) -> IGDBAccessToken?
    func saveCachedToken(_ token: IGDBAccessToken, forFingerprint fingerprint: String)
    func clearCachedToken()
}

final class IGDBCredentialStore: IGDBCredentialProviding, Sendable {
    static let shared = IGDBCredentialStore()

    private static let service = "com.maxgariepy.GameVault.igdb"
    private static let customClientIDAccount = "custom.clientID"
    private static let customClientSecretAccount = "custom.clientSecret"
    private static let cachedTokenAccount = "oauth.cachedToken"

    private struct StoredTokenEnvelope: Codable, Sendable {
        let fingerprint: String
        let token: IGDBAccessToken
    }

    private let bundle: Bundle

    init(bundle: Bundle = .main) {
        self.bundle = bundle
    }

    func resolveCredentials() -> (credentials: IGDBCredentials?, source: IGDBCredentialSource) {
        if let customID = Self.sanitizedValue(readString(account: Self.customClientIDAccount)),
           let customSecret = Self.sanitizedValue(readString(account: Self.customClientSecretAccount)) {
            return (IGDBCredentials(clientID: customID, clientSecret: customSecret), .customOverride)
        }

        let plistID = Self.sanitizedValue(bundle.object(forInfoDictionaryKey: "IGDBClientID") as? String)
        let plistSecret = Self.sanitizedValue(bundle.object(forInfoDictionaryKey: "IGDBClientSecret") as? String)
        if let plistID, let plistSecret {
            return (IGDBCredentials(clientID: plistID, clientSecret: plistSecret), .bundledConfig)
        }

        return (nil, .missing)
    }

    func customClientID() -> String {
        readString(account: Self.customClientIDAccount) ?? ""
    }

    func hasCustomOverride() -> Bool {
        resolveCredentials().source == .customOverride
    }

    func saveCustomCredentials(clientID: String, clientSecret: String) throws {
        guard let sanitizedID = Self.sanitizedValue(clientID),
              let sanitizedSecret = Self.sanitizedValue(clientSecret) else {
            throw IGDBError.invalidCredentials
        }

        try writeData(Data(sanitizedID.utf8), account: Self.customClientIDAccount)
        try writeData(Data(sanitizedSecret.utf8), account: Self.customClientSecretAccount)
        clearCachedToken()
    }

    func clearCustomCredentials() {
        deleteItem(account: Self.customClientIDAccount)
        deleteItem(account: Self.customClientSecretAccount)
        clearCachedToken()
    }

    func loadCachedToken(forFingerprint fingerprint: String) -> IGDBAccessToken? {
        guard let data = readData(account: Self.cachedTokenAccount),
              let envelope = try? JSONDecoder().decode(StoredTokenEnvelope.self, from: data),
              envelope.fingerprint == fingerprint else {
            return nil
        }
        return envelope.token
    }

    func saveCachedToken(_ token: IGDBAccessToken, forFingerprint fingerprint: String) {
        let envelope = StoredTokenEnvelope(fingerprint: fingerprint, token: token)
        guard let data = try? JSONEncoder().encode(envelope) else { return }
        try? writeData(data, account: Self.cachedTokenAccount)
    }

    func clearCachedToken() {
        deleteItem(account: Self.cachedTokenAccount)
    }

    static func sanitizedValue(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("$(") && trimmed.hasSuffix(")") {
            return nil
        }
        return trimmed
    }

    // MARK: - Keychain Helpers

    private func baseQuery(account: String, useDataProtection: Bool) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: account
        ]
        #if os(macOS)
        if useDataProtection {
            query[kSecUseDataProtectionKeychain as String] = true
        }
        #endif
        return query
    }

    private func readString(account: String) -> String? {
        guard let data = readData(account: account) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func readData(account: String) -> Data? {
        if let result = copyData(account: account, useDataProtection: true) {
            return result
        }
        #if os(macOS)
        return copyData(account: account, useDataProtection: false)
        #else
        return nil
        #endif
    }

    private func copyData(account: String, useDataProtection: Bool) -> Data? {
        var query = baseQuery(account: account, useDataProtection: useDataProtection)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else {
            return nil
        }
        return data
    }

    private func writeData(_ data: Data, account: String) throws {
        let status = upsertData(data, account: account, useDataProtection: true)
        #if os(macOS)
        if status == errSecMissingEntitlement {
            let fallbackStatus = upsertData(data, account: account, useDataProtection: false)
            guard fallbackStatus == errSecSuccess else {
                throw KeychainError.unexpectedStatus(fallbackStatus)
            }
            return
        }
        #endif
        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    private func upsertData(_ data: Data, account: String, useDataProtection: Bool) -> OSStatus {
        let query = baseQuery(account: account, useDataProtection: useDataProtection)
        let attributes: [String: Any] = [
            kSecValueData as String: data
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return errSecSuccess
        }
        if updateStatus != errSecItemNotFound {
            return updateStatus
        }

        var addQuery = query
        addQuery[kSecValueData as String] = data
        #if os(iOS)
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        #elseif os(macOS)
        if useDataProtection {
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        }
        #endif
        return SecItemAdd(addQuery as CFDictionary, nil)
    }

    private func deleteItem(account: String) {
        let query = baseQuery(account: account, useDataProtection: true)
        let status = SecItemDelete(query as CFDictionary)
        #if os(macOS)
        if status == errSecMissingEntitlement || status == errSecItemNotFound {
            let fallbackQuery = baseQuery(account: account, useDataProtection: false)
            SecItemDelete(fallbackQuery as CFDictionary)
        }
        #endif
    }

    private enum KeychainError: LocalizedError {
        case unexpectedStatus(OSStatus)

        var errorDescription: String? {
            switch self {
            case .unexpectedStatus(let status):
                "Could not store IGDB credentials in Keychain (OSStatus \(status))."
            }
        }
    }
}
