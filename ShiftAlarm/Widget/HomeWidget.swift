import WidgetKit
import SwiftUI

// 桌面小组件（小 / 中）+ 锁屏组件（inline / rectangular）
// 使用 StaticConfiguration 直接读取 App Group 共享快照（不依赖 Xcode 的 Metadata.appintents）

private var widgetSuiteName: String { AppGroup.suiteName }
private let widgetSnapshotKey = "widget.snapshot"

struct HomeWidgetSnapshot: Codable {
    var todayShift: String
    var todayColorHex: String
    var todayTime: String
    var nextAlarmLabel: String
    var nextAlarmTitle: String
    var updatedAt: Date
}

struct ShiftHomeEntry: TimelineEntry {
    let date: Date
    let snapshot: HomeWidgetSnapshot?

    static var placeholder: ShiftHomeEntry {
        ShiftHomeEntry(
            date: Date(),
            snapshot: HomeWidgetSnapshot(
                todayShift: "早班",
                todayColorHex: "#FF9F0A",
                todayTime: "08:00–16:00",
                nextAlarmLabel: "07:30",
                nextAlarmTitle: "明天 · 早班",
                updatedAt: Date()
            )
        )
    }
}

// MARK: - Provider

struct ShiftHomeProvider: TimelineProvider {
    func placeholder(in context: Context) -> ShiftHomeEntry {
        .placeholder
    }

    func getSnapshot(in context: Context, completion: @escaping (ShiftHomeEntry) -> Void) {
        let entry = loadEntry()
        if context.isPreview && entry.snapshot == nil {
            completion(.placeholder)
        } else {
            completion(entry)
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ShiftHomeEntry>) -> Void) {
        let entry = loadEntry()
        let now = Date()
        let cal = Calendar.current
        let in30Min = cal.date(byAdding: .minute, value: 30, to: now) ?? now.addingTimeInterval(1800)
        let nextMidnight = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) ?? in30Min
        let refresh = min(in30Min, nextMidnight)
        completion(Timeline(entries: [entry], policy: .after(refresh)))
    }

    private func loadEntry() -> ShiftHomeEntry {
        let now = Date()
        var snapshot: HomeWidgetSnapshot?
        if let defaults = UserDefaults(suiteName: widgetSuiteName) {
            defaults.set(now, forKey: "widget.lastRead")
            if let data = defaults.data(forKey: widgetSnapshotKey) {
                snapshot = try? JSONDecoder().decode(HomeWidgetSnapshot.self, from: data)
            }
        }
        return ShiftHomeEntry(date: now, snapshot: snapshot)
    }
}

// MARK: - 视图

struct ShiftHomeWidgetView: View {
    let entry: ShiftHomeEntry
    @Environment(\.widgetFamily) private var family

    private var accentColor: Color {
        guard let hex = entry.snapshot?.todayColorHex else { return Color(hex: "#FF8A00") }
        return Color(hex: hex)
    }

    var body: some View {
        switch family {
        case .accessoryInline:
            Text(entry.snapshot.map { "\($0.todayShift) · 闹钟 \($0.nextAlarmLabel)" } ?? "打开倒班助手")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.snapshot?.todayShift ?? "倒班助手")
                    .font(.headline)
                Text(entry.snapshot.map { "下一个闹钟 \($0.nextAlarmLabel)" } ?? "打开 App 同步班表")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        default:
            if let snap = entry.snapshot {
                let c = Color(hex: snap.todayColorHex)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(c)
                            .frame(width: 6, height: 6)
                        Text("今天")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(c.opacity(0.16)))

                    Text(snap.todayShift)
                        .font(.system(size: family == .systemMedium ? 26 : 22, weight: .bold, design: .rounded))
                        .padding(.top, 6)

                    Text(snap.todayTime)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.top, 1)

                    Spacer(minLength: 4)

                    Divider()
                        .opacity(0.5)
                        .padding(.bottom, 6)

                    HStack(spacing: 5) {
                        Image(systemName: "bell.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(c)
                        Text(snap.nextAlarmLabel)
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        if family == .systemMedium {
                            Text(snap.nextAlarmTitle)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.title3)
                        .foregroundStyle(accentColor)
                    Text("倒班助手")
                        .font(.subheadline.weight(.semibold))
                    Text("打开 App 同步今日班表")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

struct ShiftHomeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ShiftHomeWidget",
                            provider: ShiftHomeProvider()) { entry in
            let glow = entry.snapshot.map { Color(hex: $0.todayColorHex) } ?? Color(hex: "#FF8A00")
            ShiftHomeWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    ZStack {
                        Color(.systemBackground)
                        RadialGradient(colors: [glow.opacity(0.22), .clear],
                                       center: .topTrailing, startRadius: 6, endRadius: 160)
                    }
                }
        }
        .configurationDisplayName("倒班助手")
        .description("显示今日班次和下一个闹钟")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryInline, .accessoryRectangular])
    }
}
