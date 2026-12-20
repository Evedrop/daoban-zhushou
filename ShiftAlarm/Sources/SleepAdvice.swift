import Foundation
import Combine
import UserNotifications

/// 睡眠建议：以「下一个上班闹钟」为唯一数据源倒推入睡时间（睡满 7 小时），
/// 和闹钟页、通知用的是同一份 upcomingAlarms，不会再出现「明天是中班却说休息」。
enum SleepAdvice {
    /// 下一个上班班次的闹钟（排除学习班第二闹钟）
    static func nextAlarm(plan: Plan, now: Date = Date()) -> PlannedAlarm? {
        plan.upcomingAlarms(from: now, days: 3)
            .first { !$0.id.contains("|second|") }
    }

    /// 建议入睡时刻 = 下一个上班闹钟 − 7 小时；没有闹钟时返回 nil
    static func bedtime(plan: Plan, now: Date = Date()) -> Date? {
        guard let next = nextAlarm(plan: plan, now: now) else { return nil }
        return next.fireDate.addingTimeInterval(-7 * 3600)
    }

    /// 给界面显示的一句话
    static func suggestion(plan: Plan, now: Date = Date()) -> String {
        let today = CalendarX.startOfDay(now)

        // 夜班当天：建议午睡
        if plan.shift(on: today) == .night {
            return "今天夜班，13:00–15:00 补个觉"
        }

        guard let next = nextAlarm(plan: plan, now: now) else {
            return "未来几天没有上班闹钟，好好放松"
        }

        let bed = next.fireDate.addingTimeInterval(-7 * 3600)
        let label = CalendarX.timeLabel(CalendarX.minuteOfDay(bed))
        let bedDay = CalendarX.startOfDay(bed)
        let when = CalendarX.isoKey(bedDay) == CalendarX.isoKey(today)
            ? "今晚"
            : CalendarX.md(bedDay) + "晚上"
        let shift = plan.shiftDef(next.kind).name
        return "\(when)建议 \(label) 前睡（\(CalendarX.md(next.shiftDate)) \(shift)，睡满 7 小时）"
    }

    /// 睡前提醒的时刻（比建议入睡早 20 分钟，单条通知）
    static func reminderDate(plan: Plan, now: Date = Date()) -> Date? {
        guard let bed = bedtime(plan: plan, now: now) else { return nil }
        let remind = bed.addingTimeInterval(-20 * 60)
        return remind > now ? remind : nil
    }
}

/// 可选的「该睡了」本地通知，开关存在 UserDefaults。
@MainActor
final class SleepReminder: ObservableObject {
    static let shared = SleepReminder()

    private let id = "shiftalarm.sleep.reminder"
    private let key = "shiftAlarm.sleepReminder"

    @Published var enabled: Bool = UserDefaults.standard.bool(forKey: "shiftAlarm.sleepReminder") {
        didSet { UserDefaults.standard.set(enabled, forKey: key) }
    }

    private init() {}

    func reschedule(plan: Plan, now: Date = Date()) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard enabled else { return }

        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
        }
        guard let fire = SleepAdvice.reminderDate(plan: plan, now: now) else { return }

        let content = UNMutableNotificationContent()
        content.title = "该睡了"
        content.body = SleepAdvice.suggestion(plan: plan, now: now)
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(
            timeInterval: max(5, fire.timeIntervalSince(now)),
            repeats: false
        )
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}
