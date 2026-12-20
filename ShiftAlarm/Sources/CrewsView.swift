import SwiftUI

struct MonthBlock: Identifiable {
    let start: Int
    let end: Int
    let days: [Date]
    var id: Int { start }
}

struct CrewsTab: View {
    @EnvironmentObject private var store: PlanStore
    @State private var weekStart = CalendarX.startOfWeek(Date())
    @State private var showRename = false
    @State private var monthMode = false
    @State private var hideMine = false
    @State private var monthCursor = CalendarX.startOfMonth(Date())
    @State private var detailCrew = -1
    @State private var swapDate = CalendarX.startOfDay(Date())
    @State private var swapShift: ShiftKind = .morning

    private var plan: Plan { store.plan }
    private var days: [Date] { (0..<7).map { CalendarX.addDays(weekStart, $0) } }
    private var monthBlocks: [MonthBlock] {
        let start = CalendarX.startOfMonth(monthCursor)
        let dim = CalendarX.daysInMonth(start)
        let ranges = [(1, 10), (11, 20), (21, dim)]
        return ranges.compactMap { pair in
            guard pair.0 <= dim else { return nil }
            let end = min(pair.1, dim)
            let days = (pair.0...end).map { CalendarX.addDays(start, $0 - 1) }
            return MonthBlock(start: pair.0, end: end, days: days)
        }
    }

    private var isCurrentMonth: Bool {
        CalendarX.startOfMonth(monthCursor) == CalendarX.startOfMonth(Date())
    }

    private var isCurrentWeek: Bool {
        CalendarX.startOfDay(weekStart) == CalendarX.startOfWeek(Date())
    }

    private var nowLabel: String {
        if monthMode { return isCurrentMonth ? "本月" : "回本月" }
        return isCurrentWeek ? "本周" : "回本周"
    }

    private func shiftPage(by delta: Int) {
        if monthMode {
            monthCursor = CalendarX.addMonths(monthCursor, delta)
        } else {
            weekStart = CalendarX.addDays(weekStart, delta * 7)
        }
    }

    private func resetToNow() {
        monthCursor = CalendarX.startOfMonth(Date())
        weekStart = CalendarX.startOfWeek(Date())
    }
    private var today: Date { CalendarX.startOfDay(Date()) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if plan.crews > 1 {
                        controlsCard
                        weekCard
                        if monthMode {
                            monthMatrixCard
                        } else {
                            matrixCard
                        }
                        if !hideMine && !monthMode {
                            myWeekCard
                        }
                        todayRosterCard
                        swapCard
                        Text("五班三倒：10 天一轮，每班 2 早 · 2 中 · 2 夜 · 1 学 · 3 休；5 个班组错开 2 天，每天恰好 3 个班顶岗。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                    } else {
                        emptyCard
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 28)
            }
            .background(Color.pageBackground)
            .navigationTitle("班组")
            .toolbar {
                if plan.crews > 1 {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("改名") { showRename = true }
                            .font(.subheadline.weight(.semibold))
                    }
                }
            }
        }
        .sheet(isPresented: $showRename) {
            CrewRenameView()
                .environmentObject(store)
        }
        .sheet(isPresented: Binding(
            get: { detailCrew >= 0 },
            set: { if !$0 { detailCrew = -1 } }
        )) {
            CrewDetailSheet(crew: detailCrew)
                .environmentObject(store)
        }
    }

    // MARK: 今天谁上班 / 换班找人

    private var todayRosterCard: some View {
        let today = CalendarX.startOfDay(Date())
        return VStack(alignment: .leading, spacing: 6) {
            Text("今天谁上班")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
            ForEach(0..<plan.crews, id: \.self) { crew in
                let def = plan.shiftDef(plan.shift(on: today, crew: crew))
                Button {
                    detailCrew = crew
                } label: {
                    HStack(spacing: 10) {
                        Text(plan.crewName(crew))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(crew == plan.myCrew ? Color.brand : Color.primary)
                        Text(def.name)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(def.isRest ? "休息" : def.timeRangeLabel)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .frame(height: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .card()
    }

    private var swapCard: some View {
        let target = swapShift
        let candidates = (0..<plan.crews).filter { crew in
            let k = plan.shift(on: swapDate, crew: crew)
            return k == .rest || k == target
        }
        return VStack(alignment: .leading, spacing: 10) {
            Text("换班找人")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
            DatePicker("日期", selection: $swapDate, displayedComponents: .date)
                .font(.system(size: 14))
            Picker("想换的班", selection: $swapShift) {
                ForEach(ShiftKind.allCases) { k in
                    Text(plan.shiftDef(k).name).tag(k)
                }
            }
            .pickerStyle(.segmented)
            if candidates.isEmpty {
                Text("这天没有休息或同班次的班组")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(candidates, id: \.self) { crew in
                    let k = plan.shift(on: swapDate, crew: crew)
                    HStack {
                        Text(plan.crewName(crew))
                            .font(.system(size: 14, weight: .semibold))
                        Text(k == .rest ? "休息，可代班" : "同班次，可对调")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .frame(height: 40)
                }
            }
        }
        .card()
    }

    // MARK: 顶部开关

    private var controlsCard: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                ForEach([false, true], id: \.self) { isMonth in
                    Button {
                        monthMode = isMonth
                    } label: {
                        Text(isMonth ? "整月" : "本周")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(monthMode == isMonth ? Color.brand : Color.restGray))
                            .foregroundStyle(monthMode == isMonth ? Color.white : Color.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            Toggle("隐藏我的班组", isOn: $hideMine)
                .font(.system(size: 13))
        }
        .card(padding: 16)
    }

    // MARK: 整月矩阵（三块，每块十天）

    private var monthMatrixCard: some View {
        VStack(spacing: 16) {
            ForEach(monthBlocks) { block in
                VStack(spacing: 6) {
                    HStack {
                        Text("\(block.start)–\(block.end) 日")
                            .font(.system(size: 13, weight: .semibold))
                        Spacer()
                        Text("\(block.end - block.start + 1) 天")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 3) {
                        Color.clear.frame(width: 40, height: 24)
                        ForEach(block.days, id: \.self) { day in
                            Text("\(CalendarX.cal.component(.day, from: day))")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(CalendarX.startOfDay(day) == today ? Color.brand : Color.secondary)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    ForEach((0..<plan.crews).filter { !(hideMine && $0 == plan.myCrew) }, id: \.self) { crew in
                        HStack(spacing: 3) {
                            Text(plan.crewName(crew))
                                .font(.system(size: 13, weight: crew == plan.myCrew ? .bold : .semibold))
                                .lineLimit(1)
                                .foregroundStyle(crew == plan.myCrew ? Color.brand : Color.primary)
                                .frame(width: 40, alignment: .leading)
                            ForEach(block.days, id: \.self) { day in
                                let def = plan.shiftDef(plan.shift(on: day, crew: crew))
                                Text(def.short)
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(def.isRest ? Color.secondary : Color.white)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 26)
                                    .background(def.isRest ? Color.restGray : Color(hex: def.colorHex))
                                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            }
                        }
                    }
                }
                .card(padding: 16)
            }
        }
    }

    // MARK: 头部（本周 / 整月通用）

    private var weekCard: some View {
        HStack {
            Text(monthMode
                 ? CalendarX.monthTitle(monthCursor)
                 : "\(CalendarX.md(weekStart)) – \(CalendarX.md(CalendarX.addDays(weekStart, 6)))")
                .font(.system(size: 14, weight: .semibold))
            Spacer()
            Button { shiftPage(by: -1) } label: {
                Image(systemName: "chevron.left").frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            Button(nowLabel) { resetToNow() }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle((monthMode ? isCurrentMonth : isCurrentWeek) ? Color.secondary : Color.primary)
                .padding(.horizontal, 10)
                .frame(height: 44)
                .controlGlass(in: Capsule())
                .buttonStyle(.plain)
            Button { shiftPage(by: 1) } label: {
                Image(systemName: "chevron.right").frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
        }
        .card(padding: 16)
    }

    // MARK: 班组矩阵

    private var matrixCard: some View {
        VStack(spacing: 4) {
            HStack(spacing: 3) {
                Color.clear.frame(width: 42, height: 44)
                ForEach(days, id: \.self) { day in
                    VStack(spacing: 1) {
                        Text(CalendarX.weekShort[CalendarX.weekdayIndex(day)])
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text("\(CalendarX.cal.component(.day, from: day))")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(CalendarX.startOfDay(day) == today ? Color.brand : Color.primary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }

            ForEach((0..<plan.crews).filter { !(hideMine && $0 == plan.myCrew) }, id: \.self) { crew in
                HStack(spacing: 3) {
                    Button {
                        store.plan.myCrew = crew
                    } label: {
                        Text(plan.crewName(crew))
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .foregroundStyle(crew == plan.myCrew ? Color.brand : Color.secondary)
                            .frame(width: 42, height: 44)
                            .background {
                                if crew == plan.myCrew {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(Color.brand.opacity(0.12))
                                }
                            }
                    }
                    .buttonStyle(.plain)

                    ForEach(days, id: \.self) { day in
                        CrewCell(def: plan.shiftDef(plan.shift(on: day, crew: crew)))
                    }
                }
            }

            HStack(spacing: 8) {
                ForEach(ShiftKind.allCases) { kind in
                    HStack(spacing: 3) {
                        Circle()
                            .fill(kind.isRest ? Color.restGray : Color(hex: plan.shiftDef(kind).colorHex))
                            .frame(width: 6, height: 6)
                        Text(plan.shiftDef(kind).name)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Text("点班组名切换视角")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 6)
        }
        .card(padding: 11)
    }

    // MARK: 我的这一周

    private var myCounts: [ShiftKind: Int] {
        var result: [ShiftKind: Int] = [:]
        for day in days {
            result[plan.shift(on: day), default: 0] += 1
        }
        return result
    }

    private var myWeekCard: some View {
        let counts = myCounts
        let work = counts.filter { !$0.key.isRest }.reduce(0) { $0 + $1.value }
        let rest = counts[.rest] ?? 0
        return VStack(spacing: 12) {
            HStack {
                Text("本周我的班").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Text(plan.crewName(plan.myCrew)).font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                ForEach(ShiftKind.allCases) { kind in
                    StatItem(def: plan.shiftDef(kind), count: counts[kind] ?? 0)
                }
            }
            HStack {
                Text("上班 \(work) 天 · 休息 \(rest) 天")
                Spacer()
                Text("每天 3 个班顶岗")
            }
            .font(.system(size: 13))
            .foregroundStyle(.secondary)
        }
        .card()
    }

    // MARK: 单人排班时的空态

    private var emptyCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "person.3.sequence.fill")
                .font(.system(size: 34))
                .foregroundStyle(Color.brand)
            Text("没有多班组轮转")
                .font(.headline)
            Text("「\(plan.patternName)」是单人排班。换成五班三倒或四班三倒，就能看到全班组的排版。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("切换到五班三倒") {
                guard let preset = Presets.all.first else { return }
                store.apply(preset: preset)
                store.normalizeCrews()
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(.top, 4)
        }
        .padding(.vertical, 14)
        .card()
    }
}

struct CrewCell: View {
    let def: ShiftDef

    var body: some View {
        Text(def.short)
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(def.isRest ? Color.secondary : Color.white)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(def.isRest ? Color.restGray : Color(hex: def.colorHex))
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

// MARK: - 改名

struct CrewRenameView: View {
    @EnvironmentObject private var store: PlanStore
    @Environment(\.dismiss) private var dismiss

    @State private var drafts: [String] = []

    private let defaults = ["甲班", "乙班", "丙班", "丁班", "戊班", "己班", "庚班", "辛班"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(0..<max(store.plan.crews, 1), id: \.self) { index in
                        HStack(spacing: 10) {
                            Text("\(index + 1)")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.secondary)
                                .frame(width: 14)
                            TextField(defaults[min(index, defaults.count - 1)],
                                      text: binding(index))
                                .textInputAutocapitalization(.never)
                                .submitLabel(.done)
                        }
                    }
                } footer: {
                    Text("最多 6 个字。改完点「完成」，月历、日详情、班组页会一起更新。")
                }

                Section {
                    Button("恢复默认名称") {
                        drafts = defaults
                    }
                }
            }
            .navigationTitle("班组名称")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { save() }
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            var initial = store.plan.crewNames
            while initial.count < store.plan.crews {
                initial.append(defaults[min(initial.count, defaults.count - 1)])
            }
            drafts = initial
        }
    }

    private func binding(_ index: Int) -> Binding<String> {
        Binding(
            get: { index < drafts.count ? drafts[index] : "" },
            set: { newValue in
                var value = newValue.replacingOccurrences(of: "\n", with: "")
                if value.count > 6 { value = String(value.prefix(6)) }
                if index < drafts.count {
                    drafts[index] = value
                } else {
                    while drafts.count <= index { drafts.append("") }
                    drafts[index] = value
                }
            }
        )
    }

    private func save() {
        for index in 0..<store.plan.crews {
            let raw = index < drafts.count ? drafts[index] : ""
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            store.renameCrew(index, to: trimmed.isEmpty ? defaults[min(index, defaults.count - 1)] : trimmed)
        }
        dismiss()
    }
}

// MARK: - 某个班组未来 7 天

struct CrewDetailSheet: View {
    let crew: Int
    @EnvironmentObject private var store: PlanStore

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(0..<7, id: \.self) { offset in
                        let day = CalendarX.addDays(CalendarX.startOfDay(Date()), offset)
                        let def = store.plan.shiftDef(store.plan.shift(on: day, crew: crew))
                        HStack(spacing: 10) {
                            Text("\(CalendarX.md(day)) \(CalendarX.week(day))")
                                .font(.system(size: 14, weight: .semibold))
                            Spacer()
                            Text(def.name)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(def.isRest ? Color.secondary : Color(hex: def.colorHex))
                            if !def.isRest {
                                Text(def.timeRangeLabel)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 50)
                        .card(padding: 0)
                    }
                }
                .padding(16)
            }
            .background(Color.pageBackground)
            .navigationTitle(store.plan.crewName(crew) + " · 未来 7 天")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }
}
