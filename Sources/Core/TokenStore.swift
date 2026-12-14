import Foundation
import Security

/// Keeps the RomM access token in the Keychain, one entry per server.
enum TokenStore {
    private static let service = "com.werhle.RomCast.token"
    /// Where tokens lived before the app was renamed from RomM Player.
    private static let legacyService = "com.werhle.RommPlayer.token"

    static func load(server: URL) -> String? {
        #if DEBUG
        // Development only: lets a second copy run without a Keychain prompt.
        if let token = ProcessInfo.processInfo.environment["ROMCAST_TOKEN"], !token.isEmpty { return token }
        #endif
        if let token = read(service: service, server: server) { return token }
        // Carry a sign-in over from the old name, once.
        guard let token = read(service: legacyService, server: server) else { return nil }
        save(token, server: server)
        return token
    }

    private static func read(service: String, server: URL) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: server.absoluteString,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ token: String, server: URL) {
        delete(server: server)
        let item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: server.absoluteString,
            kSecValueData as String: Data(token.utf8),
        ]
        SecItemAdd(item as CFDictionary, nil)
    }

    static func delete(server: URL) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: server.absoluteString,
        ]
        SecItemDelete(query as CFDictionary)
    }

    /// A stable per-install identifier, sent when registering this device with RomM.
    static var deviceID: String {
        let key = "deviceID"
        if let id = UserDefaults.standard.string(forKey: key) { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: key)
        return id
    }
}
