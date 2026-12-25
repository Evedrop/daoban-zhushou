import Foundation
import SwiftUI
import UserNotifications
import AlarmKit

// ============================================================================
//  闹钟适配层 —— 整个工程只有这一个文件直接依赖 AlarmKit。
//
//  · iOS 26+：走 AlarmKit 系统闹钟（静音 / 专注模式下也会响）。
//  · iOS 17–25：AlarmKit 不存在，退回「本地定时通知」。
//    限制：静音开关打开或专注模式下可能不响，声音最长 30 秒，没有全屏闹钟界面，
//    按「停止」也不会触发锁屏班次卡片。
//
//  AlarmKit 部分的签名已对照 Apple 官方文档（iOS 26）核对过：
//    · AlarmManager.AlarmConfiguration(countdownDuration:schedule:attributes:stopIntent:secondaryIntent:sound:)
//    · AlarmManager.schedule(id:configuration:) -> Alarm          id 是 UUID
//    · AlarmManager.AuthorizationState (.authorized / .denied / .notDetermined)
//    · Alarm.Schedule.fixed(Date)                                  ← 一次性、精确到时刻
//    · AlarmPresentation.Alert(title:stopButton:secondaryButton:secondaryButtonBehavior:)
//    · AlarmAttributes(presentation:metadata:tintColor:)
//
//  两个刻意的取舍：
//    1. 用 .fixed(Date) 而不是 .relative(Time)：轮班要把未来 30 天排成 30 个一次性闹钟，
//       相对时间只会落到「今天/明天的那个点」，日期会全错。
//    2. 不传 countdownDuration（也就是没有「稍后提醒」）：Apple 明确说只要用了倒计时状态，
//       就必须带 Widget Extension，否则系统可能直接忽略闹钟。v0.1 先保证一定响。
//
//  模拟器不会真的响铃，必须真机。
// ============================================================================

enum AlarmAuthState {
    case unknown
    case granted
    case denied
}

/// 随闹钟一起存进系统的附加信息，锁屏 / 灵动岛上可以读它。
@available(iOS 26.0, *)
struct ShiftAlarmMetadata: AlarmMetadata {
    var shiftName: String
    var shiftDate: String
}

@MainActor
final class AlarmService: ObservableObject {
    static let shared = AlarmService()

    /// 一次往系统里排多少天。
    /// 原来 14 天，两周不开 App 就会断档；改成 30 天后容错翻倍。
    /// 按每天最多 1 个班次算，30 天也就 30 个挂起闹钟，远低于任何系统上限
    /// （通知模式下系统上限 64 条挂起通知，同样够用）。
    static let horizonDays = 30

    /// iOS 17–25 通知模式下，闹钟通知 identifier 的前缀（用来和其他通知区分）
    private static let notePrefix = "shiftalarm.fallback."

    @Published private(set) var auth: AlarmAuthState = .unknown
    @Published private(set) var lastError: String?

    private init() {}

    /// 当前设备是否用的是真正的系统闹钟（AlarmKit）。false = 通知模式。
    var usesSystemAlarm: Bool {
        if #available(iOS 26.0, *) { return true }
        return false
    }

    @available(iOS 26.0, *)
    private var manager: AlarmManager { AlarmManager.shared }

    private var center: UNUserNotificationCenter { UNUserNotificationCenter.current() }

    private var deniedHint: String {
        usesSystemAlarm
            ? "系统没有授权闹钟，去「设置 › 班表闹钟 › 闹钟」里打开"
            : "系统没有授权通知，去「设置 › 班表闹钟 › 通知」里打开"
    }

    // MARK: 授权

    func refreshAuth() async {
        if #available(iOS 26.0, *) {
            let state = await manager.authorizationState
            auth = Self.map(state)
        } else {
            let settings = await center.notificationSettings()
            auth = Self.map(settings.authorizationStatus)
        }
    }

    func requestAuth() async {
        do {
            if #available(iOS 26.0, *) {
                let state = try await manager.requestAuthorization()
                auth = Self.map(state)
            } else {
                _ = try await center.requestAuthorization(options: [.alert, .sound, .badge])
                let settings = await center.notificationSettings()
                auth = Self.map(settings.authorizationStatus)
            }
            lastError = auth == .granted ? nil : deniedHint
        } catch {
            lastError = error.localizedDescription
        }
    }

    @available(iOS 26.0, *)
    private static func map(_ state: AlarmManager.AuthorizationState) -> AlarmAuthState {
        switch state {
        case .authorized: return .granted
        case .denied: return .denied
        case .notDetermined: return .unknown
        @unknown default: return .unknown
        }
    }

    private static func map(_ status: UNAuthorizationStatus) -> AlarmAuthState {
        switch status {
        case .authorized, .provisional, .ephemeral: return .granted
        case .denied: return .denied
        case .notDetermined: return .unknown
        @unknown default: return .unknown
        }
    }

    // MARK: 试验闹钟（用来确认真机上系统闹钟能不能响）

    @Published private(set) var testAlarmID: UUID?
    @Published private(set) var testFireDate: Date?

    /// 排一个 N 秒后响的一次性闹钟。不写进 plan.booked，所以不会被排班同步撤掉。
    func scheduleTestAlarm(in seconds: TimeInterval) async {
        if auth != .granted { await requestAuth() }
        guard auth == .granted else {
            lastError = usesSystemAlarm
                ? "还没拿到系统闹钟权限，先去「设置 › 班表闹钟 › 闹钟」里打开"
                : "还没拿到通知权限，先去「设置 › 班表闹钟 › 通知」里打开"
            return
        }
        await cancelTestAlarm()

        let id = UUID()
        let fire = Date().addingTimeInterval(seconds)
        do {
            try await scheduleRaw(
                id: id,
                fire: fire,
                title: "试验闹钟 · \(Int(seconds)) 秒到了",
                tint: Color.brand
            )
            testAlarmID = id
            testFireDate = fire
            lastError = nil
            // 响过之后把按钮状态收回来
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64((seconds + 15) * 1_000_000_000))
                await MainActor.run {
                    if self?.testAlarmID == id {
                        self?.testAlarmID = nil
                        self?.testFireDate = nil
                    }
                }
            }
        } catch {
            lastError = "试验闹钟排程失败：\(error.localizedDescription)"
        }
    }

    func cancelTestAlarm() async {
        if let id = testAlarmID {
            await cancelRaw(id: id)
        }
        testAlarmID = nil
        testFireDate = nil
    }

    // MARK: 把 Plan 里未来 30 天的闹钟同步进系统

    /// 返回新的「key -> 闹钟 id」映射，调用方写回 plan.booked。
    func sync(plan: Plan) async -> [String: UUID] {
        guard auth == .granted else { return plan.booked }

        // 天气联动：明天有雨雪 / 结冰 / 大风预警时，明日闹钟提前 10 分钟
        let desired = plan.effectiveUpcomingAlarms(
            days: Self.horizonDays,
            weatherAdvance: WeatherService.shared.advanceMinutes
        )
        let desiredKeys = Set(desired.map(\.id))

        // 以系统为准校准 booked：重装 App / 系统清理 / 闹钟被手动删掉后，
        // plan.booked 里还留着记录，但系统里其实已经没有这条闹钟了 ——
        // 不做这步校验就会一直「复用旧记录」而不补排，导致到点不响。
        let liveIDs = await liveAlarmIDs()
        let known = plan.booked.filter { liveIDs?.contains($0.value) ?? true }

        var result: [String: UUID] = [:]

        // 1. 撤掉不再需要的（改班、改时间、关总开关都会走到这里）
        for (key, id) in known where !desiredKeys.contains(key) {
            await cancelRaw(id: id)
        }

        // 2. 保留已有的，补排新增的
        for alarm in desired {
            if let existing = known[alarm.id] {
                result[alarm.id] = existing
                continue
            }
            let id = UUID()
            do {
                try await schedule(alarm: alarm, plan: plan, id: id)
                result[alarm.id] = id
            } catch {
                lastError = error.localizedDescription
            }
        }

        return result
    }

    func cancelAll(plan: Plan) async {
        for (_, id) in plan.booked {
            await cancelRaw(id: id)
        }
    }

    // MARK: 清空系统里所有闹钟

    /// 直接向系统要「本 App 名下的全部闹钟」并逐个撤销，返回撤销数量。
    /// 用来收拾那些已经不记得 id 的遗留闹钟 —— 换签名、换装法、数据被清空之后，
    /// 系统里仍可能挂着旧闹钟，靠 plan.booked 是抓不到它们的。
    func purgeAllSystemAlarms() async -> Int {
        var removed = 0
        if #available(iOS 26.0, *) {
            do {
                let all = try manager.alarms
                for alarm in all {
                    try? await manager.cancel(id: alarm.id)
                    removed += 1
                }
            } catch {
                lastError = "读取系统闹钟失败：\(error.localizedDescription)"
            }
        } else {
            let ids = await pendingFallbackIdentifiers()
            center.removePendingNotificationRequests(withIdentifiers: ids)
            removed = ids.count
        }
        testAlarmID = nil
        testFireDate = nil
        return removed
    }

    /// 只读：系统里当前还挂着几个闹钟
    func systemAlarmCount() async -> Int {
        if #available(iOS 26.0, *) {
            return ((try? manager.alarms) ?? []).count
        }
        return await pendingFallbackIdentifiers().count
    }

    // MARK: 同步 + 留痕

    /// 同步一次，并顺手记下「这次新增了几个 / 排到了哪天」，供顶部提示和设置页显示。
    /// 注意：返回的 booked 需要调用方写回 PlanStore（这里不改数据源，避免循环触发）。
    func syncAndRecord(plan: Plan) async -> (booked: [String: UUID], added: Int, record: SyncRecord) {
        let before = Set(plan.booked.keys)
        let booked = await sync(plan: plan)
        let added = booked.keys.filter { !before.contains($0) }.count
        let horizon = plan.upcomingAlarms(days: Self.horizonDays).last?.shiftDate
        let record = SyncRecord(date: Date(), horizon: horizon, added: added, total: booked.count)
        SyncLog.save(record)
        return (booked, added, record)
    }

    // MARK: 底层：查询 / 撤销（两种模式共用入口）

    /// 系统里当前还挂着的闹钟 id；读取失败返回 nil（调用方按「全部有效」处理）
    private func liveAlarmIDs() async -> Set<UUID>? {
        if #available(iOS 26.0, *) {
            return (try? manager.alarms).map { Set($0.map(\.id)) }
        }
        let ids = await pendingFallbackIdentifiers()
        return Set(ids.compactMap { UUID(uuidString: String($0.dropFirst(Self.notePrefix.count))) })
    }

    private func cancelRaw(id: UUID) async {
        if #available(iOS 26.0, *) {
            try? await manager.cancel(id: id)
        } else {
            center.removePendingNotificationRequests(withIdentifiers: [Self.notePrefix + id.uuidString])
        }
    }

    /// 通知模式：本 App 排的所有闹钟通知 identifier（不含睡眠建议、签名提醒等其他通知）
    private func pendingFallbackIdentifiers() async -> [String] {
        await center.pendingNotificationRequests()
            .map(\.identifier)
            .filter { $0.hasPrefix(Self.notePrefix) }
    }

    // MARK: 单条排程

    private func schedule(alarm: PlannedAlarm, plan: Plan, id: UUID) async throws {
        let def = plan.shiftDef(alarm.kind)
        try await scheduleRaw(
            id: id,
            fire: alarm.fireDate,
            title: "\(def.name) \(CalendarX.timeLabel(def.startMinute)) 开始",
            tint: Color(hex: def.colorHex)
        )
    }

    /// 所有闹钟都走这里：一个 fixed 时刻 + 一个停止按钮
    private func scheduleRaw(id: UUID, fire: Date, title: String, tint: Color) async throws {
        if #available(iOS 26.0, *) {
            try await scheduleAlarmKit(id: id, fire: fire, title: title, tint: tint)
        } else {
            try await scheduleNotification(id: id, fire: fire, title: title)
        }
    }

    @available(iOS 26.0, *)
    private func scheduleAlarmKit(id: UUID, fire: Date, title: String, tint: Color) async throws {
        // iOS 26.1 才有无 stopButton 的新初始化方法；这里用 26.0 就有的旧方法（仅弃用警告），
        // 保证 iOS 26.0 的机器也能装
        let resource = LocalizedStringResource(stringLiteral: title)
        let stopButton = AlarmButton(text: "停止", textColor: .white, systemImageName: "stop.fill")
        let alert = AlarmPresentation.Alert(
            title: resource,
            stopButton: stopButton,
            secondaryButton: nil,
            secondaryButtonBehavior: nil
        )

        // 显式写出泛型参数，避免推断失败
        let attributes = AlarmAttributes<ShiftAlarmMetadata>(
            presentation: AlarmPresentation(alert: alert),
            metadata: ShiftAlarmMetadata(shiftName: title,
                                         shiftDate: CalendarX.isoKey(fire)),
            tintColor: tint
        )

        let configuration = AlarmManager.AlarmConfiguration<ShiftAlarmMetadata>(
            countdownDuration: nil,
            schedule: .fixed(fire),
            attributes: attributes,
            // 按下「停止」的那一刻，把今天的班次留到锁屏 / 灵动岛上
            stopIntent: ShiftStopIntent(shiftDate: CalendarX.isoKey(fire)),
            secondaryIntent: nil,
            sound: SoundConfig.bundledFileName().map { .named($0) } ?? .default
        )

        _ = try await manager.schedule(id: id, configuration: configuration)
    }

    /// iOS 17–25：用一次性本地通知代替系统闹钟
    private func scheduleNotification(id: UUID, fire: Date, title: String) async throws {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = "班表闹钟提醒"
        content.sound = SoundConfig.bundledFileName()
            .map { UNNotificationSound(named: UNNotificationSoundName($0)) } ?? .default
        content.interruptionLevel = .timeSensitive
        content.userInfo = ["shiftDate": CalendarX.isoKey(fire)]

        let trigger: UNNotificationTrigger
        let interval = fire.timeIntervalSinceNow
        if interval < 60 {
            trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, interval), repeats: false)
        } else {
            let comps = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute, .second], from: fire)
            trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        }

        let request = UNNotificationRequest(
            identifier: Self.notePrefix + id.uuidString,
            content: content,
            trigger: trigger
        )
        try await center.add(request)
    }
}
