import SwiftUI

struct RulesTab: View {
    @EnvironmentObject private var store: PlanStore
    @State private var showQuickStart = false
    @State private var pendingPreset: Preset?

    private var plan: Plan { store.plan }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    quickStartCard
                    patternCard
                    SectionHeader(title: "预设规律", trailing: "点一下立即套用")
                    presetsGrid
                    SectionHeader(title: "编辑循环", trailing: "每天一个班次")
                    cycleCard
                    SectionHeader(title: "循环起点")
                    anchorCard
                    SectionHeader(title: "班次时间")
                    shiftLink
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 100)
            }
            .background(Color.pageBackground)
            .navigationTitle("排班规律")
            .sheet(isPresented: $showQuickStart) {
                QuickStartView()
                    .environmentObject(store)
            }
            .alert(
                "套用「\(pendingPreset?.name ?? "")」？",
                isPresented: Binding(
                    get: { pendingPreset != nil },
                    set: { if !$0 { pendingPreset = nil } }
                )
            ) {
                Button("取消", role: .cancel) { pendingPreset = nil }
                Button("确认套用") {
                    if let preset = pendingPreset {
                        store.apply(preset: preset)
                        store.normalizeCrews()
                    }
                    pendingPreset = nil
                }
            } message: {
                Text("会替换当前循环规律，并清空之前的手动改班和单日关闹钟，未来 30 天闹钟会按新规律重新排。")
            }
        }
    }

    // MARK: 快速排班入口

    private var quickStartCard: some View {
        Button {
            Haptics.light()
            showQuickStart = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "wand.and.stars")
                    .font(.app(17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(LinearGradient(colors: [Color.brand, Color(hex: "#FFB340")],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                    )
                    .shadow(color: Color.brand.opacity(0.3), radius: 6, y: 3)

                VStack(alignment: .leading, spacing: 2) {
                    Text("快速排班")
                        .font(.app(15.5, weight: .semibold))
                        .foregroundStyle(Color.primary)
                    Text("点一天 → 选那天的班 → 后面自动往下排")
                        .font(.app(12.5))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.app(13, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .card(padding: 14)
        }
        .buttonStyle(.plain)
    }

    // MARK: 当前规律

    private var patternCard: some View {
        let workCount = plan.pattern.filter { !$0.isRest }.count
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                Text(plan.patternName)
                    .font(.app(18, weight: .bold))
                Spacer()
                Text("\(plan.pattern.count) 天一轮")
                    .font(.app(11.5, weight: .semibold))
                    .foregroundStyle(Color.brand)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.brand.opacity(0.14)))
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(plan.pattern.indices), id: \.self) { index in
                        VStack(spacing: 4) {
                            Text("\(index + 1)")
                                .font(.app(10, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                            ShiftTag(def: plan.shiftDef(plan.pattern[index]), scale: 1.05)
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            Divider()

            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Text("起始")
                        .foregroundStyle(.secondary)
                    Text("\(CalendarX.md(plan.anchor))")
                        .fontWeight(.semibold)
                }
                .font(.app(12))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color.restGray))

                Text("出勤 \(workCount)/\(plan.pattern.count) 天")
                    .font(.app(12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.restGray))

                if plan.crews > 1 {
                    Text("\(plan.crews) 班组 · 错开 \(plan.crewStride) 天")
                        .font(.app(12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.restGray))
                }
                Spacer()
            }
        }
        .card()
    }

    // MARK: 预设

    private var presetsGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)],
                  spacing: 9) {
            ForEach(Presets.all) { preset in
                PresetCard(preset: preset,
                           selected: isSelected(preset),
                           plan: plan) {
                    if isSelected(preset) { return }
                    pendingPreset = preset
                }
            }
        }
    }

    private func isSelected(_ preset: Preset) -> Bool {
        preset.pattern == plan.pattern && preset.crews == plan.crews
    }

    // MARK: 编辑循环

    private var cycleCard: some View {
        VStack(spacing: 0) {
            ForEach(Array(plan.pattern.indices), id: \.self) { index in
                HStack(spacing: 10) {
                    Text("第 \(index + 1) 天")
                        .font(.app(13, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 62, alignment: .leading)

                    Menu {
                        ForEach(ShiftKind.allCases) { kind in
                            Button(plan.shiftDef(kind).name) {
                                store.plan.pattern[index] = kind
                                store.normalizeCrews()
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            ShiftTag(def: plan.shiftDef(plan.pattern[index]))
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.app(13, weight: .bold))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if plan.pattern.count > 1 {
                        Button {
                            store.plan.pattern.remove(at: index)
                            store.normalizeCrews()
                        } label: {
                            Image(systemName: "minus.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 8)

                if index < plan.pattern.count - 1 {
                    Divider()
                }
            }

            Button {
                store.plan.pattern.append(.rest)
                store.normalizeCrews()
            } label: {
                Label("添加一天", systemImage: "plus")
                    .font(.app(13, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(Color.restGray)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.top, 8)
        }
        .card()
    }

    // MARK: 起始日

    private var anchorCard: some View {
        VStack(spacing: 0) {
            HStack {
                Text("从这天开始循环")
                Spacer()
                DatePicker("", selection: Binding(
                    get: { store.plan.anchor },
                    set: { store.plan.anchor = CalendarX.startOfDay($0) }
                ), displayedComponents: .date)
                .labelsHidden()
            }
            .font(.app(14))
            .padding(.vertical, 4)
        }
        .card()
    }

    private var shiftLink: some View {
        NavigationLink {
            ShiftSettingsView()
                .environmentObject(store)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("早 / 中 / 夜 / 学习的开始时间")
                        .font(.app(14, weight: .medium))
                    Text("时长、提前几分钟响铃")
                        .font(.app(13))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.app(13, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .card()
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 预设卡片

struct PresetCard: View {
    let preset: Preset
    let selected: Bool
    let plan: Plan
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        Button {
            Haptics.selection()
            action()
        } label: {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 4) {
                    Text(preset.name)
                        .font(.app(13.5, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Spacer(minLength: 2)
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.app(14))
                            .foregroundStyle(Color.brand)
                    } else if preset.crews > 1 {
                        Text("\(preset.crews)组")
                            .font(.app(10.5, weight: .bold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Color.restGray))
                    }
                }

                HStack(spacing: 2.5) {
                    ForEach(Array(preset.pattern.indices), id: \.self) { index in
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .fill(preset.pattern[index].isRest
                                  ? Color.restGray
                                  : Color(hex: plan.shiftDef(preset.pattern[index]).colorHex))
                            .frame(height: 7)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background {
                shape.fill(selected ? Color.brand.opacity(0.08) : Color.cardBackground)
            }
            .overlay {
                shape.strokeBorder(selected ? Color.brand : Color.cardBorder,
                                   lineWidth: selected ? 1.5 : 0.75)
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 班次时间设置

struct ShiftSettingsView: View {
    @EnvironmentObject private var store: PlanStore
    @ObservedObject private var memoStore = ShiftMemoStore.shared
    @ObservedObject private var extraAlarms = ExtraAlarmStore.shared

    private let editable: [ShiftKind] = [.morning, .afternoon, .night, .study, .custom1, .custom2, .custom3]

    var body: some View {
        Form {
            Section {
                Button("恢复默认班次（早/中/夜/学/休）") {
                    for def in Presets.standardShifts {
                        store.updateShift(def)
                    }
                }
            } footer: {
                Text("把班次的名称、颜色、开始时间、时长、提前量恢复成默认值。切换排班模板时也会自动套用对应模板的班次定义。")
            }

            let _ = extraAlarms.version
            ForEach(editable) { kind in
                Section {
                    DatePicker("开始时间", selection: startBinding(kind), displayedComponents: .hourAndMinute)
                    Stepper(value: hoursBinding(kind), in: 1...24) {
                        Text("时长 \(store.plan.shiftDef(kind).hours) 小时")
                    }
                    Stepper(value: leadBinding(kind), in: 0...120, step: 5) {
                        Text("提前 \(store.plan.shiftDef(kind).leadMinutes) 分钟")
                    }
                    Toggle("为该班次响铃", isOn: alarmBinding(kind))
                    Toggle("增加第二个闹钟（出门 / 午休）", isOn: secondAlarmBinding(kind))
                    if SecondAlarmConfig.minute(for: kind) != nil {
                        DatePicker("第二个闹钟", selection: secondDateBinding(kind), displayedComponents: .hourAndMinute)
                    }
                    Toggle("增加第三个闹钟", isOn: thirdAlarmBinding(kind))
                    if ThirdAlarmConfig.minute(for: kind) != nil {
                        DatePicker("第三个闹钟", selection: thirdDateBinding(kind), displayedComponents: .hourAndMinute)
                    }
                    TextField("出门备忘（选填，如：带外套、工牌）", text: memoBinding(kind))
                } header: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(Color(hex: store.plan.shiftDef(kind).colorHex))
                            .frame(width: 8, height: 8)
                        Text(store.plan.shiftDef(kind).name)
                    }
                } footer: {
                    Text("每个班次最多可设 3 个闹钟：主闹钟（开始时间 − 提前量）+ 第二/第三闹钟；夜班 00:00（及晚间额外闹钟）会自动落在前一天晚上。「出门备忘」每次该班次都会提醒；若只记某一天，可在班表/闹钟页点「出门备忘」或日历单日详情填写。")
                }
            }
        }
        .navigationTitle("班次时间")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func secondAlarmBinding(_ kind: ShiftKind) -> Binding<Bool> {
        Binding(
            get: { SecondAlarmConfig.minute(for: kind) != nil },
            set: { on in
                if on {
                    let def = store.plan.shiftDef(kind)
                    let fallback = kind == .study
                        ? (13 * 60 + 30)
                        : ((def.startMinute - max(0, def.leadMinutes - 15) + 1440) % 1440)
                    SecondAlarmConfig.set(fallback, for: kind)
                } else {
                    SecondAlarmConfig.set(nil, for: kind)
                }
                ExtraAlarmStore.shared.touch()
            }
        )
    }

    private func secondDateBinding(_ kind: ShiftKind) -> Binding<Date> {
        Binding(
            get: {
                let minute = SecondAlarmConfig.minute(for: kind) ?? (13 * 60 + 30)
                return CalendarX.cal.date(
                    byAdding: .minute,
                    value: minute,
                    to: CalendarX.startOfDay(Date())
                ) ?? Date()
            },
            set: { newValue in
                SecondAlarmConfig.set(CalendarX.minuteOfDay(newValue), for: kind)
                ExtraAlarmStore.shared.touch()
            }
        )
    }

    private func thirdAlarmBinding(_ kind: ShiftKind) -> Binding<Bool> {
        Binding(
            get: { ThirdAlarmConfig.minute(for: kind) != nil },
            set: { on in
                if on {
                    let def = store.plan.shiftDef(kind)
                    let fallback: Int
                    if let second = SecondAlarmConfig.minute(for: kind) {
                        fallback = (second + 15) % 1440
                    } else if kind == .study {
                        fallback = 13 * 60 + 45
                    } else {
                        fallback = (def.startMinute - max(0, def.leadMinutes - 20) + 1440) % 1440
                    }
                    ThirdAlarmConfig.set(fallback, for: kind)
                } else {
                    ThirdAlarmConfig.set(nil, for: kind)
                }
                ExtraAlarmStore.shared.touch()
            }
        )
    }

    private func thirdDateBinding(_ kind: ShiftKind) -> Binding<Date> {
        Binding(
            get: {
                let minute = ThirdAlarmConfig.minute(for: kind) ?? (13 * 60 + 45)
                return CalendarX.cal.date(
                    byAdding: .minute,
                    value: minute,
                    to: CalendarX.startOfDay(Date())
                ) ?? Date()
            },
            set: { newValue in
                ThirdAlarmConfig.set(CalendarX.minuteOfDay(newValue), for: kind)
                ExtraAlarmStore.shared.touch()
            }
        )
    }

    private func startBinding(_ kind: ShiftKind) -> Binding<Date> {        Binding(
            get: {
                let def = store.plan.shiftDef(kind)
                return CalendarX.cal.date(
                    byAdding: .minute,
                    value: def.startMinute,
                    to: CalendarX.startOfDay(Date())
                ) ?? Date()
            },
            set: { newValue in
                var def = store.plan.shiftDef(kind)
                def.startMinute = CalendarX.minuteOfDay(newValue)
                store.updateShift(def)
            }
        )
    }

    private func hoursBinding(_ kind: ShiftKind) -> Binding<Int> {
        Binding(
            get: { store.plan.shiftDef(kind).hours },
            set: { value in
                var def = store.plan.shiftDef(kind)
                def.hours = value
                store.updateShift(def)
            }
        )
    }

    private func leadBinding(_ kind: ShiftKind) -> Binding<Int> {
        Binding(
            get: { store.plan.shiftDef(kind).leadMinutes },
            set: { value in
                var def = store.plan.shiftDef(kind)
                def.leadMinutes = value
                store.updateShift(def)
            }
        )
    }

    private func alarmBinding(_ kind: ShiftKind) -> Binding<Bool> {
        Binding(
            get: { store.plan.shiftDef(kind).alarmEnabled },
            set: { value in
                var def = store.plan.shiftDef(kind)
                def.alarmEnabled = value
                store.updateShift(def)
            }
        )
    }

    private func memoBinding(_ kind: ShiftKind) -> Binding<String> {
        Binding(
            get: { memoStore.rawMemo(for: kind) },
            set: { memoStore.setMemo($0, for: kind) }
        )
    }
}
