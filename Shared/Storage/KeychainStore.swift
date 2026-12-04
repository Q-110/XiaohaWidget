import Foundation
import Security

/**
 * 钥匙串凭证存取 优先使用共享 App Group 钥匙串分组以供小组件原地刷新读取
 */
enum KeychainStore {
    private static let service = "com.xiaoha.battery.session"
    private static let account = "primary"

    static func loadSession() -> XiaohaSession? {
        if let group = AppGroupResolver.current.groupIdentifier,
           let session = read(accessGroup: group) {
            return session
        }
        return read(accessGroup: nil)
    }

    static func saveSession(_ session: XiaohaSession) throws {
        let data = try JSONEncoder().encode(session)
        if let group = AppGroupResolver.current.groupIdentifier {
            let status = write(data: data, accessGroup: group)
            if status == errSecSuccess { return }
            if status != errSecMissingEntitlement {
                throw NSError(domain: NSOSStatusErrorDomain, code: Int(status), userInfo: [
                    NSLocalizedDescriptionKey: "共享钥匙串保存失败 (\(status))"
                ])
            }
        }
        let status = write(data: data, accessGroup: nil)
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status), userInfo: [
                NSLocalizedDescriptionKey: "钥匙串保存失败 (\(status))"
            ])
        }
    }

    static func clearSession() {
        if let group = AppGroupResolver.current.groupIdentifier {
            delete(accessGroup: group)
        }
        delete(accessGroup: nil)
    }

    private static func baseQuery(accessGroup: String?) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        if let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        return query
    }

    private static func read(accessGroup: String?) -> XiaohaSession? {
        var query = baseQuery(accessGroup: accessGroup)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return try? JSONDecoder().decode(XiaohaSession.self, from: data)
    }

    private static func write(data: Data, accessGroup: String?) -> OSStatus {
        var query = baseQuery(accessGroup: accessGroup)
        let updated = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        guard updated == errSecItemNotFound else { return updated }
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(query as CFDictionary, nil)
    }

    private static func delete(accessGroup: String?) {
        let query = baseQuery(accessGroup: accessGroup)
        SecItemDelete(query as CFDictionary)
    }
}
