import SwiftUI

/// 点某一天后弹出的详情：可以在这里直接换日期、改单日班次、开关当天闹钟、恢复规律。
struct DayDetailView: View {
    @EnvironmentObject private var store: PlanStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var marks = DayMarksStore.shared

    @State private var current: Date
    @State private var noteDraft: String = ""

    init(date: Date) {
        _current = State(initialValue: CalendarX.startOfDay(date))
        _noteDraft = State(initialValue: DayMarks.note(CalendarX.isoKey(date)))
    }

    private var plan: Plan { store.plan }
    private var kind: ShiftKind { plan.shift(on: current) }
    private var def: ShiftDef { plan.shiftDef(kind) }
    private var alarm: Date? { plan.alarmDate(on: current) }
    private var overridden: Bool { plan.isOverridden(current) }
    private var isMarkedOff: Bool { DayMarks.isOff(CalendarX.isoKey(current)) }

    private var subtitle: String {
        let crew = plan.crews > 1 ? "\(plan.crewName(plan.myCrew)) · " : ""
        if overridden { return crew + "已手动调整，不跟随规律" }
        return crew + "按「\(plan.patternName)」自动排班"
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 16) {
                        dateHeader

                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                            ForEach(ShiftKind.allCases) { item in
                                let itemDef = store.plan.shiftDef(item)
                                let selected = store.plan.shift(on: current) == item
                                let c = Color(hex: itemDef.colorHex)
                                Button {
                                    Haptics.selection()
                                    store.setOverride(current, kind: item)
                                } label: {
                                    HStack(spacing: 4) {
                                        Circle()
                                            .fill(selected && !itemDef.isRest ? Color.white : (itemDef.isRest ? Color.secondary.opacity(0.6) : c))
                                            .frame(width: 6, height: 6)
                                        Text(itemDef.name)
                                            .font(.app(12.5, weight: .semibold))
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.75)
                                    }
                                    .foregroundStyle(selected ? (itemDef.isRest ? Color.primary : Color.white) : (itemDef.isRest ? Color.secondary : c))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 42)
                                    .background {
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(selected ? (itemDef.isRest ? Color.restGray : c) : (itemDef.isRest ? Color.restGray : c.opacity(0.13)))
                                    }
                                    .overlay {
                                        if selected && itemDef.isRest {
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .strokeBorder(Color.secondary.opacity(0.45), lineWidth: 1.2)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        detailCard
                        alarmCard
                        marksCard

                        if overridden {
                            Button("恢复为循环规律") {
                                store.clearOverride(current)
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.red)
                        }
                    }
                    .padding(16)
                }

                // 固定在底部（不再放进 ScrollView，避免被滚出可视区 / 被玻璃层挡住）
                Button("完成") { dismiss() }
                    .buttonStyle(PrimaryButtonStyle())
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 10)
                    .background(Color.pageBackground)
            }
            .background(Color.pageBackground)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(false)
        .onChange(of: current) { _, newDate in
            noteDraft = DayMarks.note(CalendarX.isoKey(newDate))
        }
    }

    // MARK: 日期头（可以改日期）

    private var dateHeader: some View {
        let badge = ChinaHolidays.badge(for: current)
        return VStack(spacing: 6) {
            HStack(spacing: 8) {
                Button {
                    current = CalendarX.addDays(current, -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.app(14, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Color.restGray))
                }
                .buttonStyle(.plain)

                DatePicker("", selection: $current, displayedComponents: .date)
                    .datePickerStyle(.compact)
                    .labelsHidden()
                    .environment(\.locale, Locale(identifier: "zh_CN"))

                Text(CalendarX.week(current))
                    .font(.app(15, weight: .medium))
                    .foregroundStyle(.secondary)

                Button {
                    current = CalendarX.addDays(current, 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.app(14, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Color.restGray))
                }
                .buttonStyle(.plain)
            }

            if badge.isFestival {
                Text(badge.isStatutory ? "法定节假日 · \(badge.label)" : badge.label)
                    .font(.app(11.5, weight: .semibold))
                    .foregroundStyle(badge.isStatutory ? Color(hex: "#FF3B30") : Color.brand)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(Capsule().fill((badge.isStatutory ? Color(hex: "#FF3B30") : Color.brand).opacity(0.12)))
            }

            Text(subtitle)
                .font(.app(13))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }

    // MARK: 信息卡

    private var detailCard: some View {
        VStack(spacing: 0) {
            row("班次时间", def.isRest ? "—" : def.timeRangeLabel)
            Divider()
            row("闹钟时间", alarm.map { CalendarX.timeLabel(CalendarX.minuteOfDay($0)) } ?? "—")
            Divider()
            row("提前提醒", def.isRest ? "—" : "\(def.leadMinutes) 分钟")
        }
        .card(padding: 0)
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).fontWeight(.semibold).monospacedDigit()
        }
        .font(.app(14))
        .padding(.horizontal, 14)
        .frame(height: 46)
    }

    private var alarmCard: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("该日闹钟").font(.app(14, weight: .semibold))
                Text(alarmHint).font(.app(13)).foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("", isOn: Binding(
                get: { store.plan.alarmDate(on: current) != nil },
                set: { _ in store.toggleAlarm(current) }
            ))
            .labelsHidden()
            .disabled(def.isRest || !plan.masterOn || isMarkedOff)
        }
        .card()
        .opacity(def.isRest || !plan.masterOn || isMarkedOff ? 0.55 : 1)
    }

    private var marksCard: some View {
        let iso = CalendarX.isoKey(current)
        let isLeave = DayMarks.isLeave(iso)
        let isComp = DayMarks.isComp(iso)
        let overtime = DayMarks.overtimeMinutes(iso)
        let hasAny = DayMarks.hasAnyMark(iso)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("当天标记与备注")
                    .font(.app(13, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if hasAny {
                    Button("清空") {
                        Haptics.light()
                        DayMarks.clear(iso)
                        noteDraft = ""
                        marks.touch()
                    }
                    .font(.app(12, weight: .semibold))
                    .foregroundStyle(.red)
                }
            }
            HStack(spacing: 8) {
                markButton("请假", active: isLeave) {
                    Haptics.selection()
                    DayMarks.toggle(.leave, iso: iso)
                    marks.touch()
                }
                markButton("调休", active: isComp) {
                    Haptics.selection()
                    DayMarks.toggle(.comp, iso: iso)
                    marks.touch()
                }
                markButton(overtime > 0 ? "加班 +\(overtime / 60)h" : "加班", active: overtime > 0) {
                    Haptics.selection()
                    DayMarks.toggle(.overtime, iso: iso)
                    marks.touch()
                }
            }

            TextField("添加简短备注（如体检、交接、换班）", text: $noteDraft)
                .font(.app(13.5))
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.restGray))
                .submitLabel(.done)
                .onChange(of: noteDraft) { _, newValue in
                    DayMarks.setNote(newValue, iso: iso)
                    marks.touch()
                }

            Text(explanation(isLeave: isLeave, isComp: isComp, overtime: overtime))
                .font(.app(12))
                .foregroundStyle(.secondary)
        }
        .card()
    }

    private func explanation(isLeave: Bool, isComp: Bool, overtime: Int) -> String {
        if isLeave || isComp { return "当天闹钟已跳过" }
        if overtime > 0 { return "下班时间延长 \(overtime) 分钟（已计入实时活动）" }
        return "请假 / 调休会跳过当天闹钟；加班会延长下班时间"
    }

    private func markButton(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.app(14, weight: .semibold))
                .foregroundStyle(active ? .white : .primary)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(active ? Color.brand : Color.restGray)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var alarmHint: String {
        if def.isRest { return "休息日不设闹钟" }
        if isMarkedOff { return "已标记请假/调休，当天闹钟已跳过" }
        if !plan.masterOn { return "总开关已关闭" }
        return alarm == nil ? "已关闭" : "会覆盖静音，全屏响铃"
    }
}
