import SwiftUI

// Liquid Glass —— 只用在「控制层」：底部标签栏、主按钮、胶囊按钮。
// 内容卡（日历 / 闹钟列表 / 规则 / 设置）保持实色，不叠玻璃。

/// 控制层玻璃背景：
/// · 系统开启「降低透明度」或「增强对比度」时自动退回实色，保证可读性
/// · 不给内容卡用，只给控件用
struct ControlGlass<S: Shape>: ViewModifier {
    let shape: S
    var tint: Color? = nil

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceTransparency || contrast == .increased {
            content.background {
                shape.fill(tint ?? Color.cardBackground)
            }
        } else if #available(iOS 26.0, *) {
            if let tint {
                content.background {
                    shape.fill(Color.clear)
                        .glassEffect(.regular.tint(tint), in: shape)
                        .allowsHitTesting(false)
                }
            } else {
                content.background {
                    shape.fill(Color.clear)
                        .glassEffect(.regular, in: shape)
                        .allowsHitTesting(false)
                }
            }
        } else {
            // iOS 17–25 没有液态玻璃：退回系统毛玻璃材质
            content.background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    if let tint { shape.fill(tint.opacity(0.35)) }
                }
                .allowsHitTesting(false)
            }
        }
    }
}

extension View {
    /// 给控件套一层液态玻璃（自带辅助功能回退）
    func controlGlass<S: Shape>(in shape: S, tint: Color? = nil) -> some View {
        modifier(ControlGlass(shape: shape, tint: tint))
    }
}

/// 主按钮的玻璃底：正常情况是品牌橙玻璃，辅助功能开启时退回实色橙
struct PrimaryGlassBackground: ViewModifier {
    var cornerRadius: CGFloat = 16

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    @ViewBuilder
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if reduceTransparency || contrast == .increased {
            content.background { shape.fill(Color.brand) }
        } else if #available(iOS 26.0, *) {
            content.background {
                shape.fill(Color.clear)
                    .glassEffect(.regular.tint(Color.brand), in: shape)
                    .allowsHitTesting(false)
            }
        } else {
            content.background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(Color.brand.opacity(0.85))
                }
                .allowsHitTesting(false)
            }
        }
    }
}

extension View {
    func primaryGlass(cornerRadius: CGFloat = 16) -> some View {
        modifier(PrimaryGlassBackground(cornerRadius: cornerRadius))
    }
}
