import WidgetKit
import SwiftUI

// 桌面小组件（小 / 中 5 天班表 / 大 7 天总览）+ 锁屏组件（inline / rectangular）
// 使用 StaticConfiguration 直接读取 App Group 共享快照（不依赖 Xcode 的 Metadata.appintents）

private var widgetSuiteName: String { AppGroup.suiteName }
private let widgetSnapshotKey = "widget.snapshot"

struct HomeWidgetDayItem: Codable, Hashable {
    var dateLabel: String
    var weekLabel: String
    var shiftShort: String
    var colorHex: String
    var isRest: Bool
    var isToday: Bool
}

struct HomeWidgetSnapshot: Codable {
    var todayShift: String
    var todayColorHex: String
    var todayTime: String
    var nextAlarmLabel: String
    var nextAlarmTitle: String
    var updatedAt: Date
    var upcomingDays: [HomeWidgetDayItem]?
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
                updatedAt: Date(),
                upcomingDays: [
                    HomeWidgetDayItem(dateLabel: "25", weekLabel: "今", shiftShort: "早", colorHex: "#FF9F0A", isRest: false, isToday: true),
                    HomeWidgetDayItem(dateLabel: "26", weekLabel: "六", shiftShort: "早", colorHex: "#FF9F0A", isRest: false, isToday: false),
                    HomeWidgetDayItem(dateLabel: "27", weekLabel: "日", shiftShort: "中", colorHex: "#0A84FF", isRest: false, isToday: false),
                    HomeWidgetDayItem(dateLabel: "28", weekLabel: "一", shiftShort: "中", colorHex: "#0A84FF", isRest: false, isToday: false),
                    HomeWidgetDayItem(dateLabel: "29", weekLabel: "二", shiftShort: "休", colorHex: "#D1D1D6", isRest: true, isToday: false),
                    HomeWidgetDayItem(dateLabel: "30", weekLabel: "三", shiftShort: "夜", colorHex: "#BF5AF2", isRest: false, isToday: false),
                    HomeWidgetDayItem(dateLabel: "31", weekLabel: "四", shiftShort: "夜", colorHex: "#BF5AF2", isRest: false, isToday: false)
                ]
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
        case .systemMedium:
            mediumView
        case .systemLarge:
            largeView
        default:
            smallView
        }
    }

    @ViewBuilder
    private var emptyView: some View {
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

    @ViewBuilder
    private var smallView: some View {
        if let snap = entry.snapshot {
            let c = Color(hex: snap.todayColorHex)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 5) {
                    Circle().fill(c).frame(width: 6, height: 6)
                    Text("今天")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Capsule().fill(c.opacity(0.16)))

                Text(snap.todayShift)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .padding(.top, 6)

                Text(snap.todayTime)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.top, 1)

                Spacer(minLength: 4)
                Divider().opacity(0.5).padding(.bottom, 6)

                HStack(spacing: 5) {
                    Image(systemName: "bell.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(c)
                    Text(snap.nextAlarmLabel)
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        } else {
            emptyView
        }
    }

    @ViewBuilder
    private var mediumView: some View {
        if let snap = entry.snapshot {
            let c = Color(hex: snap.todayColorHex)
            let days = Array((snap.upcomingDays ?? []).prefix(5))
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 5) {
                            Circle().fill(c).frame(width: 6, height: 6)
                            Text("今天")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Text("· \(snap.todayTime)")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Text(snap.todayShift)
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        HStack(spacing: 4) {
                            Image(systemName: "bell.fill")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(c)
                            Text(snap.nextAlarmLabel)
                                .font(.system(size: 17, weight: .bold, design: .rounded))
                                .monospacedDigit()
                        }
                        Text(snap.nextAlarmTitle)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(c.opacity(0.12)))
                }

                if !days.isEmpty {
                    Divider().opacity(0.45)
                    HStack(spacing: 6) {
                        ForEach(days, id: \.dateLabel) { item in
                            dayPill(item)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        } else {
            emptyView
        }
    }

    @ViewBuilder
    private var largeView: some View {
        if let snap = entry.snapshot {
            let c = Color(hex: snap.todayColorHex)
            let days = snap.upcomingDays ?? []
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Circle().fill(c).frame(width: 7, height: 7)
                            Text("今日班次")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        Text(snap.todayShift)
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                        Text(snap.todayTime)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("下一个闹钟")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        HStack(spacing: 4) {
                            Image(systemName: "bell.fill")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(c)
                            Text(snap.nextAlarmLabel)
                                .font(.system(size: 22, weight: .bold, design: .rounded))
                                .monospacedDigit()
                        }
                        Text(snap.nextAlarmTitle)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(c.opacity(0.12)))
                }

                Divider().opacity(0.5)

                Text("未来 7 天排班")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)

                VStack(spacing: 6) {
                    ForEach(days, id: \.dateLabel) { item in
                        let ic = Color(hex: item.colorHex)
                        HStack(spacing: 10) {
                            Text(item.isToday ? "今天" : "周\(item.weekLabel)")
                                .font(.system(size: 12.5, weight: item.isToday ? .bold : .medium))
                                .foregroundStyle(item.isToday ? c : .primary)
                                .frame(width: 38, alignment: .leading)
                            Text("\(item.dateLabel)日")
                                .font(.system(size: 12.5, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 34, alignment: .leading)
                            Spacer()
                            Text(item.shiftShort)
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(item.isRest ? Color.secondary : (item.isToday ? Color.white : ic))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 4)
                                .background {
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(item.isRest ? Color.secondary.opacity(0.14) : (item.isToday ? ic : ic.opacity(0.16)))
                                }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        } else {
            emptyView
        }
    }

    private func dayPill(_ item: HomeWidgetDayItem) -> some View {
        let ic = Color(hex: item.colorHex)
        let solid = item.isToday && !item.isRest
        return VStack(spacing: 3) {
            Text(item.weekLabel)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(item.isToday ? ic : .secondary)
            Text(item.dateLabel)
                .font(.system(size: 11, weight: item.isToday ? .bold : .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(item.isToday ? .primary : .secondary)
            Text(item.shiftShort)
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(item.isRest ? Color.secondary : (solid ? Color.white : ic))
                .frame(maxWidth: .infinity)
                .frame(height: 24)
                .background {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(item.isRest ? Color.secondary.opacity(0.14) : (solid ? ic : ic.opacity(0.16)))
                }
        }
        .frame(maxWidth: .infinity)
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
                                       center: .topTrailing, startRadius: 6, endRadius: 170)
                    }
                }
        }
        .configurationDisplayName("倒班助手")
        .description("显示今日班次、下一个闹钟与未来 5/7 天排班")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryInline, .accessoryRectangular])
    }
}
