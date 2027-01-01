import SwiftUI

struct MonthBlock: Identifiable {
    let start: Int
    let end: Int
    let days: [Date]
    var id: Int { start }
}

struct CrewsTab: View {
    @EnvironmentObject private var store: PlanStore
    @ObservedObject private var ledger = SwapLedger.shared
    @State private var weekStart = CalendarX.startOfWeek(Date())
    @State private var showRename = false
    @State private var monthMode = false
    @State private var hideMine = false
    @State private var monthCursor = CalendarX.startOfMonth(Date())
    @State private var detailCrew = -1
    @State private var swapDate = CalendarX.startOfDay(Date())
    @State private var swapShift: ShiftKind = .morning
    @State private var coRestTarget: Int = -1   // -1 = 周末双休；>=0 = 其他班组
    @State private var swapDraft: SwapDraft?
    @State private var pendingCrew: Int?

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
                        headerControlCard
                        if monthMode {
                            monthMatrixCard
                        } else {
                            matrixCard
                        }
                        if !hideMine && !monthMode {
                            myWeekCard
                        }
                        todayRosterCard
                        coRestCard
                        swapCard
                        swapLedgerCard
                        Text(dynamicFooter)
                            .font(.app(12))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                    } else {
                        coRestCard
                        swapLedgerCard
                        emptyCard
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 100)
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
        .sheet(item: $swapDraft) { draft in
            AddSwapSheet(draft: draft)
        }
        .alert(
            "切换到「\(pendingCrew.map { plan.crewName($0) } ?? "")」？",
            isPresented: Binding(
                get: { pendingCrew != nil },
                set: { if !$0 { pendingCrew = nil } }
            )
        ) {
            Button("取消", role: .cancel) { pendingCrew = nil }
            Button("确认切换") {
                if let crew = pendingCrew {
                    store.plan.myCrew = crew
                }
                pendingCrew = nil
            }
        } message: {
            Text("切换后，班表和未来 30 天的闹钟都会改按这个班组重新排。")
        }
    }

    // MARK: 同休查询（约对象 / 朋友 / 家人哪天一起休）

    private var coRestCard: some View {
        let start = CalendarX.startOfDay(Date())
        let otherCrews = (0..<plan.crews).filter { $0 != plan.myCrew }
        let effectiveTarget = (coRestTarget >= 0 && otherCrews.contains(coRestTarget)) ? coRestTarget : -1
        let sharedDays: [Date] = (0..<30).compactMap { offset in
            let d = CalendarX.addDays(start, offset)
            let iso = CalendarX.isoKey(d)
            let myRest = plan.shiftDef(plan.shift(on: d)).isRest || DayMarks.isOff(iso)
            guard myRest else { return nil }
            let partnerRest = effectiveTarget == -1
                ? (CalendarX.weekdayIndex(d) >= 5)
                : plan.shiftDef(plan.shift(on: d, crew: effectiveTarget)).isRest
            return partnerRest ? d : nil
        }

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("同休查询")
                    .font(.app(13, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("未来 30 天共 \(sharedDays.count) 天")
                    .font(.app(12, weight: .semibold))
                    .foregroundStyle(Color.brand)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    coRestPill("周末双休", selected: effectiveTarget == -1) {
                        Haptics.selection()
                        coRestTarget = -1
                    }
                    ForEach(otherCrews, id: \.self) { crew in
                        coRestPill(plan.crewName(crew), selected: effectiveTarget == crew) {
                            Haptics.selection()
                            coRestTarget = crew
                        }
                    }
                }
            }

            if sharedDays.isEmpty {
                Text("未来 30 天没有重合的休息日")
                    .font(.app(12.5))
                    .foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(sharedDays, id: \.self) { day in
                            let diff = CalendarX.daysBetween(start, day)
                            VStack(spacing: 2) {
                                Text("\(CalendarX.cal.component(.month, from: day))/\(CalendarX.cal.component(.day, from: day))")
                                    .font(.app(13.5, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                Text(diff == 0 ? "今天" : "周\(CalendarX.weekShort[CalendarX.weekdayIndex(day)]) · \(diff)天后")
                                    .font(.app(10.5))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.brand.opacity(0.11)))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.brand.opacity(0.25), lineWidth: 0.5))
                        }
                    }
                }
            }
        }
        .card()
    }

    private func coRestPill(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.app(12, weight: .semibold))
                .foregroundStyle(selected ? .white : .secondary)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(Capsule().fill(selected ? Color.brand : Color.restGray))
        }
        .buttonStyle(.plain)
    }

    // MARK: 今天谁上班 / 换班找人

    private var todayRosterCard: some View {
        let today = CalendarX.startOfDay(Date())
        return VStack(alignment: .leading, spacing: 6) {
            Text("今天谁上班")
                .font(.app(13, weight: .semibold))
                .foregroundStyle(.secondary)
            ForEach(0..<plan.crews, id: \.self) { crew in
                let def = plan.shiftDef(plan.shift(on: today, crew: crew))
                Button {
                    detailCrew = crew
                } label: {
                    HStack(spacing: 10) {
                        Text(plan.crewName(crew))
                            .font(.app(14, weight: .semibold))
                            .foregroundStyle(crew == plan.myCrew ? Color.brand : Color.primary)
                        Text(def.name)
                            .font(.app(13))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(def.isRest ? "休息" : def.timeRangeLabel)
                            .font(.app(12))
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.right")
                            .font(.app(12, weight: .semibold))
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
                .font(.app(13, weight: .semibold))
                .foregroundStyle(.secondary)
            DatePicker("日期", selection: $swapDate, displayedComponents: .date)
                .font(.app(14))
            Picker("想换的班", selection: $swapShift) {
                ForEach(plan.kindsInPattern) { k in
                    Text(plan.shiftDef(k).name).tag(k)
                }
            }
            .pickerStyle(.segmented)
            if candidates.isEmpty {
                Text("这天没有休息或同班次的班组")
                    .font(.app(13))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(candidates, id: \.self) { crew in
                    let k = plan.shift(on: swapDate, crew: crew)
                    HStack {
                        Text(plan.crewName(crew))
                            .font(.app(14, weight: .semibold))
                        Text(k == .rest ? "休息，可代班" : "同班次，可对调")
                            .font(.app(12.5))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("记一笔") {
                            Haptics.light()
                            swapDraft = SwapDraft(
                                date: swapDate,
                                crewName: plan.crewName(crew),
                                shiftName: plan.shiftDef(swapShift).name,
                                defaultDirection: k == .rest ? .iOweThem : .mutual
                            )
                        }
                        .font(.app(12, weight: .semibold))
                        .foregroundStyle(Color.brand)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.brand.opacity(0.13)))
                        .buttonStyle(.plain)
                    }
                    .frame(height: 40)
                }
            }
        }
        .card()
    }

    // MARK: 换班欠班账本（独立卡片，单人/多班组均可用）

    private var swapLedgerCard: some View {
        let iOwe = ledger.iOweCount
        let owedMe = ledger.owedToMeCount
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("换班账本")
                    .font(.app(13, weight: .semibold))
                    .foregroundStyle(.secondary)
                if iOwe > 0 || owedMe > 0 {
                    Text("我欠 \(iOwe) · 欠我 \(owedMe)")
                        .font(.app(11, weight: .semibold))
                        .foregroundStyle(Color.brand)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.brand.opacity(0.13)))
                }
                Spacer()
                Button {
                    Haptics.light()
                    swapDraft = SwapDraft(
                        date: swapDate,
                        crewName: "",
                        shiftName: plan.shiftDef(plan.shift(on: swapDate)).isRest ? "" : plan.shiftDef(plan.shift(on: swapDate)).name,
                        defaultDirection: .iOweThem
                    )
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "plus")
                            .font(.app(11, weight: .bold))
                        Text("记换班")
                            .font(.app(12, weight: .semibold))
                    }
                    .foregroundStyle(Color.brand)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.brand.opacity(0.13)))
                }
                .buttonStyle(.plain)
            }

            if ledger.records.isEmpty {
                Text("还没有记录。点右上角「+ 记换班」填写对方姓名，清清楚楚记下是谁欠谁的班。")
                    .font(.app(12.5))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(ledger.records) { rec in
                    let dirColor = directionColor(rec.direction)
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(rec.headline)
                                    .font(.app(13.5, weight: .bold))
                                    .foregroundStyle(rec.settled ? Color.secondary : dirColor)
                                    .strikethrough(rec.settled)
                                if !rec.crewName.isEmpty && rec.crewName != rec.personName {
                                    Text(rec.crewName)
                                        .font(.app(10.5, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1.5)
                                        .background(Capsule().fill(Color.restGray))
                                }
                            }
                            Text(recordSubtitle(rec))
                                .font(.app(12))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Button {
                            Haptics.selection()
                            ledger.toggleSettled(rec.id)
                        } label: {
                            Text(rec.settled ? "已还清" : "待还")
                                .font(.app(11.5, weight: .semibold))
                                .foregroundStyle(rec.settled ? Color.green : dirColor)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(Capsule().fill((rec.settled ? Color.green : dirColor).opacity(0.14)))
                        }
                        .buttonStyle(.plain)
                        Button {
                            ledger.remove(rec.id)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.app(16))
                                .foregroundStyle(.secondary.opacity(0.55))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .card()
    }

    private func directionColor(_ direction: SwapDirection) -> Color {
        switch direction {
        case .iOweThem: return Color.brand
        case .theyOweMe: return Color(hex: "#0A84FF")
        case .mutual: return Color(hex: "#0E8A9E")
        }
    }

    private func recordSubtitle(_ rec: SwapRecord) -> String {
        var parts: [String] = [rec.dateISO]
        if !rec.shiftName.isEmpty { parts.append(rec.shiftName) }
        if !rec.note.isEmpty { parts.append(rec.note) }
        return parts.joined(separator: " · ")
    }

    private var dynamicFooter: String {
        let workDays = plan.pattern.filter { !$0.isRest }.count
        let restDays = plan.pattern.count - workDays
        if plan.crewStride > 0 {
            return "\(plan.patternName)：\(plan.pattern.count) 天一轮（工作 \(workDays) · 休息 \(restDays)），\(plan.crews) 个班组错开 \(plan.crewStride) 天。"
        }
        return "\(plan.patternName)：\(plan.pattern.count) 天一轮（工作 \(workDays) · 休息 \(restDays)）。"
    }

    // MARK: 合并头部控制卡（本周/整月 + 翻页 + 隐藏我的班组）

    private var headerControlCard: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                HStack(spacing: 2) {
                    ForEach([false, true], id: \.self) { isMonth in
                        Button {
                            if monthMode != isMonth {
                                Haptics.selection()
                                withAnimation(.snappy(duration: 0.2)) { monthMode = isMonth }
                            }
                        } label: {
                            Text(isMonth ? "整月" : "本周")
                                .font(.app(12.5, weight: .semibold))
                                .padding(.horizontal, 14)
                                .frame(height: 30)
                                .background {
                                    if monthMode == isMonth {
                                        Capsule().fill(Color.brand)
                                    }
                                }
                                .foregroundStyle(monthMode == isMonth ? Color.white : Color.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(Capsule().fill(Color.restGray))

                Spacer()

                HStack(spacing: 4) {
                    Button {
                        Haptics.selection()
                        shiftPage(by: -1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.app(12, weight: .bold))
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(Color.restGray))
                    }
                    .buttonStyle(.plain)

                    Button(nowLabel) {
                        Haptics.selection()
                        resetToNow()
                    }
                    .font(.app(12, weight: .semibold))
                    .foregroundStyle((monthMode ? isCurrentMonth : isCurrentWeek) ? Color.secondary : Color.brand)
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(Capsule().fill(Color.restGray))
                    .buttonStyle(.plain)

                    Button {
                        Haptics.selection()
                        shiftPage(by: 1)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.app(12, weight: .bold))
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(Color.restGray))
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            HStack {
                Text(monthMode
                     ? CalendarX.monthTitle(monthCursor)
                     : "\(CalendarX.md(weekStart)) – \(CalendarX.md(CalendarX.addDays(weekStart, 6)))")
                    .font(.app(13.5, weight: .semibold))
                Spacer()
                Toggle("隐藏我的班组", isOn: $hideMine)
                    .font(.app(12.5))
                    .fixedSize()
                    .tint(Color.brand)
            }
        }
        .card(padding: 14)
    }

    // MARK: 整月矩阵（三块，每块十天）

    private var monthMatrixCard: some View {
        VStack(spacing: 12) {
            ForEach(monthBlocks) { block in
                VStack(spacing: 6) {
                    HStack {
                        Text("\(block.start)–\(block.end) 日")
                            .font(.app(13, weight: .semibold))
                        Spacer()
                        Text("\(block.end - block.start + 1) 天")
                            .font(.app(11.5))
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 3) {
                        Color.clear.frame(width: 40, height: 22)
                        ForEach(block.days, id: \.self) { day in
                            let isT = CalendarX.startOfDay(day) == today
                            Text("\(CalendarX.cal.component(.day, from: day))")
                                .font(.app(11.5, weight: isT ? .bold : .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(isT ? Color.brand : Color.secondary)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    ForEach((0..<plan.crews).filter { !(hideMine && $0 == plan.myCrew) }, id: \.self) { crew in
                        let isMine = crew == plan.myCrew
                        HStack(spacing: 3) {
                            Text(plan.crewName(crew))
                                .font(.app(12, weight: isMine ? .bold : .semibold))
                                .lineLimit(1)
                                .foregroundStyle(isMine ? Color.brand : Color.primary)
                                .frame(width: 40, alignment: .leading)
                            ForEach(block.days, id: \.self) { day in
                                let def = plan.shiftDef(plan.shift(on: day, crew: crew))
                                let isT = CalendarX.startOfDay(day) == today
                                let c = Color(hex: def.colorHex)
                                Text(def.short)
                                    .font(.app(11.5, weight: .bold))
                                    .foregroundStyle(def.isRest ? Color.secondary : (isT ? Color.white : c))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 26)
                                    .background {
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(def.isRest ? Color.restGray : (isT ? c : c.opacity(0.15)))
                                    }
                            }
                        }
                        .padding(.vertical, isMine ? 2 : 0)
                        .background {
                            if isMine {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.brand.opacity(0.07))
                            }
                        }
                    }
                }
                .card(padding: 14)
            }
        }
    }

    // MARK: 班组矩阵

    private var matrixCard: some View {
        VStack(spacing: 5) {
            HStack(spacing: 3) {
                Color.clear.frame(width: 44, height: 38)
                ForEach(days, id: \.self) { day in
                    let isT = CalendarX.startOfDay(day) == today
                    VStack(spacing: 2) {
                        Text(CalendarX.weekShort[CalendarX.weekdayIndex(day)])
                            .font(.app(11, weight: .semibold))
                            .foregroundStyle(isT ? Color.brand : Color.secondary)
                        Text("\(CalendarX.cal.component(.day, from: day))")
                            .font(.app(13, weight: isT ? .bold : .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(isT ? Color.white : Color.primary)
                            .frame(width: 24, height: 24)
                            .background {
                                if isT { Circle().fill(Color.brand) }
                            }
                    }
                    .frame(maxWidth: .infinity)
                }
            }

            ForEach((0..<plan.crews).filter { !(hideMine && $0 == plan.myCrew) }, id: \.self) { crew in
                let isMine = crew == plan.myCrew
                HStack(spacing: 3) {
                    Button {
                        guard crew != plan.myCrew else { return }
                        Haptics.selection()
                        pendingCrew = crew
                    } label: {
                        Text(plan.crewName(crew))
                            .font(.app(12.5, weight: isMine ? .bold : .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .foregroundStyle(isMine ? Color.brand : Color.secondary)
                            .frame(width: 44, height: 42)
                    }
                    .buttonStyle(.plain)

                    ForEach(days, id: \.self) { day in
                        CrewCell(def: plan.shiftDef(plan.shift(on: day, crew: crew)),
                                 isToday: CalendarX.startOfDay(day) == today)
                    }
                }
                .padding(.vertical, 1.5)
                .background {
                    if isMine {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(Color.brand.opacity(0.08))
                    }
                }
            }

            HStack(spacing: 8) {
                ForEach(plan.kindsInPattern) { kind in
                    HStack(spacing: 3) {
                        Circle()
                            .fill(kind.isRest ? Color.restGray : Color(hex: plan.shiftDef(kind).colorHex))
                            .frame(width: 5.5, height: 5.5)
                        Text(plan.shiftDef(kind).name)
                            .font(.app(11.5))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Text("点班组名切换视角")
                    .font(.app(11.5))
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 6)
            .padding(.horizontal, 4)
        }
        .card(padding: 12)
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
                ForEach(plan.kindsInPattern) { kind in
                    StatItem(def: plan.shiftDef(kind), count: counts[kind] ?? 0)
                }
            }
            HStack {
                Text("上班 \(work) 天 · 休息 \(rest) 天")
                Spacer()
                Text("每天 3 个班顶岗")
            }
            .font(.app(13))
            .foregroundStyle(.secondary)
        }
        .card()
    }

    // MARK: 单人排班时的空态

    private var emptyCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "person.3.sequence.fill")
                .font(.app(34))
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
    var isToday: Bool = false

    var body: some View {
        let color = Color(hex: def.colorHex)
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let solid = isToday && !def.isRest

        Text(def.short)
            .font(.app(13, weight: .bold))
            .foregroundStyle(def.isRest ? Color.secondary : (solid ? Color.white : color))
            .frame(maxWidth: .infinity)
            .frame(height: 40)
            .background {
                if def.isRest {
                    shape.fill(Color.restGray)
                } else if solid {
                    shape.fill(color)
                } else {
                    shape.fill(color.opacity(0.15))
                }
            }
            .overlay {
                if !def.isRest && !solid {
                    shape.strokeBorder(color.opacity(0.25), lineWidth: 0.5)
                }
            }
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
                                .font(.app(14, weight: .semibold))
                            Spacer()
                            Text(def.name)
                                .font(.app(14, weight: .semibold))
                                .foregroundStyle(def.isRest ? Color.secondary : Color(hex: def.colorHex))
                            if !def.isRest {
                                Text(def.timeRangeLabel)
                                    .font(.app(12))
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

// MARK: - 新增换班记录弹窗

struct SwapDraft: Identifiable {
    let id = UUID()
    let date: Date
    let crewName: String
    let shiftName: String
    let defaultDirection: SwapDirection
}

struct AddSwapSheet: View {
    let draft: SwapDraft
    @Environment(\.dismiss) private var dismiss

    @State private var date: Date
    @State private var personName: String
    @State private var crewName: String
    @State private var direction: SwapDirection
    @State private var shiftName: String
    @State private var note: String

    init(draft: SwapDraft) {
        self.draft = draft
        _date = State(initialValue: draft.date)
        _personName = State(initialValue: "")
        _crewName = State(initialValue: draft.crewName)
        _direction = State(initialValue: draft.defaultDirection)
        _shiftName = State(initialValue: draft.shiftName)
        _note = State(initialValue: "")
    }

    private var canSave: Bool {
        !personName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !crewName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("对方信息") {
                    TextField("对方姓名（如：小王）", text: $personName)
                    TextField("所在班组（选填，如：乙班）", text: $crewName)
                }

                Section {
                    Picker("欠班方向", selection: $direction) {
                        ForEach(SwapDirection.allCases) { dir in
                            Text(dir.title).tag(dir)
                        }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("是谁欠谁的班")
                } footer: {
                    Text(direction.hint)
                }

                Section("日期与班次") {
                    DatePicker("换班日期", selection: $date, displayedComponents: .date)
                    TextField("班次（如：早班）", text: $shiftName)
                    TextField("备注（选填）", text: $note)
                }
            }
            .navigationTitle("记录换班")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") {
                        SwapLedger.shared.add(
                            date: date,
                            personName: personName,
                            crewName: crewName,
                            direction: direction,
                            shiftName: shiftName,
                            note: note
                        )
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSave)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
