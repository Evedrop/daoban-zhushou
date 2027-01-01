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
    @ObservedObject private var extraAlarms = ExtraAlarmStore.shared
    @State private var month = CalendarX.startOfMonth(Date())
    @State private var route: SheetRoute?
    @State private var shareItem: ShareImageItem?
    @State private var showMonthPicker = false

    private enum SheetRoute: Identifiable {
        case day(Date)
        case settings
        case quickStart
        case memo(PlannedAlarm)

        var id: String {
            switch self {
            case .day(let date): return "day-\(CalendarX.isoKey(date))"
            case .settings: return "settings"
            case .quickStart: return "quickStart"
            case .memo(let alarm): return "memo-\(alarm.id)"
            }
        }
    }

    private var plan: Plan { store.plan }
    private var today: Date { CalendarX.startOfDay(Date()) }

    private var nextAlarm: PlannedAlarm? {
        _ = extraAlarms.version
        return plan.effectiveUpcomingAlarms(from: Date(), days: 30, honorMaster: false, weatherAdvance: weather.advanceMinutes).first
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
                VStack(spacing: 14) {
                    HeroCardView(alarm: nextAlarm, plan: plan, authText: authText, onTapMemo: { alarm in
                        route = .memo(alarm)
                    })
                    monthCard
                    summaryCard
                    upcomingHolidaysCard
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
                    Button("今天") {
                        Haptics.selection()
                        withAnimation(.snappy(duration: 0.22)) { month = CalendarX.startOfMonth(today) }
                    }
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
                case .memo(let alarm):
                    MemoEditorSheet(target: MemoEditTarget(
                        date: alarm.shiftDate,
                        kind: alarm.kind,
                        shiftName: plan.shiftDef(alarm.kind).name
                    ))
                }
            }
            .sheet(item: $shareItem) { item in
                ShareSheet(items: [item.image])
            }
            .sheet(isPresented: $showMonthPicker) {
                MonthJumpSheet(selectedMonth: $month)
            }
        }
    }

    // MARK: 月历卡片（支持左右滑动切月 + 一键分享班表图）

    private var monthCard: some View {
        VStack(spacing: 12) {
            HStack(alignment: .center, spacing: 6) {
                Button {
                    Haptics.selection()
                    showMonthPicker = true
                } label: {
                    HStack(spacing: 4) {
                        Text(CalendarX.monthTitle(month))
                            .font(.app(18, weight: .bold))
                        Image(systemName: "chevron.down")
                            .font(.app(11, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("选择年月快速跳转")

                Text(plan.patternName)
                    .font(.app(11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.restGray))
                Spacer(minLength: 4)

                Button {
                    Haptics.light()
                    if let img = SchedulePosterRenderer.renderImage(month: month, plan: plan) {
                        shareItem = ShareImageItem(image: img)
                    }
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.app(12.5, weight: .bold))
                        .foregroundStyle(Color.brand)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Color.brand.opacity(0.13)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("导出本月班表图片")

                Button {
                    Haptics.selection()
                    withAnimation(.snappy(duration: 0.22)) { month = CalendarX.addMonths(month, -1) }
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
                    withAnimation(.snappy(duration: 0.22)) { month = CalendarX.addMonths(month, 1) }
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

            LazyVGrid(columns: columns, spacing: 5) {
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
                            hasOvertime: DayMarks.overtimeMinutes(iso) > 0,
                            hasNote: !DayMarks.note(iso).isEmpty
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .card(padding: 14)
        .simultaneousGesture(
            DragGesture(minimumDistance: 32)
                .onEnded { value in
                    let dx = value.translation.width
                    let dy = value.translation.height
                    guard abs(dx) > abs(dy) * 1.35, abs(dx) > 44 else { return }
                    Haptics.selection()
                    withAnimation(.snappy(duration: 0.22)) {
                        month = CalendarX.addMonths(month, dx < 0 ? 1 : -1)
                    }
                }
        )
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

    private var monthHolidayWorkDays: Int {
        cells.filter { cell in
            guard cell.inMonth else { return false }
            let iso = CalendarX.isoKey(cell.date)
            return ChinaHolidays.isStatutory(cell.date)
                && !plan.shiftDef(plan.shift(on: cell.date)).isRest
                && !DayMarks.isOff(iso)
        }.count
    }

    private var summaryCard: some View {
        let totalDays = max(1, cells.filter(\.inMonth).count)
        let activeKinds = plan.kindsInPattern.filter { (counts[$0] ?? 0) > 0 }
        return VStack(spacing: 13) {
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
                     + (monthLeaveDays > 0 ? " · 请假 \(monthLeaveDays)" : "")
                     + (monthOvertimeDays > 0 ? " · 加班 \(monthOvertimeDays)" : "")
                     + (monthHolidayWorkDays > 0 ? " · 法定 \(monthHolidayWorkDays)" : ""))
                    .font(.app(12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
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

    // MARK: 接下来的法定节假日

    private var upcomingHolidaysCard: some View {
        let holidays = ChinaHolidays.upcomingMajorHolidays(from: today, limit: 5)
        return VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "接下来的法定节假日", trailing: "点击查看当天")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 9) {
                    ForEach(holidays) { h in
                        let def = plan.shiftDef(plan.shift(on: h.date))
                        Button {
                            Haptics.selection()
                            route = .day(h.date)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack(spacing: 4) {
                                    Text(h.name)
                                        .font(.app(13.5, weight: .bold))
                                        .foregroundStyle(Color(hex: "#FF3B30"))
                                    Spacer(minLength: 4)
                                    ShiftTag(def: def, scale: 0.9)
                                }
                                Text("\(CalendarX.md(h.date)) · \(CalendarX.week(h.date))")
                                    .font(.app(11.5))
                                    .foregroundStyle(.secondary)
                            }
                            .frame(width: 118, alignment: .leading)
                            .padding(11)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.cardBackground))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.cardBorder, lineWidth: 0.75))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }
        }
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
    var hasNote: Bool = false

    private var dayNumber: Int {
        CalendarX.cal.component(.day, from: date)
    }

    var body: some View {
        let badge = ChinaHolidays.badge(for: date)
        VStack(spacing: 2) {
            Text("\(dayNumber)")
                .font(.app(15.5, weight: isToday ? .bold : .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(isToday ? Color.white : (inMonth ? Color.primary : Color.secondary.opacity(0.45)))
                .frame(width: 28, height: 28)
                .background {
                    if isToday {
                        Circle()
                            .fill(Color.brand)
                            .shadow(color: Color.brand.opacity(0.35), radius: 5, y: 2)
                    }
                }

            Text(badge.label)
                .font(.app(9, weight: badge.isFestival ? .semibold : .regular))
                .foregroundStyle(
                    badge.isStatutory
                        ? Color(hex: "#FF3B30")
                        : (badge.isFestival ? Color.brand : Color.secondary.opacity(0.75))
                )
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            ShiftTag(def: def,
                     overridden: overridden,
                     scale: 1.0,
                     style: isToday ? .solid : .soft)
                .opacity(isLeaveOrComp ? 0.45 : 1)
                .padding(.top, 1)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 68)
        .overlay(alignment: .topTrailing) {
            if hasOvertime || isLeaveOrComp || hasNote {
                Circle()
                    .fill(hasOvertime ? Color.brand : (hasNote ? Color(hex: "#0E8A9E") : Color.secondary.opacity(0.7)))
                    .frame(width: 5.5, height: 5.5)
                    .padding(.top, 4)
                    .padding(.trailing, 6)
            }
        }
        .opacity(inMonth ? 1 : 0.42)
        .contentShape(Rectangle())
    }
}

// MARK: - 年月快速跳转弹窗

private struct MonthJumpSheet: View {
    @Binding var selectedMonth: Date
    @Environment(\.dismiss) private var dismiss

    @State private var pickedYear: Int
    @State private var pickedMonth: Int

    private let years = Array(2024...2032)
    private let months = Array(1...12)

    init(selectedMonth: Binding<Date>) {
        _selectedMonth = selectedMonth
        let comps = CalendarX.cal.dateComponents([.year, .month], from: selectedMonth.wrappedValue)
        let y = min(2032, max(2024, comps.year ?? 2026))
        let m = min(12, max(1, comps.month ?? 1))
        _pickedYear = State(initialValue: y)
        _pickedMonth = State(initialValue: m)
    }

    var body: some View {
        NavigationStack {
            HStack(spacing: 0) {
                Picker("年份", selection: $pickedYear) {
                    ForEach(years, id: \.self) { y in
                        Text("\(String(y))年").tag(y)
                    }
                }
                .pickerStyle(.wheel)

                Picker("月份", selection: $pickedMonth) {
                    ForEach(months, id: \.self) { m in
                        Text("\(m)月").tag(m)
                    }
                }
                .pickerStyle(.wheel)
            }
            .padding(.horizontal, 12)
            .navigationTitle("跳转到年月")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("回到本月") {
                        Haptics.selection()
                        withAnimation(.snappy(duration: 0.22)) {
                            selectedMonth = CalendarX.startOfMonth(Date())
                        }
                        dismiss()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("跳转") {
                        Haptics.selection()
                        if let target = CalendarX.cal.date(from: DateComponents(year: pickedYear, month: pickedMonth, day: 1)) {
                            withAnimation(.snappy(duration: 0.22)) {
                                selectedMonth = CalendarX.startOfMonth(target)
                            }
                        }
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.height(320)])
        .presentationDragIndicator(.visible)
    }
}
