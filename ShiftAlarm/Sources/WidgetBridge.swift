import Foundation
import WidgetKit

/// 把 App 里的排班快照写给桌面 / 锁屏小组件（App Group 共享）
enum WidgetBridge {
    static let suiteName = "group.com.example.ShiftAlarm"
    static let snapshotKey = "widget.snapshot"

    struct Snapshot: Codable {
        var todayShift: String
        var todayColorHex: String
        var todayTime: String
        var nextAlarmLabel: String
        var nextAlarmTitle: String
        var updatedAt: Date
    }

    static func update(plan: Plan, now: Date = Date()) {
        let today = CalendarX.startOfDay(now)
        let kind = plan.shift(on: today)
        let def = plan.shiftDef(kind)
        let next = plan.upcomingAlarms(from: now, days: 1).first

        let snapshot = Snapshot(
            todayShift: def.isRest ? "休息" : def.name,
            todayColorHex: def.colorHex,
            todayTime: def.isRest ? "今天不用上班" : def.timeRangeLabel,
            nextAlarmLabel: next.map { CalendarX.timeLabel($0.minutes) } ?? "—",
            nextAlarmTitle: next.map { CalendarX.md($0.shiftDate) + " · " + plan.shiftDef($0.kind).name } ?? "暂无闹钟",
            updatedAt: now
        )

        guard let defaults = UserDefaults(suiteName: suiteName),
              let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: snapshotKey)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
