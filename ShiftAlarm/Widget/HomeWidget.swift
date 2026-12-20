import WidgetKit
import SwiftUI

// 桌面小组件（小 / 中）+ 锁屏组件（inline / rectangular）
// 数据来自 App Group 共享的 UserDefaults（写入方：WidgetBridge.swift）

private let widgetSuiteName = "group.com.example.ShiftAlarm"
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

struct ShiftHomeProvider: TimelineProvider {
    func placeholder(in context: Context) -> ShiftHomeEntry { .placeholder }

    func getSnapshot(in context: Context, completion: @escaping (ShiftHomeEntry) -> Void) {
        completion(loadEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ShiftHomeEntry>) -> Void) {
        let entry = loadEntry()
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date()
        completion(Timeline(entries: [entry], policy: .after(next)))
    }

    private func loadEntry() -> ShiftHomeEntry {
        // 心跳：记录小组件读数据的时刻（App 设置页会显示）
        if let defaults = UserDefaults(suiteName: widgetSuiteName) {
            defaults.set(Date(), forKey: "widget.lastRead")
        }
        if let defaults = UserDefaults(suiteName: widgetSuiteName),
           let data = defaults.data(forKey: widgetSnapshotKey),
           let snapshot = try? JSONDecoder().decode(HomeWidgetSnapshot.self, from: data) {
            return ShiftHomeEntry(date: Date(), snapshot: snapshot)
        }
        return ShiftHomeEntry(date: Date(), snapshot: nil)
    }
}

struct ShiftHomeWidgetView: View {
    let entry: ShiftHomeEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryInline:
            Text(entry.snapshot.map { "\($0.todayShift) · 闹钟 \($0.nextAlarmLabel)" } ?? "打开倒班助手")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.snapshot?.todayShift ?? "倒班助手")
                    .font(.headline)
                Text("下一个闹钟 \(entry.snapshot?.nextAlarmLabel ?? "—")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        default:
            if let snap = entry.snapshot {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color(hex: snap.todayColorHex))
                            .frame(width: 4, height: 16)
                        Text("今天")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text(snap.todayShift)
                        .font(.system(size: family == .systemMedium ? 22 : 20, weight: .bold))
                    Text(snap.todayTime)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Image(systemName: "bell.fill")
                            .font(.caption)
                        Text(snap.nextAlarmLabel)
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                        Text(snap.nextAlarmTitle)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "bell")
                        .font(.title3)
                    Text(UserDefaults(suiteName: widgetSuiteName) == nil
                         ? "读取不到共享数据（App Group 未生效）"
                         : "还没有排班数据\n打开倒班助手一次即可同步")
                        .font(.caption)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct ShiftHomeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ShiftHomeWidget", provider: ShiftHomeProvider()) { entry in
            ShiftHomeWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("倒班助手")
        .description("今天班次和下一个闹钟")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryInline, .accessoryRectangular])
    }
}
