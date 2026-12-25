import Foundation
import WidgetKit

/// 把 App 里的排班快照写给桌面 / 锁屏小组件（App Group 共享）
enum WidgetBridge {
    static var suiteName: String { AppGroup.suiteName }
    static let snapshotKey = "widget.snapshot"
    static let lastWriteKey = "shiftAlarm.widgetLastWrite"

    /// App Group 容器是否可用（免费签名可能被剥离 entitlement）
    static var groupAvailable: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: suiteName) != nil
    }

    /// 共享容器路径（诊断用）
    static var containerPath: String {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: suiteName)?.path ?? "（无）"
    }

    static var lastWrite: Date? {
        UserDefaults.standard.object(forKey: lastWriteKey) as? Date
    }

    /// 小组件最后一次读取共享数据的时刻（由小组件写入，App 读取）
    static var lastRead: Date? {
        UserDefaults(suiteName: suiteName)?.object(forKey: "widget.lastRead") as? Date
    }

    struct DayItem: Codable {
        var dateLabel: String
        var weekLabel: String
        var shiftShort: String
        var colorHex: String
        var isRest: Bool
        var isToday: Bool
    }

    struct Snapshot: Codable {
        var todayShift: String
        var todayColorHex: String
        var todayTime: String
        var nextAlarmLabel: String
        var nextAlarmTitle: String
        var updatedAt: Date
        var upcomingDays: [DayItem]?
    }

    static func update(plan: Plan, now: Date = Date(), weatherAdvance: Int = 0) {
        let today = CalendarX.startOfDay(now)
        let kind = plan.shift(on: today)
        let def = plan.shiftDef(kind)
        let next = plan.effectiveUpcomingAlarms(from: now, days: 30, weatherAdvance: weatherAdvance).first

        let upcomingDays: [DayItem] = (0..<7).map { offset in
            let d = CalendarX.addDays(today, offset)
            let k = plan.shift(on: d)
            let df = plan.shiftDef(k)
            return DayItem(
                dateLabel: "\(CalendarX.cal.component(.day, from: d))",
                weekLabel: offset == 0 ? "今" : CalendarX.weekShort[CalendarX.weekdayIndex(d)],
                shiftShort: df.short,
                colorHex: df.colorHex,
                isRest: df.isRest,
                isToday: offset == 0
            )
        }

        let snapshot = Snapshot(
            todayShift: def.isRest ? "休息" : def.name,
            todayColorHex: def.colorHex,
            todayTime: def.isRest ? "今天不用上班" : def.timeRangeLabel,
            nextAlarmLabel: next.map { CalendarX.timeLabel($0.minutes) } ?? "—",
            nextAlarmTitle: next.map { CalendarX.md($0.shiftDate) + " · " + plan.shiftDef($0.kind).name } ?? "暂无闹钟",
            updatedAt: now,
            upcomingDays: upcomingDays
        )

        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        if let defaults = UserDefaults(suiteName: suiteName) {
            defaults.set(data, forKey: snapshotKey)
            defaults.synchronize()
        } else {
            // App Group 不可用：退回到 App 自己的标准域（小组件读不到，仅供诊断）
            UserDefaults.standard.set(data, forKey: snapshotKey + ".fallback")
        }
        UserDefaults.standard.set(Date(), forKey: lastWriteKey)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
