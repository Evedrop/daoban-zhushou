import Foundation

/// 动态解析当前签名实际生效的 App Group：
/// 1. 优先读 Bundle 内 embedded.mobileprovision 的 com.apple.security.application-groups
/// 2. 次选 Info.plist 的 AppGroupId（xcross 签名时会自动改写成带团队前缀的真实值）
/// 3. 再次尝试 "group." + 主 App 的 bundleIdentifier（去掉 .widget 后缀）
/// 4. 兜底返回 "group.com.example.ShiftAlarm"
enum AppGroup {
    static let fallbackSuiteName = "group.com.example.ShiftAlarm"

    static let suiteName: String = resolve()

    private static func resolve() -> String {
        var candidates: [String] = []

        if let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
           let data = try? Data(contentsOf: url),
           let start = data.range(of: Data("<?xml".utf8)),
           let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
           let raw = try? PropertyListSerialization.propertyList(
               from: data[start.lowerBound..<end.upperBound], options: [], format: nil),
           let plist = raw as? [String: Any],
           let ent = plist["Entitlements"] as? [String: Any],
           let groups = ent["com.apple.security.application-groups"] as? [String] {
            candidates.append(contentsOf: groups)
        }

        if let plistGroup = Bundle.main.object(forInfoDictionaryKey: "AppGroupId") as? String,
           !plistGroup.isEmpty {
            candidates.append(plistGroup)
        }

        if var bid = Bundle.main.bundleIdentifier, !bid.isEmpty {
            if bid.hasSuffix(".widget") {
                bid = String(bid.dropLast(".widget".count))
            }
            candidates.append("group." + bid)
        }

        candidates.append(fallbackSuiteName)

        var seen = Set<String>()
        let unique = candidates.filter { !$0.isEmpty && seen.insert($0).inserted }

        for group in unique {
            if FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil {
                return group
            }
        }
        return unique.first ?? fallbackSuiteName
    }
}
