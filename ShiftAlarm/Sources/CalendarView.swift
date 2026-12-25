import SwiftUI

struct MonthCell: Identifiable {
    let id: String
    let date: Date
    let inMonth: Bool
}

// MARK: - 月历

struct CalendarTab: View {
    @EnvironmentObject private var store: PlanStore
    @ObservedObject private var service = AlarmService.shared
    @ObservedObject private var marks = DayMarksStore.shared
    @ObservedObject private var weather = WeatherService.shared
    @State private var month = CalendarX.startOfMonth(Date())
    @State private var route: SheetRoute?

    private enum SheetRoute: Identifiable {
        case day(Date)
        case settings
        case quickStart

        var id: String {
            switch self {
            case .day(let date): return "day-\(CalendarX.isoKey(date))"
            case .settings: return "settings"
            case .quickStart: return "quickStart"
            }
        }
    }

    private var plan: Plan { store.plan }
    private var today: Date { CalendarX.startOfDay(Date()) }

    /// 总开关关掉时也要显示「下一个该响的时间」，否则卡片只会写「已关闭」，看不出排的什么
    private var nextAlarm: PlannedAlarm? {
        plan.effectiveUpcomingAlarms(from: Date(), days: 30, honorMaster: false, weatherAdvance: weather.advanceMinutes).first
    }

    private var authText: String {
        switch service.auth {
        case .granted: return "系统闹钟 · 已就绪"
        case .denied: return "未授权 · 点此授权"
        case .unknown: return "系统闹钟"
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    HeroCardView(alarm: nextAlarm, plan: plan, authText: authText)
                    monthCard
                    summaryCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 100)
            }
            .background(Color.pageBackground)
            .navigationTitle("班表")
            .task {
                await service.refreshAuth()
            }
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("今天") { month = CalendarX.startOfMonth(today) }
                        .font(.subheadline.weight(.semibold))
                    Button { route = .quickStart } label: {
                        Image(systemName: "wand.and.stars")
                    }
                    Button { route = .settings } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                }
            }
            .sheet(item: $route) { destination in
                switch destination {
                case .day(let date):
                    DayDetailView(date: date)
                        .environmentObject(store)
                case .settings:
                    SettingsView()
                        .environmentObject(store)
                case .quickStart:
                    QuickStartView()
                        .environmentObject(store)
                }
            }
        }
    }

    // MARK: 月历卡片

    private var monthCard: some View {
        VStack(spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                Text(CalendarX.monthTitle(month))
                    .font(.app(18, weight: .bold))
                Text(plan.patternName)
                    .font(.app(11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.restGray))
                Spacer()
                Button {
                    Haptics.selection()
                    month = CalendarX.addMonths(month, -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.app(12.5, weight: .bold))
                        .foregroundStyle(.primary)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Color.restGray))
                }
                .buttonStyle(.plain)
                Button {
                    Haptics.selection()
                    month = CalendarX.addMonths(month, 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.app(12.5, weight: .bold))
                        .foregroundStyle(.primary)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Color.restGray))
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 0) {
                ForEach(Array(CalendarX.weekShort.enumerated()), id: \.offset) { idx, symbol in
                    Text(symbol)
                        .font(.app(12, weight: .semibold))
                        .foregroundStyle(idx >= 5 ? Color.brand.opacity(0.8) : Color.secondary)
                        .frame(maxWidth: .infinity)
                }
            }

            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(cells) { cell in
                    let iso = CalendarX.isoKey(cell.date)
                    Button {
                        Haptics.selection()
                        route = .day(cell.date)
                    } label: {
                        DayCellView(
                            date: cell.date,
                            def: plan.shiftDef(plan.shift(on: cell.date)),
                            inMonth: cell.inMonth,
                            isToday: CalendarX.startOfDay(cell.date) == today,
                            overridden: plan.isOverridden(cell.date),
                            isLeaveOrComp: DayMarks.isOff(iso),
                            hasOvertime: DayMarks.overtimeMinutes(iso) > 0
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .card(padding: 16)
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
    }

    private var cells: [MonthCell] {
        let lead = CalendarX.weekdayIndex(month)
        let total = CalendarX.daysInMonth(month)
        let count = ((lead + total + 6) / 7) * 7
        return (0..<count).map { index in
            let date = CalendarX.addDays(month, index - lead)
            let inMonth = CalendarX.cal.isDate(date, equalTo: month, toGranularity: .month)
            return MonthCell(id: CalendarX.isoKey(date), date: date, inMonth: inMonth)
        }
    }

    // MARK: 月度统计

    private var counts: [ShiftKind: Int] {
        var result: [ShiftKind: Int] = [:]
        for cell in cells where cell.inMonth {
            let kind = plan.shift(on: cell.date)
            result[kind, default: 0] += 1
        }
        return result
    }

    private var workDays: Int {
        counts.filter { !$0.key.isRest }.reduce(0) { $0 + $1.value }
    }

    private var workHours: Int {
        var totalMinutes = 0
        for cell in cells where cell.inMonth {
            let iso = CalendarX.isoKey(cell.date)
            if DayMarks.isOff(iso) { continue }
            let kind = plan.shift(on: cell.date)
            let def = plan.shiftDef(kind)
            if !def.isRest {
                totalMinutes += def.hours * 60 + DayMarks.overtimeMinutes(iso)
            }
        }
        return Int((Double(totalMinutes) / 60.0).rounded())
    }


    private var monthLeaveDays: Int {
        let start = CalendarX.startOfMonth(month)
        let days = CalendarX.daysInMonth(month)
        var n = 0
        for offset in 0..<days {
            let iso = CalendarX.isoKey(CalendarX.addDays(start, offset))
            if DayMarks.isLeave(iso) || DayMarks.isComp(iso) { n += 1 }
        }
        return n
    }

    private var monthOvertimeDays: Int {
        let start = CalendarX.startOfMonth(month)
        let days = CalendarX.daysInMonth(month)
        var n = 0
        for offset in 0..<days {
            let iso = CalendarX.isoKey(CalendarX.addDays(start, offset))
            if DayMarks.overtimeMinutes(iso) > 0 { n += 1 }
        }
        return n
    }

    private var summaryCard: some View {
        let totalDays = max(1, cells.filter(\.inMonth).count)
        let activeKinds = plan.kindsInPattern.filter { (counts[$0] ?? 0) > 0 }
        return VStack(spacing: 14) {
            // 比例分布色条
            GeometryReader { geo in
                let gap: CGFloat = 2.5
                let usable = max(0, geo.size.width - gap * CGFloat(max(0, activeKinds.count - 1)))
                HStack(spacing: gap) {
                    ForEach(activeKinds) { kind in
                        let c = counts[kind] ?? 0
                        let def = plan.shiftDef(kind)
                        let w = max(6, usable * CGFloat(c) / CGFloat(totalDays))
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .fill(def.isRest ? Color.restGray : Color(hex: def.colorHex))
                            .frame(width: w, height: 7)
                    }
                }
            }
            .frame(height: 7)

            HStack(spacing: 6) {
                ForEach(plan.kindsInPattern) { kind in
                    StatItem(def: plan.shiftDef(kind), count: counts[kind] ?? 0)
                }
            }

            Divider()

            HStack {
                Text("出勤 \(workDays) 天 · 休息 \(counts[.rest] ?? 0) 天"
                     + (monthLeaveDays > 0 ? " · 请假 \(monthLeaveDays) 天" : "")
                     + (monthOvertimeDays > 0 ? " · 加班 \(monthOvertimeDays) 天" : ""))
                    .font(.app(12.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("约 \(workHours) 小时")
                    .font(.app(12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.restGray))
            }
        }
        .card()
    }
}

// MARK: - 单个日期格子

struct DayCellView: View {
    let date: Date
    let def: ShiftDef
    let inMonth: Bool
    let isToday: Bool
    var overridden: Bool = false
    var isLeaveOrComp: Bool = false
    var hasOvertime: Bool = false

    private var dayNumber: Int {
        CalendarX.cal.component(.day, from: date)
    }

    var body: some View {
        VStack(spacing: 4) {
            Text("\(dayNumber)")
                .font(.app(16, weight: isToday ? .bold : .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(isToday ? Color.white : (inMonth ? Color.primary : Color.secondary.opacity(0.45)))
                .frame(width: 30, height: 30)
                .background {
                    if isToday {
                        Circle()
                            .fill(Color.brand)
                            .shadow(color: Color.brand.opacity(0.35), radius: 5, y: 2)
                    }
                }

            ShiftTag(def: def,
                     overridden: overridden,
                     scale: 1.08,
                     style: isToday ? .solid : .soft)
                .opacity(isLeaveOrComp ? 0.45 : 1)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 60)
        .overlay(alignment: .topTrailing) {
            if hasOvertime || isLeaveOrComp {
                Circle()
                    .fill(hasOvertime ? Color.brand : Color.secondary.opacity(0.7))
                    .frame(width: 5.5, height: 5.5)
                    .padding(.top, 5)
                    .padding(.trailing, 7)
            }
        }
        .opacity(inMonth ? 1 : 0.42)
        .contentShape(Rectangle())
    }
}
