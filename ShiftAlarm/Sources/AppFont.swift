import SwiftUI
import UIKit

/// 全局字号档位：小 / 标准 / 大 / 特大。
/// 用法：把 `.font(.app(13, weight: .semibold))` 换成 `.font(.app(13, weight: .semibold))`。
enum FontScaleChoice: String, CaseIterable, Identifiable {
    case small, standard, large, xlarge

    var id: String { rawValue }

    var label: String {
        switch self {
        case .small: return "小"
        case .standard: return "标准"
        case .large: return "大"
        case .xlarge: return "特大"
        }
    }

    var factor: CGFloat {
        switch self {
        case .small: return 0.9
        case .standard: return 1.0
        case .large: return 1.12
        case .xlarge: return 1.25
        }
    }
}

enum AppFont {
    static let storageKey = "shiftAlarm.fontScale"

    static var current: FontScaleChoice {
        let raw = UserDefaults.standard.string(forKey: storageKey) ?? "standard"
        return FontScaleChoice(rawValue: raw) ?? .standard
    }

    static var scale: CGFloat { current.factor }
}

extension Font {
    /// 受「字号档位」影响的系统字体
    static func app(_ size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        .system(size: size * AppFont.scale, weight: weight, design: design)
    }
}

// 环境里放一份档位，变化时让所有子视图重新求值（从而重新读 AppFont.scale）
private struct FontScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1.0
}

extension EnvironmentValues {
    var appFontScale: CGFloat {
        get { self[FontScaleKey.self] }
        set { self[FontScaleKey.self] = newValue }
    }
}

extension View {
    func appFontEnvironment() -> some View {
        environment(\.appFontScale, AppFont.scale)
    }
}
