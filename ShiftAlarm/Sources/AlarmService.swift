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

/// 一次串行同步的结果
struct AlarmSyncOutcome {
    let booked: [String: UUID]
    let added: Int
    let removedOrphans: Int
    let record: SyncRecord
}

/// 供设置页「查看系统里挂着的全部闹钟」对账用的快照
struct SystemAlarmSnapshot: Identifiable {
    let id: UUID
    let fireDate: Date?
    let title: String
    let stateLabel: String
    let isTracked: Bool
    let isTest: Bool
    let key: String?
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

    // MARK: 把 Plan 里未来 30 天的闹钟同步进系统（串行合并 + 孤儿清理）

    private var activeSyncTask: Task<AlarmSyncOutcome, Never>?
    private var needsFollowUpSync = false
    private var followUpShouldRecord = false

    /// 唯一推荐入口：串行执行同步并直接写回 `store.plan.booked`。
    /// 同一时刻只会跑一轮 AlarmKit 增删；若同步期间排班 / 天气 / 标记 / 额外闹钟再次变动，
    /// 会自动补跑最后一轮，彻底杜绝并发竞态导致的孤儿闹钟与过期 booked 回写。
    @discardableResult
    func syncStore(_ store: PlanStore, record: Bool = true) async -> AlarmSyncOutcome {
        if let running = activeSyncTask {
            needsFollowUpSync = true
            if record { followUpShouldRecord = true }
            return await running.value
        }

        let initialBeforeKeys = Set(store.plan.booked.keys)
        var shouldRecord = record

        let task = Task { @MainActor [weak self] () -> AlarmSyncOutcome in
            guard let self else {
                let fallback = SyncRecord(date: Date(), horizon: nil, added: 0, total: store.plan.booked.count)
                return AlarmSyncOutcome(booked: store.plan.booked, added: 0, removedOrphans: 0, record: fallback)
            }
            defer {
                self.activeSyncTask = nil
                self.needsFollowUpSync = false
                self.followUpShouldRecord = false
            }

            var totalOrphansRemoved = 0
            var latestBooked = store.plan.booked

            while true {
                self.needsFollowUpSync = false
                if self.followUpShouldRecord {
                    shouldRecord = true
                    self.followUpShouldRecord = false
                }

                let snapshotPlan = store.plan
                let snapshotSignature = snapshotPlan.signature
                let snapshotWeather = WeatherService.shared.advanceMinutes

                let pass = await self.performSync(plan: snapshotPlan, weatherAdvance: snapshotWeather)
                latestBooked = pass.booked
                totalOrphansRemoved += pass.removedOrphans

                // 注意：修改 booked 不会改变 plan.signature，不会引发 onChange 循环
                if store.plan.booked != latestBooked {
                    store.plan.booked = latestBooked
                }

                // 同步期间若排班、额外闹钟、天气提前量或请求状态变化，立即以最新状态再对齐一轮
                let changedDuringSync =
                    self.needsFollowUpSync
                    || store.plan.signature != snapshotSignature
                    || WeatherService.shared.advanceMinutes != snapshotWeather
                if !changedDuringSync {
                    break
                }
            }

            let added = latestBooked.keys.filter { !initialBeforeKeys.contains($0) }.count
            let horizon = store.plan.effectiveUpcomingAlarms(
                days: Self.horizonDays,
                weatherAdvance: WeatherService.shared.advanceMinutes
            ).last?.shiftDate
            let syncRecord = SyncRecord(date: Date(), horizon: horizon, added: added, total: latestBooked.count)
            if shouldRecord {
                SyncLog.save(syncRecord)
            }
            return AlarmSyncOutcome(
                booked: latestBooked,
                added: added,
                removedOrphans: totalOrphansRemoved,
                record: syncRecord
            )
        }

        activeSyncTask = task
        return await task.value
    }

    /// 底层单轮对齐：
    /// 1. 保留仍在 desired 中且系统里真实存在（且时刻一致）的闹钟；
    /// 2. 撤销所有不在保留集合里的闹钟 —— 既包括 plan.booked 里过期的，也包括系统里残留的孤儿闹钟；
    /// 3. 按时间先后补排新增闹钟（先撤后排，避免顶到系统数量上限）。
    private func performSync(plan: Plan, weatherAdvance: Int) async -> (booked: [String: UUID], removedOrphans: Int) {
        guard auth == .granted else { return (plan.booked, 0) }

        var desired = plan.effectiveUpcomingAlarms(
            days: Self.horizonDays,
            weatherAdvance: weatherAdvance
        )
        // iOS 17–25 通知模式系统上限 64 条，留 4 条给睡前/掉签提醒
        if !usesSystemAlarm && desired.count > 60 {
            desired = Array(desired.prefix(60))
        }
        let desiredKeys = Set(desired.map(\.id))

        let liveMap = await liveAlarmFireDates()
        let liveIDs = liveMap.map { Set($0.keys) }
        let known = plan.booked.filter { liveIDs?.contains($0.value) ?? true }

        var result: [String: UUID] = [:]
        var keptIDs = Set<UUID>()
        if let testID = testAlarmID {
            keptIDs.insert(testID)
        }

        // 1. 保留仍然需要、且系统里实际时刻也匹配的闹钟
        for alarm in desired {
            guard let existing = known[alarm.id] else { continue }
            if let actualFire = liveMap?[existing] ?? nil,
               abs(actualFire.timeIntervalSince(alarm.fireDate)) > 1.5 {
                // 系统里挂着的时刻与当前排班不一致，宁可撤掉重排
                continue
            }
            if keptIDs.insert(existing).inserted {
                result[alarm.id] = existing
            }
        }

        // 2. 撤掉所有不在保留集合里的闹钟（含 plan.booked 里不再需要的 + AlarmKit 残留孤儿）
        var idsToCancel = Set<UUID>()
        for (key, id) in known where !desiredKeys.contains(key) || !keptIDs.contains(id) {
            idsToCancel.insert(id)
        }
        var orphanCount = 0
        if let liveIDs {
            let trackedIDs = Set(known.values)
            for liveID in liveIDs where !keptIDs.contains(liveID) {
                if !trackedIDs.contains(liveID) {
                    orphanCount += 1
                }
                idsToCancel.insert(liveID)
            }
        }
        for id in idsToCancel where !keptIDs.contains(id) {
            await cancelRaw(id: id)
        }

        // 3. 按时间从近到远补排新增的闹钟
        var hitLimit = false
        for alarm in desired where result[alarm.id] == nil {
            let id = UUID()
            do {
                try await schedule(alarm: alarm, plan: plan, id: id)
                result[alarm.id] = id
            } catch {
                if #available(iOS 26.0, *),
                   let alarmError = error as? AlarmManager.AlarmError,
                   alarmError == .maximumLimitReached {
                    hitLimit = true
                    lastError = "已达到系统闹钟数量上限（已优先保留最近的 \(result.count) 个闹钟）"
                    break
                }
                lastError = error.localizedDescription
            }
        }
        if !hitLimit && !result.isEmpty {
            lastError = nil
        }

        return (result, orphanCount)
    }

    /// 兼容旧调用签名
    func sync(plan: Plan) async -> [String: UUID] {
        await performSync(plan: plan, weatherAdvance: WeatherService.shared.advanceMinutes).booked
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
        // 如果正在同步，先等当前轮次结束再清空，避免边清边排
        if let running = activeSyncTask {
            _ = await running.value
        }
        var removed = 0
        if #available(iOS 26.0, *) {
            do {
                let all = try manager.alarms
                for alarm in all {
                    await cancelRaw(id: alarm.id)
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

    /// 只读：统计系统闹钟总数与其中未登记（孤儿）的数量
    func systemAlarmStats(plan: Plan) async -> (total: Int, orphans: Int) {
        let items = await systemAlarms(plan: plan)
        let orphans = items.filter { !$0.isTracked && !$0.isTest }.count
        return (items.count, orphans)
    }

    /// 只读：列出系统里当前挂着的所有闹钟明细，用于设置页逐条核对
    func systemAlarms(plan: Plan) async -> [SystemAlarmSnapshot] {
        var keyByID: [UUID: String] = [:]
        for (key, id) in plan.booked {
            keyByID[id] = key
        }

        if #available(iOS 26.0, *) {
            guard let all = try? manager.alarms else { return [] }
            return all.map { alarm in
                let fire: Date? = {
                    if case .fixed(let date) = alarm.schedule { return date }
                    return nil
                }()
                let stateLabel: String = {
                    switch alarm.state {
                    case .scheduled: return "等待响铃"
                    case .countdown: return "倒计时"
                    case .paused: return "已暂停"
                    case .alerting: return "响铃中"
                    @unknown default: return "未知"
                    }
                }()
                let isTest = (alarm.id == testAlarmID)
                let key = keyByID[alarm.id]
                let title = isTest ? "20 秒试验闹钟" : Self.describeKey(key, plan: plan)
                return SystemAlarmSnapshot(
                    id: alarm.id,
                    fireDate: fire,
                    title: title,
                    stateLabel: stateLabel,
                    isTracked: key != nil,
                    isTest: isTest,
                    key: key
                )
            }
            .sorted { ($0.fireDate ?? .distantFuture) < ($1.fireDate ?? .distantFuture) }
        }

        let requests = await center.pendingNotificationRequests()
            .filter { $0.identifier.hasPrefix(Self.notePrefix) }
        return requests.compactMap { req in
            let raw = String(req.identifier.dropFirst(Self.notePrefix.count))
            guard let id = UUID(uuidString: raw) else { return nil }
            let fire: Date? = {
                if let cal = req.trigger as? UNCalendarNotificationTrigger { return cal.nextTriggerDate() }
                if let interval = req.trigger as? UNTimeIntervalNotificationTrigger { return interval.nextTriggerDate() }
                return nil
            }()
            let isTest = (id == testAlarmID)
            let key = keyByID[id]
            let title = req.content.title.isEmpty ? Self.describeKey(key, plan: plan) : req.content.title
            return SystemAlarmSnapshot(
                id: id,
                fireDate: fire,
                title: title,
                stateLabel: "通知待触发",
                isTracked: key != nil,
                isTest: isTest,
                key: key
            )
        }
        .sorted { ($0.fireDate ?? .distantFuture) < ($1.fireDate ?? .distantFuture) }
    }

    private static func describeKey(_ key: String?, plan: Plan) -> String {
        guard let key else { return "未登记的残留闹钟" }
        let parts = key.split(separator: "|").map(String.init)
        guard parts.count >= 2 else { return key }
        let dateStr = parts[0]
        let kindName = ShiftKind(rawValue: parts[1]).map { plan.shiftDef($0).name } ?? parts[1]
        var slot = ""
        if parts.contains("second") { slot = " · 第二闹钟" }
        else if parts.contains("third") { slot = " · 第三闹钟" }
        let weather = parts.last?.hasPrefix("w") == true ? " · 天气提前" : ""
        return "\(dateStr) \(kindName)\(slot)\(weather)"
    }

    // MARK: 同步 + 留痕

    /// 兼容旧接口：内部已走串行化
    func syncAndRecord(plan: Plan) async -> (booked: [String: UUID], added: Int, record: SyncRecord) {
        let before = Set(plan.booked.keys)
        let booked = await sync(plan: plan)
        let added = booked.keys.filter { !before.contains($0) }.count
        let horizon = plan.effectiveUpcomingAlarms(
            days: Self.horizonDays,
            weatherAdvance: WeatherService.shared.advanceMinutes
        ).last?.shiftDate
        let record = SyncRecord(date: Date(), horizon: horizon, added: added, total: booked.count)
        SyncLog.save(record)
        return (booked, added, record)
    }

    // MARK: 底层：查询 / 撤销（两种模式共用入口）

    /// 系统里当前还挂着的闹钟 id -> 实际触发时刻（读取失败返回 nil）
    private func liveAlarmFireDates() async -> [UUID: Date?]? {
        if #available(iOS 26.0, *) {
            guard let all = try? manager.alarms else { return nil }
            var map: [UUID: Date?] = [:]
            for alarm in all {
                if case .fixed(let date) = alarm.schedule {
                    map[alarm.id] = date
                } else {
                    map[alarm.id] = nil
                }
            }
            return map
        }
        let requests = await center.pendingNotificationRequests()
            .filter { $0.identifier.hasPrefix(Self.notePrefix) }
        var map: [UUID: Date?] = [:]
        for req in requests {
            let raw = String(req.identifier.dropFirst(Self.notePrefix.count))
            guard let id = UUID(uuidString: raw) else { continue }
            if let cal = req.trigger as? UNCalendarNotificationTrigger {
                map[id] = cal.nextTriggerDate()
            } else if let interval = req.trigger as? UNTimeIntervalNotificationTrigger {
                map[id] = interval.nextTriggerDate()
            } else {
                map[id] = nil
            }
        }
        return map
    }

    private func cancelRaw(id: UUID) async {
        if #available(iOS 26.0, *) {
            do {
                try manager.cancel(id: id)
            } catch {
                // 闹钟处于 alerting / 特殊状态时 cancel 可能抛错，尝试 stop 兜底
                try? manager.stop(id: id)
            }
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
        let title: String
        if let badge = alarm.slotBadge {
            title = "\(def.name) · \(badge)（\(CalendarX.timeLabel(alarm.minutes))）"
        } else {
            title = "\(def.name) \(CalendarX.timeLabel(def.startMinute)) 开始"
        }
        try await scheduleRaw(
            id: id,
            fire: alarm.fireDate,
            title: title,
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
