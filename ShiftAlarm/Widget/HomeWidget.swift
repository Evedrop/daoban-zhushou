import WidgetKit
import SwiftUI
import AppIntents

// 桌面小组件（小 / 中）+ 锁屏组件（inline / rectangular）
// 数据来源优先级：
//   1. App Group 共享快照（App 每次同步排班后写入，含单日改班 / 请假 / 加班）
//   2. 没有共享数据时，按用户在组件配置里选的「模板 + 班组 + 起始日」自己算
//      （免费签名不给 App Group 时也能显示）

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

// MARK: - 自配置用到的模板（不依赖 App Group）

enum WidgetShiftKind: String, CaseIterable, AppEnum {
    case morning, afternoon, night, study, rest

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "今天是什么班"

    static var caseDisplayRepresentations: [WidgetShiftKind: DisplayRepresentation] = [
        .morning: "早班",
        .afternoon: "中班",
        .night: "夜班",
        .study: "学习",
        .rest: "休息"
    ]

    var colorHex: String {
        switch self {
        case .morning: return "#FF9F0A"
        case .afternoon: return "#0A84FF"
        case .night: return "#BF5AF2"
        case .study: return "#0E8A9E"
        case .rest: return "#D1D1D6"
        }
    }

    var startMinute: Int {
        switch self {
        case .morning, .rest: return 8 * 60
        case .afternoon: return 16 * 60
        case .night: return 0
        case .study: return 9 * 60
        }
    }

    var hours: Int {
        switch self {
        case .rest: return 0
        default: return 8
        }
    }

    var lead: Int {
        switch self {
        case .night: return 45
        default: return 30
        }
    }

    var isRest: Bool { self == .rest }

    var defaultName: String {
        switch self {
        case .morning: return "早班"
        case .afternoon: return "中班"
        case .night: return "夜班"
        case .study: return "学习"
        case .rest: return "休息"
        }
    }
}

enum WidgetPreset: String, AppEnum {
    case fiveShift
    case fourShift
    case twoOnTwoOff
    case oneOnOneOff
    case fiveOnTwoOff
    case dayNightRest
    case threeShift
    case nurse
    case fourOnTwoOff
    case bigSmallWeek
    case longDay
    case on24Off48
    case sixOnOneOff

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "排班模板"

    static var caseDisplayRepresentations: [WidgetPreset: DisplayRepresentation] = [
        .fiveShift: "五班三倒",
        .fourShift: "四班三倒",
        .twoOnTwoOff: "做二休二",
        .oneOnOneOff: "做一休一",
        .fiveOnTwoOff: "做五休二",
        .dayNightRest: "白夜休休",
        .threeShift: "三班轮转",
        .nurse: "护士排班（白/小夜/大夜）",
        .fourOnTwoOff: "做四休二",
        .bigSmallWeek: "大小周",
        .longDay: "长白班",
        .on24Off48: "上24休48",
        .sixOnOneOff: "做六休一"
    ]

    var pattern: [WidgetShiftKind] {
        switch self {
        case .fiveShift:
            return [.study, .morning, .morning, .afternoon, .afternoon,
                    .rest, .night, .night, .rest, .rest]
        case .fourShift:
            return [.morning, .morning, .afternoon, .afternoon,
                    .night, .night, .rest, .rest]
        case .twoOnTwoOff:
            return [.morning, .morning, .rest, .rest]
        case .oneOnOneOff:
            return [.morning, .rest]
        case .fiveOnTwoOff:
            return [.morning, .morning, .morning, .morning, .morning, .rest, .rest]
        case .dayNightRest:
            return [.morning, .night, .rest, .rest]
        case .threeShift:
            return [.morning, .morning, .afternoon, .afternoon, .night, .night, .rest]
        case .nurse:
            return [.morning, .morning, .afternoon, .afternoon, .night, .night, .rest, .rest]
        case .fourOnTwoOff:
            return [.morning, .morning, .morning, .morning, .rest, .rest]
        case .bigSmallWeek:
            return [.morning, .morning, .morning, .morning, .morning, .rest,
                    .morning, .morning, .morning, .morning, .morning, .morning, .rest]
        case .longDay:
            return [.morning, .morning, .morning, .morning, .morning, .rest, .rest]
        case .on24Off48:
            return [.morning, .rest, .rest]
        case .sixOnOneOff:
            return [.morning, .morning, .morning, .morning, .morning, .morning, .rest]
        }
    }

    var crewCount: Int {
        switch self {
        case .fiveShift: return 5
        case .fourShift: return 4
        case .nurse: return 6
        default: return 1
        }
    }

    /// 这个模板下某类班次怎么称呼
    func displayName(for kind: WidgetShiftKind) -> String {
        switch (self, kind) {
        case (.nurse, .morning): return "白班"
        case (.nurse, .afternoon): return "小夜"
        case (.nurse, .night): return "大夜"
        case (.on24Off48, .morning): return "值班"
        case (.longDay, .morning), (.fourOnTwoOff, .morning), (.bigSmallWeek, .morning), (.sixOnOneOff, .morning):
            return "白班"
        default:
            return kind.defaultName
        }
    }

    func hours(for kind: WidgetShiftKind) -> Int {
        if self == .on24Off48, kind == .morning { return 24 }
        return kind.hours
    }
}

// MARK: - Widget 配置意图

struct ShiftWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "倒班助手小组件"
    static var description = IntentDescription("选择排班模板和班组，组件会自己算出今天班次和下一个闹钟。")

    @Parameter(title: "排班模板")
    var preset: WidgetPreset?

    @Parameter(title: "我的班组（第几个）", default: 1)
    var crew: Int

    @Parameter(title: "循环起始日")
    var anchor: Date?

    @Parameter(title: "今天是什么班（对齐用，最省事）")
    var todayShift: WidgetShiftKind?

    init() {
        preset = .fiveShift
        crew = 1
        anchor = Date()
        todayShift = nil
    }
}

// MARK: - 自己算（没有共享数据时的回退）

enum WidgetPlanMath {
    static func compute(configuration: ShiftWidgetIntent, now: Date) -> HomeWidgetSnapshot {
        let cal = Calendar(identifier: .gregorian)
        let today = cal.startOfDay(for: now)
        let anchor = cal.startOfDay(for: configuration.anchor ?? now)
        let days = cal.dateComponents([.day], from: anchor, to: today).day ?? 0

        let preset = configuration.preset ?? .fiveShift
        let pattern = preset.pattern

        // 对齐方式一（最省事）：直接指定「今天是什么班」
        if let todayShift = configuration.todayShift, let base = pattern.firstIndex(of: todayShift) {
            func kind(on date: Date) -> WidgetShiftKind {
                let d = cal.dateComponents([.day], from: today, to: date).day ?? 0
                let i = ((base + d) % pattern.count + pattern.count) % pattern.count
                return pattern[i]
            }
            return makeSnapshot(preset: preset, kind: kind, today: today, now: now)
        }

        // 对齐方式二：循环起始日 + 我的班组
        let crews = preset.crewCount
        let stride = (crews > 1 && pattern.count % crews == 0) ? pattern.count / crews : 0
        let crew = max(0, configuration.crew - 1)
        func kind2(on date: Date) -> WidgetShiftKind {
            let n = (cal.dateComponents([.day], from: anchor, to: date).day ?? 0) + crew * stride
            let i = ((n % pattern.count) + pattern.count) % pattern.count
            return pattern[i]
        }
        return makeSnapshot(preset: preset, kind: kind2, today: today, now: now)
    }

    private static func makeSnapshot(preset: WidgetPreset,
                                     kind: (Date) -> WidgetShiftKind,
                                     today: Date,
                                     now: Date) -> HomeWidgetSnapshot {
        let cal = Calendar(identifier: .gregorian)
        let todayKind = kind(today)
        let todayName = todayKind == .rest ? "休息" : preset.displayName(for: todayKind)

        var nextLabel = "—"
        var nextTitle = "暂无闹钟"

        for offset in 0...10 {
            guard let date = cal.date(byAdding: .day, value: offset, to: today) else { continue }
            let k = kind(date)
            guard !k.isRest else { continue }
            let fire = cal.date(byAdding: .minute, value: k.startMinute - k.lead, to: date) ?? date
            guard fire > now else { continue }
            nextLabel = timeLabel(minuteOfDay(fire))
            nextTitle = md(date) + " · " + preset.displayName(for: k)
            break
        }

        return HomeWidgetSnapshot(
            todayShift: todayName,
            todayColorHex: todayKind.colorHex,
            todayTime: todayKind.isRest ? "今天不用上班" : timeRange(start: todayKind.startMinute, hours: preset.hours(for: todayKind)),
            nextAlarmLabel: nextLabel,
            nextAlarmTitle: nextTitle,
            updatedAt: now
        )
    }

    private static func timeRange(start: Int, hours: Int) -> String {
        let end = (start + hours * 60) % 1440
        return timeLabel(start) + "–" + timeLabel(end)
    }
}

// MARK: - Provider

struct ShiftHomeProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ShiftHomeEntry { .placeholder }

    func snapshot(for configuration: ShiftWidgetIntent, in context: Context) async -> ShiftHomeEntry {
        loadEntry(configuration: configuration)
    }

    func timeline(for configuration: ShiftWidgetIntent, in context: Context) async -> Timeline<ShiftHomeEntry> {
        let entry = loadEntry(configuration: configuration)
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date()
        return Timeline(entries: [entry], policy: .after(next))
    }

    private func loadEntry(configuration: ShiftWidgetIntent) -> ShiftHomeEntry {
        let now = Date()
        // 心跳：记录小组件读数据的时刻（App 设置页会显示）
        if let defaults = UserDefaults(suiteName: widgetSuiteName) {
            defaults.set(now, forKey: "widget.lastRead")
        }
        // 优先用 App 写的共享快照（含改班 / 请假 / 加班）
        if let defaults = UserDefaults(suiteName: widgetSuiteName),
           let data = defaults.data(forKey: widgetSnapshotKey),
           let snapshot = try? JSONDecoder().decode(HomeWidgetSnapshot.self, from: data) {
            return ShiftHomeEntry(date: now, snapshot: snapshot)
        }
        // 没共享数据 → 按配置自己算
        return ShiftHomeEntry(date: now, snapshot: WidgetPlanMath.compute(configuration: configuration, now: now))
    }
}

// MARK: - 视图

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
                    Text("读取不到共享数据")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct ShiftHomeWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "ShiftHomeWidget",
                               intent: ShiftWidgetIntent.self,
                               provider: ShiftHomeProvider()) { entry in
            ShiftHomeWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("倒班助手")
        .description("今天班次和下一个闹钟（没共享数据时按模板自算）")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryInline, .accessoryRectangular])
    }
}

// MARK: - 本地日期格式化（Widget target 里没有 CalendarX）

private func timeLabel(_ minutes: Int) -> String {
    let m = ((minutes % 1440) + 1440) % 1440
    return String(format: "%02d:%02d", m / 60, m % 60)
}

private func minuteOfDay(_ date: Date) -> Int {
    let c = Calendar.current
    return c.component(.hour, from: date) * 60 + c.component(.minute, from: date)
}

private func md(_ date: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "zh_CN")
    f.dateFormat = "M月d日"
    return f.string(from: date)
}
