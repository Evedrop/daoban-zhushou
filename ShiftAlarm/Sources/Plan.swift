import Foundation

// MARK: - 班次日型

/// 五班三倒里的五种日型。`rest` 不排闹钟。
enum ShiftKind: String, Codable, CaseIterable, Identifiable {
    case morning
    case afternoon
    case night
    case study
    case rest
    case custom1
    case custom2
    case custom3

    var id: String { rawValue }
    var isRest: Bool { self == .rest }
    var isCustom: Bool { self == .custom1 || self == .custom2 || self == .custom3 }
    var defaultName: String {
        switch self {
        case .custom1: return "自定义 1"
        case .custom2: return "自定义 2"
        case .custom3: return "自定义 3"
        default: return rawValue
        }
    }
    var defaultShort: String {
        switch self {
        case .custom1: return "自1"
        case .custom2: return "自2"
        case .custom3: return "自3"
        default: return String(defaultName.prefix(1))
        }
    }
}

// MARK: - 班次定义

struct ShiftDef: Codable, Hashable, Identifiable {
    var kind: ShiftKind
    var name: String
    var short: String
    var startMinute: Int      // 从 00:00 起的分钟数
    var hours: Int
    var leadMinutes: Int      // 提前多久响
    var colorHex: String
    var alarmEnabled: Bool

    var id: String { kind.rawValue }
    var isRest: Bool { kind == .rest }
    var endMinute: Int { (startMinute + hours * 60) % 1440 }

    var timeRangeLabel: String {
        guard !isRest else { return "—" }
        return "\(CalendarX.timeLabel(startMinute)) – \(CalendarX.timeLabel(endMinute))"
    }
}

// MARK: - 待响的闹钟

/// 一个「已排进系统」的闹钟（一次性）。
struct PlannedAlarm: Identifiable, Hashable {
    let id: String          // "2026-11-25|morning|07:30|default" —— 含时间，改时间就会重排
    let fireDate: Date
    let shiftDate: Date
    let kind: ShiftKind
    let minutes: Int        // 响铃时刻，便于展示
    let dayOffset: Int      // -1 表示落在前一天晚上（夜班）

    /// 1 = 主闹钟，2 = 第二闹钟，3 = 第三闹钟
    var slot: Int {
        if id.contains("|second|") { return 2 }
        if id.contains("|third|") { return 3 }
        return 1
    }

    var slotBadge: String? {
        switch slot {
        case 2: return "第二闹钟"
        case 3: return "第三闹钟"
        default: return nil
        }
    }
}

// MARK: - 排班方案

struct Plan: Codable, Equatable {
    var pattern: [ShiftKind]
    var anchor: Date              // 循环起始日（当天 0 点）
    var crews: Int                // 班组数，1 = 单人
    var myCrew: Int
    var crewNames: [String]
    var shifts: [ShiftDef]
    var masterOn: Bool
    var overrides: [String: ShiftKind]   // "yyyy-MM-dd" -> 手动改班
    var alarmOff: [String: Bool]         // "yyyy-MM-dd" -> 单日关闭
    var booked: [String: UUID]           // 已排入系统的闹钟 key -> AlarmKit id

    // MARK: 默认值

    static var standard: Plan {
        Plan(
            pattern: [.study, .morning, .morning, .afternoon, .afternoon,
                      .rest, .night, .night, .rest, .rest],
            anchor: CalendarX.startOfDay(Date()),
            crews: 5,
            myCrew: 0,
            crewNames: ["甲班", "乙班", "丙班", "丁班", "戊班", "己班", "庚班", "辛班"],
            shifts: [
                ShiftDef(kind: .morning, name: "早班", short: "早", startMinute: 8 * 60,
                         hours: 8, leadMinutes: 30, colorHex: "#FF9F0A", alarmEnabled: true),
                ShiftDef(kind: .afternoon, name: "中班", short: "中", startMinute: 16 * 60,
                         hours: 8, leadMinutes: 30, colorHex: "#0A84FF", alarmEnabled: true),
                ShiftDef(kind: .night, name: "夜班", short: "夜", startMinute: 0,
                         hours: 8, leadMinutes: 45, colorHex: "#BF5AF2", alarmEnabled: true),
                ShiftDef(kind: .study, name: "学习", short: "学", startMinute: 9 * 60,
                         hours: 8, leadMinutes: 30, colorHex: "#0E8A9E", alarmEnabled: true),
                ShiftDef(kind: .rest, name: "休息", short: "休", startMinute: 0,
                         hours: 0, leadMinutes: 0, colorHex: "#D1D1D6", alarmEnabled: false),
                ShiftDef(kind: .custom1, name: "自定义 1", short: "自1", startMinute: 8 * 60,
                         hours: 8, leadMinutes: 30, colorHex: "#30D158", alarmEnabled: true),
                ShiftDef(kind: .custom2, name: "自定义 2", short: "自2", startMinute: 8 * 60,
                         hours: 8, leadMinutes: 30, colorHex: "#FF453A", alarmEnabled: true),
                ShiftDef(kind: .custom3, name: "自定义 3", short: "自3", startMinute: 8 * 60,
                         hours: 8, leadMinutes: 30, colorHex: "#5E5CE6", alarmEnabled: true)
            ],
            masterOn: true,
            overrides: [:],
            alarmOff: [:],
            booked: [:]
        )
    }

    // MARK: 基础查询

    func shiftDef(_ kind: ShiftKind) -> ShiftDef {
        shifts.first { $0.kind == kind }
            ?? ShiftDef(kind: kind,
                        name: kind.isRest ? "休息" : kind.defaultName,
                        short: kind.isRest ? "休" : kind.defaultShort,
                        startMinute: kind.isRest ? 0 : 8 * 60,
                        hours: kind.isRest ? 0 : 8,
                        leadMinutes: kind.isRest ? 0 : 30,
                        colorHex: kind.isRest ? "#D1D1D6" : "#30D158",
                        alarmEnabled: !kind.isRest)
    }

    func crewName(_ index: Int) -> String {
        if index < crewNames.count, !crewNames[index].isEmpty { return crewNames[index] }
        return "第\(index + 1)班"
    }

    /// 班组错位步长：10 天 ÷ 5 班 = 2
    var crewStride: Int {
        guard crews > 1, pattern.count % crews == 0 else { return 0 }
        return pattern.count / crews
    }

    /// 当前循环里实际用到的班次（按出现顺序），用于底部图例
    var kindsInPattern: [ShiftKind] {
        var seen: [ShiftKind] = []
        for kind in pattern where !seen.contains(kind) { seen.append(kind) }
        if !seen.contains(.rest) { seen.append(.rest) }
        return seen
    }

    var patternName: String {
        if let hit = Presets.all.first(where: { $0.pattern == pattern && $0.crews == crews }) {
            return hit.name
        }
        return "自定义 \(pattern.count) 天循环"
    }

    // MARK: 排班

    /// 不考虑手动覆盖的原始排班
    func baseShift(on date: Date, crew: Int) -> ShiftKind {
        guard !pattern.isEmpty else { return .rest }
        let dayIndex = CalendarX.daysBetween(anchor, date) + crew * crewStride
        let length = pattern.count
        let index = ((dayIndex % length) + length) % length
        return pattern[index]
    }

    /// 当前视角的排班（手动覆盖只作用于「我」的班组）
    func shift(on date: Date, crew: Int? = nil) -> ShiftKind {
        let target = crew ?? myCrew
        let key = CalendarX.isoKey(date)
        if target == myCrew, let override = overrides[key] { return override }
        return baseShift(on: date, crew: target)
    }

    func isOverridden(_ date: Date) -> Bool {
        overrides[CalendarX.isoKey(date)] != nil
    }

    /// 让某一天正好是某个班次所需的循环起点（不改当前 anchor，只算出来）
    func alignedAnchor(for date: Date, kind: ShiftKind, crew: Int? = nil) -> Date? {
        guard !pattern.isEmpty, let index = pattern.firstIndex(of: kind) else { return nil }
        let target = crew ?? myCrew
        let length = pattern.count
        let offset = ((index - target * crewStride) % length + length) % length
        return CalendarX.addDays(CalendarX.startOfDay(date), -offset)
    }

    /// 让某一天正好等于循环里「第 index 个」位置所需的循环起点
    func anchorAligned(to date: Date, patternIndex index: Int, crew: Int? = nil) -> Date? {
        guard index >= 0, index < pattern.count else { return nil }
        let target = crew ?? myCrew
        let length = pattern.count
        let offset = ((index - target * crewStride) % length + length) % length
        return CalendarX.addDays(CalendarX.startOfDay(date), -offset)
    }

    /// 用指定循环起点试算某天的班（不动真实数据，给预览用）
    func shiftPreview(on date: Date, anchor: Date, crew: Int? = nil) -> ShiftKind {
        guard !pattern.isEmpty else { return .rest }
        let target = crew ?? myCrew
        let n = CalendarX.daysBetween(anchor, date) + target * crewStride
        let i = ((n % pattern.count) + pattern.count) % pattern.count
        return pattern[i]
    }

    // MARK: 闹钟时间

    /// 某天班次对应的响铃时刻（可能落在前一天晚上）
    /// honorMaster = false 时忽略总开关，用于「下一个闹钟」预览显示
    func alarmDate(on date: Date, honorMaster: Bool = true) -> Date? {
        if honorMaster { guard masterOn else { return nil } }
        let key = CalendarX.isoKey(date)
        guard alarmOff[key] != true else { return nil }
        guard !DayMarks.isOff(key) else { return nil }
        let kind = shift(on: date)
        let def = shiftDef(kind)
        guard !def.isRest, def.alarmEnabled else { return nil }

        let raw = def.startMinute - def.leadMinutes
        let dayShift = raw < 0 ? -1 : 0
        let minutes = (raw + 1440) % 1440
        let base = CalendarX.addDays(CalendarX.startOfDay(date), dayShift)
        return CalendarX.cal.date(byAdding: .minute, value: minutes, to: base)
    }

    /// 某天该班次全部启用闹钟的响铃时刻（含主闹钟与第二/第三闹钟，按时刻升序，便于单日详情展示）
    func alarmDates(on date: Date, honorMaster: Bool = true) -> [Date] {
        guard let primary = alarmDate(on: date, honorMaster: honorMaster) else { return [] }
        let kind = shift(on: date)
        let def = shiftDef(kind)
        var dates = [primary]
        for minute in ExtraAlarmConfig.minutes(for: kind) {
            let dayShift = (def.startMinute < 4 * 60 && minute >= 18 * 60) ? -1 : 0
            let base = CalendarX.addDays(CalendarX.startOfDay(date), dayShift)
            if let fire = CalendarX.cal.date(byAdding: .minute, value: minute, to: base) {
                dates.append(fire)
            }
        }
        return dates.sorted()
    }

    /// 未来 n 天要排进系统的闹钟（已排序，且都会晚于 now）
    func upcomingAlarms(from now: Date = Date(), days: Int = 30, honorMaster: Bool = true) -> [PlannedAlarm] {
        if honorMaster { guard masterOn else { return [] } }
        let today = CalendarX.startOfDay(now)
        var result: [PlannedAlarm] = []

        // 从昨天开始扫，避免漏掉「今晚 23:15 响、对应明天夜班」这类跨天闹钟
        for offset in -1...days {
            let date = CalendarX.addDays(today, offset)
            // 先判断这一天是否需要响铃（未休、未请假/调休、未单日关闭）；
            // 注意：即使主闹钟刚过点，当天尚未到点的第二/第三闹钟仍要保留，不能整天跳过。
            guard let fire = alarmDate(on: date, honorMaster: honorMaster) else { continue }
            let kind = shift(on: date)
            let def = shiftDef(kind)

            if fire > now {
                let minutes = CalendarX.minuteOfDay(fire)
                let dayOffset = CalendarX.daysBetween(date, fire)
                let key = "\(CalendarX.isoKey(date))|\(kind.rawValue)|\(CalendarX.timeLabel(minutes))|\(SoundConfig.currentID)"
                result.append(PlannedAlarm(id: key, fireDate: fire, shiftDate: date,
                                           kind: kind, minutes: minutes, dayOffset: dayOffset))
            }

            // 该班次的「第二 / 第三闹钟」——支持起床、出门、午休最多 3 个闹钟；夜班晚上时刻落在前一天
            let extras: [(tag: String, minute: Int?)] = [
                ("second", SecondAlarmConfig.minute(for: kind)),
                ("third", ThirdAlarmConfig.minute(for: kind))
            ]
            for extra in extras {
                guard let minute = extra.minute else { continue }
                let dayShift = (def.startMinute < 4 * 60 && minute >= 18 * 60) ? -1 : 0
                let base = CalendarX.addDays(CalendarX.startOfDay(date), dayShift)
                if let fireExtra = CalendarX.cal.date(byAdding: .minute, value: minute, to: base),
                   fireExtra > now {
                    let keyExtra = "\(CalendarX.isoKey(date))|\(kind.rawValue)|\(extra.tag)|\(CalendarX.timeLabel(minute))|\(SoundConfig.currentID)"
                    result.append(PlannedAlarm(id: keyExtra, fireDate: fireExtra, shiftDate: date,
                                               kind: kind, minutes: minute, dayOffset: dayShift))
                }
            }
        }

        return Array(result.sorted { $0.fireDate < $1.fireDate }.prefix(days * 3))
    }

    /// 带天气提前量的未来闹钟（明日雨雪/大风/结冰提前 weatherAdvance 分钟），
    /// 让界面展示、桌面小组件与系统实际排程保持完全一致。
    func effectiveUpcomingAlarms(from now: Date = Date(),
                                 days: Int = 30,
                                 honorMaster: Bool = true,
                                 weatherAdvance: Int = 0) -> [PlannedAlarm] {
        let base = upcomingAlarms(from: now, days: days, honorMaster: honorMaster)
        guard weatherAdvance > 0 else { return base }
        let tomorrow = CalendarX.addDays(CalendarX.startOfDay(now), 1)
        return base.compactMap { alarm in
            guard CalendarX.startOfDay(alarm.shiftDate) == tomorrow else { return alarm }
            let fire = alarm.fireDate.addingTimeInterval(-Double(weatherAdvance) * 60)
            guard fire > now else { return nil }
            return PlannedAlarm(
                id: alarm.id + "|w\(weatherAdvance)",
                fireDate: fire,
                shiftDate: alarm.shiftDate,
                kind: alarm.kind,
                minutes: CalendarX.minuteOfDay(fire),
                dayOffset: CalendarX.daysBetween(alarm.shiftDate, fire)
            )
        }
    }

    /// 影响排班/闹钟的字段指纹；用它触发重新排闹钟，避免 booked 变化导致的循环
    var signature: String {
        let p = pattern.map(\.rawValue).joined(separator: ",")
        let s = shifts.map {
            "\($0.kind.rawValue):\($0.startMinute):\($0.hours):\($0.leadMinutes):\($0.alarmEnabled)"
        }.joined(separator: ";")
        let o = overrides.keys.sorted().map { "\($0)=\(overrides[$0]!.rawValue)" }.joined(separator: ",")
        let off = alarmOff.keys.sorted().map { "\($0)=\(alarmOff[$0]!)" }.joined(separator: ",")
        let second = SecondAlarmConfig.all.keys.sorted()
            .map { "\($0)=\(SecondAlarmConfig.all[$0]!)" }.joined(separator: ",")
        let third = ThirdAlarmConfig.all.keys.sorted()
            .map { "\($0)=\(ThirdAlarmConfig.all[$0]!)" }.joined(separator: ",")
        return "\(p)#\(anchor.timeIntervalSince1970)#\(crews)#\(myCrew)#\(s)#\(o)#\(off)#\(masterOn)#\(second)#\(third)#\(SoundConfig.currentID)#\(DayMarks.signature)"
    }
}

// MARK: - 第二 / 第三闹钟配置

/// 某些班次需要多设几个闹钟（起床、出门、午休结束）。独立存在 UserDefaults 里，
/// 不塞进 Plan，避免旧数据解码失败。每个班次最多 3 个闹钟（主闹钟 + 第二 + 第三）。
enum SecondAlarmConfig {
    private static let key = "shiftAlarm.secondAlarms"

    static var all: [String: Int] {
        let raw = UserDefaults.standard.dictionary(forKey: key) ?? [:]
        var out: [String: Int] = [:]
        for (k, v) in raw {
            if let value = v as? Int { out[k] = value }
        }
        return out
    }

    static func minute(for kind: ShiftKind) -> Int? { all[kind.rawValue] }

    static func set(_ minute: Int?, for kind: ShiftKind) {
        var map = all
        if let minute {
            map[kind.rawValue] = minute
        } else {
            map.removeValue(forKey: kind.rawValue)
        }
        UserDefaults.standard.set(map, forKey: key)
    }

    static func replaceAll(_ map: [String: Int]) {
        UserDefaults.standard.set(map, forKey: key)
    }
}

enum ThirdAlarmConfig {
    private static let key = "shiftAlarm.thirdAlarms"

    static var all: [String: Int] {
        let raw = UserDefaults.standard.dictionary(forKey: key) ?? [:]
        var out: [String: Int] = [:]
        for (k, v) in raw {
            if let value = v as? Int { out[k] = value }
        }
        return out
    }

    static func minute(for kind: ShiftKind) -> Int? { all[kind.rawValue] }

    static func set(_ minute: Int?, for kind: ShiftKind) {
        var map = all
        if let minute {
            map[kind.rawValue] = minute
        } else {
            map.removeValue(forKey: kind.rawValue)
        }
        UserDefaults.standard.set(map, forKey: key)
    }

    static func replaceAll(_ map: [String: Int]) {
        UserDefaults.standard.set(map, forKey: key)
    }
}

enum ExtraAlarmConfig {
    static func minutes(for kind: ShiftKind) -> [Int] {
        [SecondAlarmConfig.minute(for: kind), ThirdAlarmConfig.minute(for: kind)].compactMap { $0 }
    }
}

/// 通知 SwiftUI 与 RootView：第二 / 第三闹钟配置变化时立刻刷新界面并触发串行同步
@MainActor
final class ExtraAlarmStore: ObservableObject {
    static let shared = ExtraAlarmStore()
    @Published private(set) var version = 0
    private init() {}

    func touch() { version += 1 }
}

// MARK: - 预设

struct Preset: Identifiable, Hashable {
    var name: String
    var pattern: [ShiftKind]
    var crews: Int
    /// 模板自带的班次定义（名称/颜色/起止时间/提前量）；空表示沿用当前
    var shifts: [ShiftDef] = []
    var id: String { name }
    var workDays: Int { pattern.filter { !$0.isRest }.count }
}

enum Presets {
    /// 标准班次定义（早 / 中 / 夜 / 学 / 休），套用没有自定义班次的模板时用它恢复
    static let standardShifts: [ShiftDef] = [
        ShiftDef(kind: .morning, name: "早班", short: "早", startMinute: 8 * 60,
                 hours: 8, leadMinutes: 30, colorHex: "#FF9F0A", alarmEnabled: true),
        ShiftDef(kind: .afternoon, name: "中班", short: "中", startMinute: 16 * 60,
                 hours: 8, leadMinutes: 30, colorHex: "#0A84FF", alarmEnabled: true),
        ShiftDef(kind: .night, name: "夜班", short: "夜", startMinute: 0,
                 hours: 8, leadMinutes: 45, colorHex: "#BF5AF2", alarmEnabled: true),
        ShiftDef(kind: .study, name: "学习", short: "学", startMinute: 9 * 60,
                 hours: 8, leadMinutes: 30, colorHex: "#0E8A9E", alarmEnabled: true),
        ShiftDef(kind: .rest, name: "休息", short: "休", startMinute: 0,
                 hours: 0, leadMinutes: 0, colorHex: "#D1D1D6", alarmEnabled: false)
    ]

    static let all: [Preset] = [
        Preset(name: "五班三倒",
               pattern: [.study, .morning, .morning, .afternoon, .afternoon,
                         .rest, .night, .night, .rest, .rest],
               crews: 5),
        Preset(name: "做二休二", pattern: [.morning, .morning, .rest, .rest], crews: 1),
        Preset(name: "做一休一", pattern: [.morning, .rest], crews: 1),
        Preset(name: "做五休二",
               pattern: [.morning, .morning, .morning, .morning, .morning, .rest, .rest], crews: 1),
        Preset(name: "四班三倒",
               pattern: [.morning, .morning, .afternoon, .afternoon,
                         .night, .night, .rest, .rest], crews: 4),
        Preset(name: "白夜休休", pattern: [.morning, .night, .rest, .rest], crews: 1),
        Preset(name: "三班轮转",
               pattern: [.morning, .morning, .afternoon, .afternoon,
                         .night, .night, .rest], crews: 1),
        Preset(name: "护士排班（白/小夜/大夜）",
               pattern: [.morning, .morning, .afternoon, .afternoon, .night, .night, .rest, .rest],
               crews: 6,
               shifts: [
                   ShiftDef(kind: .morning, name: "白班", short: "白", startMinute: 8 * 60,
                            hours: 8, leadMinutes: 30, colorHex: "#FF9F0A", alarmEnabled: true),
                   ShiftDef(kind: .afternoon, name: "小夜", short: "小", startMinute: 16 * 60,
                            hours: 8, leadMinutes: 30, colorHex: "#0A84FF", alarmEnabled: true),
                   ShiftDef(kind: .night, name: "大夜", short: "大", startMinute: 0,
                            hours: 8, leadMinutes: 45, colorHex: "#BF5AF2", alarmEnabled: true),
                   ShiftDef(kind: .rest, name: "休息", short: "休", startMinute: 0,
                            hours: 0, leadMinutes: 0, colorHex: "#D1D1D6", alarmEnabled: false)
               ]),
        Preset(name: "做四休二", pattern: [.morning, .morning, .morning, .morning, .rest, .rest], crews: 1,
               shifts: [
                   ShiftDef(kind: .morning, name: "白班", short: "白", startMinute: 8 * 60,
                            hours: 8, leadMinutes: 30, colorHex: "#FF9F0A", alarmEnabled: true)
               ]),
        Preset(name: "大小周",
               pattern: [.morning, .morning, .morning, .morning, .morning, .rest,
                         .morning, .morning, .morning, .morning, .morning, .morning, .rest], crews: 1,
               shifts: [
                   ShiftDef(kind: .morning, name: "白班", short: "白", startMinute: 8 * 60,
                            hours: 8, leadMinutes: 30, colorHex: "#FF9F0A", alarmEnabled: true)
               ]),
        Preset(name: "长白班（做五休二）", pattern: [.morning, .morning, .morning, .morning, .morning, .rest, .rest], crews: 1,
               shifts: [
                   ShiftDef(kind: .morning, name: "白班", short: "白", startMinute: 8 * 60,
                            hours: 8, leadMinutes: 30, colorHex: "#FF9F0A", alarmEnabled: true)
               ]),
        Preset(name: "上 24 休 48", pattern: [.morning, .rest, .rest], crews: 1,
               shifts: [
                   ShiftDef(kind: .morning, name: "值班", short: "值", startMinute: 8 * 60,
                            hours: 24, leadMinutes: 30, colorHex: "#FF453A", alarmEnabled: true)
               ]),
        Preset(name: "做六休一", pattern: [.morning, .morning, .morning, .morning, .morning, .morning, .rest], crews: 1,
               shifts: [
                   ShiftDef(kind: .morning, name: "白班", short: "白", startMinute: 8 * 60,
                            hours: 8, leadMinutes: 30, colorHex: "#FF9F0A", alarmEnabled: true)
               ])
    ]
}

// MARK: - 日期工具

enum CalendarX {
    static var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2          // 周一为一周第一天
        c.timeZone = .current
        return c
    }()

    static func startOfDay(_ date: Date) -> Date { cal.startOfDay(for: date) }

    static func addDays(_ date: Date, _ n: Int) -> Date {
        cal.date(byAdding: .day, value: n, to: date) ?? date
    }

    static func daysBetween(_ a: Date, _ b: Date) -> Int {
        cal.dateComponents([.day], from: startOfDay(a), to: startOfDay(b)).day ?? 0
    }

    /// 0 = 周一 … 6 = 周日
    static func weekdayIndex(_ date: Date) -> Int {
        (cal.component(.weekday, from: date) + 5) % 7
    }

    static func startOfMonth(_ date: Date) -> Date {
        cal.date(from: cal.dateComponents([.year, .month], from: date)) ?? date
    }

    static func startOfWeek(_ date: Date) -> Date {
        addDays(startOfDay(date), -weekdayIndex(date))
    }

    static func addMonths(_ date: Date, _ n: Int) -> Date {
        cal.date(byAdding: .month, value: n, to: startOfMonth(date)) ?? date
    }

    static func daysInMonth(_ date: Date) -> Int {
        cal.range(of: .day, in: .month, for: date)?.count ?? 30
    }

    static func minuteOfDay(_ date: Date) -> Int {
        cal.component(.hour, from: date) * 60 + cal.component(.minute, from: date)
    }

    static func timeLabel(_ minutes: Int) -> String {
        let m = ((minutes % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", m / 60, m % 60)
    }

    private static let isoFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func isoKey(_ date: Date) -> String { isoFormatter.string(from: date) }

    static func date(fromISO string: String) -> Date? { isoFormatter.date(from: string) }

    private static let mdFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日"
        return f
    }()

    static func md(_ date: Date) -> String { mdFormatter.string(from: date) }

    private static let monthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年M月"
        return f
    }()

    static func monthTitle(_ date: Date) -> String { monthFormatter.string(from: date) }

    static func week(_ date: Date) -> String {
        let names = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        let idx = cal.component(.weekday, from: date) - 1
        return names[max(0, min(6, idx))]
    }

    static let weekShort = ["一", "二", "三", "四", "五", "六", "日"]

    /// 「今天 / 明天 / 后天 / 11月27日」
    static func relativeDay(_ date: Date, from now: Date = Date()) -> String {
        switch daysBetween(now, date) {
        case 0: return "今天"
        case 1: return "明天"
        case 2: return "后天"
        default: return md(date)
        }
    }
}
