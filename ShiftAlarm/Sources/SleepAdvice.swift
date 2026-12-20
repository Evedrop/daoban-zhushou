import Foundation
import Combine
import UserNotifications

/// 睡眠建议：按明天班次倒推「今晚几点前睡」（睡满 7 小时）。
enum SleepAdvice {
    /// 今晚建议入睡时刻（明天闹钟时刻 − 7 小时）。明天休息 / 算不出来时返回 nil。
    static func bedtime(plan: Plan, now: Date = Date()) -> Date? {
        let tomorrow = CalendarX.addDays(CalendarX.startOfDay(now), 1)
        let kind = plan.shift(on: tomorrow)
        guard kind != .rest else { return nil }
        guard let wake = plan.alarmDate(on: tomorrow) else { return nil }
        return wake.addingTimeInterval(-7 * 3600)
    }

    /// 给界面显示的一句话
    static func suggestion(plan: Plan, now: Date = Date()) -> String {
        let today = CalendarX.startOfDay(now)
        let kindToday = plan.shift(on: today)
        let defToday = plan.shiftDef(kindToday)

        // 夜班当天：建议午睡
        if kindToday == .night {
            return "今天夜班，13:00–15:00 补个觉"
        }

        let tomorrow = CalendarX.addDays(today, 1)
        let kindTomorrow = plan.shift(on: tomorrow)
        let defTomorrow = plan.shiftDef(kindTomorrow)

        if kindTomorrow == .rest {
            return "明天休息，今晚可以放松一点"
        }
        guard let bed = bedtime(plan: plan, now: now) else {
            return "今晚早点休息"
        }

        let cal = CalendarX.cal
        let day = cal.component(.day, from: bed)
        let todayDay = cal.component(.day, from: today)
        let label = CalendarX.timeLabel(CalendarX.minuteOfDay(bed))
        let prefix = day == todayDay ? "今晚" : "今晚"
        return "\(prefix)建议 \(label) 前睡（睡满 7 小时）"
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
