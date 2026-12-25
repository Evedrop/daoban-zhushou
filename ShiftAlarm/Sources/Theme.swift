import SwiftUI
import UIKit

// MARK: - 颜色（Warm Horology & Calm Precision 自适应色板）

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }

    static let brand = Color(uiColor: UIColor {
        $0.userInterfaceStyle == .dark
            ? UIColor(red: 1.0, green: 0.584, blue: 0.0, alpha: 1)
            : UIColor(red: 1.0, green: 0.478, blue: 0.0, alpha: 1)
    })

    static let pageBackground = Color(uiColor: UIColor {
        $0.userInterfaceStyle == .dark
            ? UIColor(red: 0.043, green: 0.047, blue: 0.063, alpha: 1)
            : UIColor(red: 0.957, green: 0.961, blue: 0.973, alpha: 1)
    })

    static let cardBackground = Color(uiColor: UIColor {
        $0.userInterfaceStyle == .dark
            ? UIColor(red: 0.094, green: 0.098, blue: 0.125, alpha: 1)
            : UIColor.white
    })

    static let cardBorder = Color(uiColor: UIColor {
        $0.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.08)
            : UIColor.black.withAlphaComponent(0.05)
    })

    static let restGray = Color(uiColor: UIColor {
        $0.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.09)
            : UIColor.black.withAlphaComponent(0.055)
    })
}

// MARK: - 轻触觉反馈

enum Haptics {
    static func selection() {
        UISelectionFeedbackGenerator().selectionChanged()
    }
    static func light() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}

// MARK: - 卡片

struct CardBackground: ViewModifier {
    var padding: CGFloat = 16
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.cardBackground)
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(Color.cardBorder, lineWidth: 0.75)
            }
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.25 : 0.04),
                    radius: colorScheme == .dark ? 8 : 10,
                    x: 0,
                    y: 3)
    }
}

extension View {
    func card(padding: CGFloat = 16) -> some View {
        modifier(CardBackground(padding: padding))
    }
}

// MARK: - 小标题

struct SectionHeader: View {
    let title: String
    var trailing: String? = nil

    var body: some View {
        HStack(alignment: .center) {
            Text(title)
                .font(.app(12.5, weight: .semibold))
                .tracking(0.3)
                .foregroundStyle(.secondary)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.app(11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.restGray))
            }
        }
        .padding(.horizontal, 4)
    }
}

// MARK: - 班次小色块（默认柔和浅底，今日/选中可用实心）

enum ShiftTagStyle {
    case soft
    case solid
}

struct ShiftTag: View {
    let def: ShiftDef
    var overridden: Bool = false
    var scale: CGFloat = 1
    var style: ShiftTagStyle = .soft

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7 * scale, style: .continuous)
        let color = Color(hex: def.colorHex)
        let isSolid = (style == .solid && !def.isRest)

        Text(def.short)
            .font(.app(11 * scale, weight: .bold))
            .foregroundStyle(def.isRest ? Color.secondary : (isSolid ? Color.white : color))
            .padding(.horizontal, 6 * scale)
            .padding(.vertical, 3.5 * scale)
            .background {
                if def.isRest {
                    shape.fill(Color.restGray)
                } else if isSolid {
                    shape.fill(color)
                } else {
                    shape.fill(color.opacity(0.15))
                }
            }
            .overlay {
                if overridden {
                    shape.strokeBorder(def.isRest ? Color.secondary.opacity(0.65) : color.opacity(0.85),
                                       style: StrokeStyle(lineWidth: 1, dash: [2.5, 2]))
                } else if !def.isRest && !isSolid {
                    shape.strokeBorder(color.opacity(0.28), lineWidth: 0.5)
                }
            }
    }
}

// MARK: - 统计列

struct StatItem: View {
    let def: ShiftDef
    let count: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(count)")
                .font(.app(21, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(def.isRest ? Color.secondary : Color(hex: def.colorHex))
            HStack(spacing: 4) {
                Circle()
                    .fill(def.isRest ? Color.restGray : Color(hex: def.colorHex))
                    .frame(width: 5.5, height: 5.5)
                Text(def.name)
                    .font(.app(11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 主按钮

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .primaryGlass(cornerRadius: 16)
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

// MARK: - 下一个闹钟卡片（动态随班次变色光晕）

struct HeroCardView: View {
    let alarm: PlannedAlarm?
    let plan: Plan
    var authText: String = "系统闹钟 · 待授权"
    var authTint: Color = .white.opacity(0.75)
    var onTapBell: (() -> Void)? = nil
    var onTapMemo: ((PlannedAlarm) -> Void)? = nil
    @ObservedObject private var memoStore = ShiftMemoStore.shared
    @ObservedObject private var marks = DayMarksStore.shared

    private var def: ShiftDef? {
        alarm.map { plan.shiftDef($0.kind) }
    }

    private var accent: Color {
        def.map { Color(hex: $0.colorHex) } ?? Color.brand
    }

    /// Text(timerInterval:) 要求上下界有序，且不能是过去
    private func countdownRange(for alarm: PlannedAlarm) -> ClosedRange<Date> {
        let now = Date()
        let upper = max(now.addingTimeInterval(1), alarm.fireDate)
        return now...upper
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Circle()
                    .fill(accent)
                    .frame(width: 7, height: 7)
                    .shadow(color: accent.opacity(0.7), radius: 4)
                Text("下一个闹钟")
                    .font(.app(12.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.72))
                Spacer()
                Text(authText)
                    .font(.app(11.5, weight: .semibold))
                    .foregroundStyle(authTint)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.white.opacity(0.11)))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
            }

            if let alarm, let def {
                Text(CalendarX.timeLabel(alarm.minutes))
                    .font(.app(56, weight: .bold, design: .rounded))
                    .tracking(-1.5)
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.top, 6)

                HStack(spacing: 6) {
                    Text("\(CalendarX.relativeDay(alarm.fireDate)) \(CalendarX.week(alarm.fireDate))")
                        .font(.app(13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.78))
                    HStack(spacing: 4) {
                        Circle()
                            .fill(accent)
                            .frame(width: 6, height: 6)
                        Text("\(def.name) \(CalendarX.timeLabel(def.startMinute))")
                            .font(.app(12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(accent.opacity(0.26)))
                    .overlay(Capsule().strokeBorder(accent.opacity(0.4), lineWidth: 0.5))
                }
                .padding(.top, 4)

                let _ = marks.version
                let resolved = memoStore.resolved(date: alarm.shiftDate, kind: alarm.kind)
                if !resolved.isEmpty || onTapMemo != nil {
                    Button {
                        Haptics.light()
                        onTapMemo?(alarm)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: resolved.isEmpty ? "plus.circle" : "checklist")
                                .font(.app(11, weight: .semibold))
                                .foregroundStyle(resolved.isEmpty ? Color.white.opacity(0.72) : Color(hex: "#FFB340"))
                            Text(resolved.isEmpty ? "添加出门备忘（可按天写）" : resolved.combinedText)
                                .font(.app(12, weight: .medium))
                                .foregroundStyle(.white.opacity(resolved.isEmpty ? 0.75 : 0.90))
                                .lineLimit(1)
                            if !resolved.isEmpty && onTapMemo != nil {
                                Image(systemName: "pencil")
                                    .font(.app(10, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.5))
                            }
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.white.opacity(resolved.isEmpty ? 0.08 : 0.12)))
                    }
                    .buttonStyle(.plain)
                    .disabled(onTapMemo == nil)
                    .padding(.top, 8)
                }
            } else {
                Text(plan.masterOn ? "近期无班次" : "闹钟已关闭")
                    .font(.app(30, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.65))
                    .padding(.top, 10)
                Text(plan.masterOn ? "未来 30 天没有需要响铃的班次" : "打开总开关后会按排班自动响铃")
                    .font(.app(13))
                    .foregroundStyle(.white.opacity(0.6))
                    .padding(.top, 3)
            }

            Rectangle()
                .fill(Color.white.opacity(0.12))
                .frame(height: 0.5)
                .padding(.vertical, 12)

            HStack(spacing: 5) {
                if !plan.masterOn {
                    Image(systemName: "bell.slash.fill")
                        .font(.app(12))
                        .foregroundStyle(Color(hex: "#FFB340"))
                    Text("总开关已关闭 · 到点不会响")
                        .foregroundStyle(Color(hex: "#FFB340"))
                } else if let alarm {
                    Text("距离响铃")
                        .foregroundStyle(Color.white.opacity(0.6))
                    Text(timerInterval: countdownRange(for: alarm), countsDown: true)
                        .foregroundStyle(Color(hex: "#FFB340"))
                        .fontWeight(.semibold)
                        .monospacedDigit()
                } else {
                    Text("好好休息")
                        .foregroundStyle(Color.white.opacity(0.6))
                }
                Spacer()
                if let onTapBell {
                    Button(action: onTapBell) {
                        Image(systemName: "bell.fill")
                            .font(.app(15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(accent))
                    }
                    .buttonStyle(.plain)
                }
            }
            .font(.app(13, weight: .medium))
        }
        .padding(18)
        .background {
            ZStack {
                LinearGradient(colors: [Color(hex: "#141722"), Color(hex: "#0A0C12")],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                RadialGradient(colors: [accent.opacity(0.45), .clear],
                               center: .topTrailing, startRadius: 8, endRadius: 240)
                RadialGradient(colors: [accent.opacity(0.16), .clear],
                               center: .bottomLeading, startRadius: 10, endRadius: 200)
            }
        }
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(Color.white.opacity(0.10), lineWidth: 0.75)
        }
        .shadow(color: Color.black.opacity(0.18), radius: 14, x: 0, y: 8)
    }
}
