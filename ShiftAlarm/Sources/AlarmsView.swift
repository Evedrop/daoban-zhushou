import SwiftUI
import UIKit

struct AlarmsTab: View {
    @EnvironmentObject private var store: PlanStore
    @ObservedObject private var service = AlarmService.shared
    @ObservedObject private var weather = WeatherService.shared
    @ObservedObject private var memoStore = ShiftMemoStore.shared
    @ObservedObject private var marks = DayMarksStore.shared
    @ObservedObject private var extraAlarms = ExtraAlarmStore.shared
    @State private var memoTarget: MemoEditTarget?

    private var plan: Plan { store.plan }
    private var upcoming: [PlannedAlarm] {
        _ = extraAlarms.version
        return plan.effectiveUpcomingAlarms(days: 8, weatherAdvance: weather.advanceMinutes)
    }

    private var nextAccent: Color {
        upcoming.first.map { Color(hex: plan.shiftDef($0.kind).colorHex) } ?? Color.brand
    }

    /// 系统里已经排到哪天（用来确认 30 天窗口还够不够）
    private var horizonText: String {
        guard plan.masterOn else { return "已暂停" }
        guard let last = plan.upcomingAlarms(days: AlarmService.horizonDays).last else { return "还没排" }
        return CalendarX.md(last.shiftDate)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    heroCard
                    weatherCard
                    sleepCard
                    if service.auth != .granted {
                        authCard
                    }
                    testCard
                    SectionHeader(title: "接下来的闹钟", trailing: "共 \(upcoming.count) 个")
                    listCard
                    Text("周期轮班会展开成未来 30 天的一次性系统闹钟；增删班次或回到 App 时会自动同步。")
                        .font(.app(12))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 100)
            }
            .background(Color.pageBackground)
            .navigationTitle("闹钟")
            .refreshable {
                weather.refresh()
                await service.refreshAuth()
                await service.syncStore(store, record: true)
            }
            .sheet(item: $memoTarget) { target in
                MemoEditorSheet(target: target)
            }
        }
    }

    private var weatherCard: some View {
        let isAlert = weather.note != nil
        let iconColor: Color = isAlert ? Color.brand : (weather.lastError == nil ? Color(hex: "#0A84FF") : Color.orange)

        return Button {
            Haptics.light()
            weather.refresh()
        } label: {
            HStack(spacing: 11) {
                Image(systemName: weather.weatherSymbol)
                    .font(.app(15, weight: .semibold))
                    .foregroundStyle(iconColor)
                    .frame(width: 34, height: 34)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(iconColor.opacity(0.14)))

                if let note = weather.note {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(weather.displayCityName) · \(weather.summary ?? "")")
                            .font(.app(13.5, weight: .semibold))
                        Text(note)
                            .font(.app(12))
                            .foregroundStyle(.secondary)
                    }
                } else if let summary = weather.summary {
                    Text("\(weather.displayCityName) · \(summary) · 闹钟按原时间")
                        .font(.app(13.5, weight: .semibold))
                        .lineLimit(1)
                } else if weather.isLoading {
                    Text("正在获取\(weather.displayCityName)天气…")
                        .font(.app(13.5, weight: .medium))
                        .foregroundStyle(.secondary)
                } else {
                    Text("\(weather.displayCityName) · \(weather.lastError ?? "点击获取天气")")
                        .font(.app(13.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Image(systemName: "arrow.clockwise")
                    .font(.app(12, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background {
                if isAlert {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Color.brand.opacity(0.14))
                        .overlay {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .strokeBorder(Color.brand.opacity(0.28), lineWidth: 0.75)
                        }
                }
            }
            .modifier(OptionalCard(enabled: !isAlert))
        }
        .buttonStyle(.plain)
    }

    private var sleepCard: some View {
        HStack(spacing: 11) {
            Image(systemName: "bed.double.fill")
                .font(.app(14, weight: .semibold))
                .foregroundStyle(Color(hex: "#5E5CE6"))
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(hex: "#5E5CE6").opacity(0.14)))
            Text(SleepAdvice.suggestion(plan: plan))
                .font(.app(13.5, weight: .medium))
                .lineLimit(2)
            Spacer()
        }
        .card(padding: 12)
    }

    private var heroCard: some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        let accent = nextAccent

        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                HStack(spacing: 6) {
                    Circle()
                        .fill(accent)
                        .frame(width: 7, height: 7)
                        .shadow(color: accent.opacity(0.7), radius: 4)
                    Text("闹钟总开关")
                        .font(.app(12.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.72))
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { plan.masterOn },
                    set: {
                        Haptics.light()
                        store.plan.masterOn = $0
                    }
                ))
                .labelsHidden()
                .tint(Color.brand)
            }

            if let next = upcoming.first {
                let def = plan.shiftDef(next.kind)
                Text(CalendarX.timeLabel(next.minutes))
                    .font(.app(54, weight: .bold, design: .rounded))
                    .tracking(-1.5)
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.top, 4)

                HStack(spacing: 6) {
                    Text("\(CalendarX.relativeDay(next.fireDate)) \(CalendarX.week(next.fireDate))")
                        .font(.app(13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.78))
                    HStack(spacing: 4) {
                        Circle()
                            .fill(accent)
                            .frame(width: 6, height: 6)
                        Text("\(def.name) \(CalendarX.timeLabel(def.startMinute))")
                            .font(.app(12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(accent.opacity(0.26)))
                    .overlay(Capsule().strokeBorder(accent.opacity(0.4), lineWidth: 0.5))
                }
                .padding(.top, 4)

                let _ = marks.version
                let resolved = memoStore.resolved(date: next.shiftDate, kind: next.kind)
                Button {
                    Haptics.light()
                    memoTarget = MemoEditTarget(date: next.shiftDate, kind: next.kind, shiftName: def.name)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: resolved.isEmpty ? "plus.circle" : "checklist")
                            .font(.app(11, weight: .semibold))
                            .foregroundStyle(resolved.isEmpty ? Color.white.opacity(0.72) : Color(hex: "#FFB340"))
                        Text(resolved.isEmpty ? "添加出门备忘（可按天写）" : resolved.combinedText)
                            .font(.app(12, weight: .medium))
                            .foregroundStyle(.white.opacity(resolved.isEmpty ? 0.75 : 0.90))
                            .lineLimit(1)
                        if !resolved.isEmpty {
                            Image(systemName: "pencil")
                                .font(.app(10, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.5))
                        }
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.white.opacity(resolved.isEmpty ? 0.08 : 0.12)))
                }
                .buttonStyle(.plain)
                .padding(.top, 8)
            } else {
                Text("--:--")
                    .font(.app(54, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.42))
                    .padding(.top, 4)
                Text(plan.masterOn ? "未来 30 天没有需要响铃的班次" : "总开关已关闭，所有闹钟暂停")
                    .font(.app(13))
                    .foregroundStyle(.white.opacity(0.68))
                    .padding(.top, 2)
            }

            Rectangle()
                .fill(Color.white.opacity(0.12))
                .frame(height: 0.5)
                .padding(.vertical, 12)

            HStack {
                Text("已排 \(plan.booked.count) 个 · 排到 \(horizonText)")
                    .foregroundStyle(.white.opacity(0.64))
                    .font(.app(12.5))
                Spacer()
                Button {
                    Haptics.light()
                    Task {
                        await service.syncStore(store, record: true)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.app(11, weight: .bold))
                        Text("同步")
                            .font(.app(12, weight: .semibold))
                    }
                    .foregroundStyle(Color(hex: "#FFB340"))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.white.opacity(0.11)))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(18)
        .background {
            ZStack {
                LinearGradient(colors: [Color(hex: "#141722"), Color(hex: "#0A0C12")],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                RadialGradient(colors: [accent.opacity(0.45), .clear],
                               center: .topTrailing, startRadius: 8, endRadius: 240)
                RadialGradient(colors: [accent.opacity(0.16), .clear],
                               center: .bottomLeading, startRadius: 10, endRadius: 200)
            }
        }
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(Color.white.opacity(0.10), lineWidth: 0.75)
        }
        .shadow(color: Color.black.opacity(0.18), radius: 14, x: 0, y: 8)
    }

    private var authCard: some View {
        HStack(spacing: 11) {
            Image(systemName: "exclamationmark.shield.fill")
                .font(.app(18))
                .foregroundStyle(Color.orange)
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.orange.opacity(0.14)))

            VStack(alignment: .leading, spacing: 2) {
                Text("系统闹钟权限未开启")
                    .font(.app(13.5, weight: .semibold))
                Text(authDetail)
                    .font(.app(12))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer()

            Button("去授权") {
                if service.auth == .unknown {
                    Task { await service.requestAuth() }
                } else if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .font(.app(13, weight: .semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(Color.brand))
            .foregroundStyle(.white)
            .buttonStyle(.plain)
        }
        .card(padding: 13)
    }

    private var authDetail: String {
        switch service.auth {
        case .granted: return "已授权"
        case .denied: return "闹钟不会响，请到系统设置里打开"
        case .unknown: return "授权后静音与专注模式下也能响铃"
        }
    }

    // MARK: 试验闹钟（精简一行）

    private var testCard: some View {
        HStack(spacing: 11) {
            Image(systemName: "waveform.path.ecg")
                .font(.app(15, weight: .semibold))
                .foregroundStyle(Color.brand)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.brand.opacity(0.13)))

            VStack(alignment: .leading, spacing: 1) {
                Text("20 秒真机测试")
                    .font(.app(13.5, weight: .semibold))
                if let fire = service.testFireDate, service.testAlarmID != nil {
                    HStack(spacing: 4) {
                        Text("锁屏等待响铃 ·")
                            .font(.app(12))
                            .foregroundStyle(.secondary)
                        Text(timerInterval: Date()...max(fire, Date().addingTimeInterval(1)), countsDown: true)
                            .font(.app(12, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Color.brand)
                    }
                } else {
                    Text("确认当前签名下闹钟能正常响铃")
                        .font(.app(12))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Button(service.testAlarmID == nil ? "测试" : "取消") {
                Haptics.light()
                Task {
                    if service.testAlarmID == nil {
                        await service.scheduleTestAlarm(in: 20)
                    } else {
                        await service.cancelTestAlarm()
                    }
                }
            }
            .font(.app(12.5, weight: .semibold))
            .padding(.horizontal, 13)
            .padding(.vertical, 6)
            .background(Capsule().fill(service.testAlarmID == nil ? Color.brand : Color.restGray))
            .foregroundStyle(service.testAlarmID == nil ? Color.white : Color.primary)
            .buttonStyle(.plain)
        }
        .card(padding: 12)
    }

    private var listCard: some View {
        VStack(spacing: 0) {
            if upcoming.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "moon.zzz.fill")
                        .font(.app(24))
                        .foregroundStyle(.secondary.opacity(0.6))
                    Text(plan.masterOn ? "近期没有闹钟" : "总开关已关闭")
                        .font(.app(13))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 26)
            } else {
                let _ = marks.version
                ForEach(upcoming) { alarm in
                    let def = plan.shiftDef(alarm.kind)
                    let resolved = memoStore.resolved(date: alarm.shiftDate, kind: alarm.kind)
                    AlarmRow(alarm: alarm,
                             def: def,
                             memoText: resolved.combinedText,
                             isOn: store.plan.alarmDate(on: alarm.shiftDate) != nil,
                             onTapMemo: {
                                 Haptics.light()
                                 memoTarget = MemoEditTarget(date: alarm.shiftDate, kind: alarm.kind, shiftName: def.name)
                             }) {
                        Haptics.selection()
                        store.toggleAlarm(alarm.shiftDate)
                    }
                    .padding(.vertical, 11)
                    .padding(.horizontal, 14)

                    if alarm.id != upcoming.last?.id {
                        Divider().padding(.leading, 30)
                    }
                }
            }
        }
        .card(padding: 0)
    }
}

private struct OptionalCard: ViewModifier {
    let enabled: Bool
    func body(content: Content) -> some View {
        if enabled {
            content.card(padding: 0)
        } else {
            content
        }
    }
}

struct AlarmRow: View {
    let alarm: PlannedAlarm
    let def: ShiftDef
    var memoText: String = ""
    let isOn: Bool
    var onTapMemo: (() -> Void)? = nil
    let onToggle: () -> Void

    var body: some View {
        let color = Color(hex: def.colorHex)
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(def.isRest ? Color.restGray : color)
                .frame(width: 3.5, height: 32)

            Text(CalendarX.timeLabel(alarm.minutes))
                .font(.app(20, weight: .bold, design: .rounded))
                .monospacedDigit()
                .frame(width: 64, alignment: .leading)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("\(CalendarX.md(alarm.fireDate)) \(CalendarX.week(alarm.fireDate))")
                        .font(.app(13, weight: .semibold))
                    if let badge = alarm.slotBadge {
                        Text(badge)
                            .font(.app(10, weight: .bold))
                            .foregroundStyle(color)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(color.opacity(0.14)))
                    }
                }
                HStack(spacing: 5) {
                    Text(def.name)
                        .font(.app(11.5, weight: .semibold))
                        .foregroundStyle(color)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(color.opacity(0.14)))
                    Text(def.timeRangeLabel)
                        .font(.app(12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if !memoText.isEmpty {
                    Button {
                        onTapMemo?()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "checklist")
                                .font(.app(10.5, weight: .semibold))
                            Text(memoText)
                                .font(.app(11.5, weight: .medium))
                                .lineLimit(1)
                        }
                        .foregroundStyle(Color.brand)
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer()

            if let onTapMemo, memoText.isEmpty {
                Button(action: onTapMemo) {
                    Image(systemName: "note.text.badge.plus")
                        .font(.app(14.5))
                        .foregroundStyle(.secondary.opacity(0.7))
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("添加当天出门备忘")
            }

            Toggle("", isOn: Binding(get: { isOn }, set: { _ in onToggle() }))
                .labelsHidden()
                .tint(Color.brand)
        }
    }
}
