import Foundation

/**
 * 动态解析当前签名下实际可用的 App Group 容器 兼容 SideStore 重签追加团队后缀
 */
enum AppGroupResolver {
    struct Resolution: Equatable, Sendable {
        let groupIdentifier: String?
        let containerURL: URL
        let isSharedContainer: Bool
    }

    static let current: Resolution = resolve()

    private static func resolve() -> Resolution {
        var candidates: [String] = []
        func appendUnique(_ list: [String]) {
            for item in list where !item.isEmpty && !candidates.contains(item) {
                candidates.append(item)
            }
        }

        if let altGroups = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] {
            appendUnique(altGroups)
        }
        if Bundle.main.bundleURL.pathExtension == "appex" {
            let hostURL = Bundle.main.bundleURL
                .deletingLastPathComponent()
                .deletingLastPathComponent()
            if let hostBundle = Bundle(url: hostURL),
               let hostAltGroups = hostBundle.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] {
                appendUnique(hostAltGroups)
            }
        }
        appendUnique(groupsFromProvisioningProfile())
        appendUnique([BuildDefaults.defaultAppGroup])

        for candidate in candidates {
            if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: candidate) {
                return Resolution(groupIdentifier: candidate, containerURL: url, isSharedContainer: true)
            }
        }

        let fallback = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return Resolution(groupIdentifier: nil, containerURL: fallback, isSharedContainer: false)
    }

    private static func groupsFromProvisioningProfile() -> [String] {
        guard let profileURL = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let rawData = try? Data(contentsOf: profileURL) else {
            return []
        }
        let startMarker = Data("<plist".utf8)
        let endMarker = Data("</plist>".utf8)
        guard let startRange = rawData.range(of: startMarker),
              let endRange = rawData.range(of: endMarker, in: startRange.lowerBound..<rawData.endIndex) else {
            return []
        }
        let plistData = rawData[startRange.lowerBound..<endRange.upperBound]
        guard let plist = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String] else {
            return []
        }
        return groups
    }
}
