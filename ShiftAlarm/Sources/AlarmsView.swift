import SwiftUI

struct AlarmsTab: View {
    @EnvironmentObject private var store: PlanStore
    @ObservedObject private var service = AlarmService.shared
    @ObservedObject private var weather = WeatherService.shared

    private var plan: Plan { store.plan }
    private var upcoming: [PlannedAlarm] { plan.upcomingAlarms(days: 8) }

    /// 系统里已经排到哪天（用来确认 30 天窗口还够不够）
    private var horizonText: String {
        guard plan.masterOn else { return "已暂停" }
        guard let last = plan.upcomingAlarms(days: AlarmService.horizonDays).last else { return "还没排" }
        return CalendarX.md(last.shiftDate)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    heroCard
                    weatherBanner
                    sleepCard
                    authCard
                    testCard
                    SectionHeader(title: "接下来的闹钟", trailing: "共 \(upcoming.count) 个")
                    listCard
                    Text("周期轮班不是「每周重复」，所以实现上把未来 30 天展开成一批一次性系统闹钟；增删班次或改时间后会自动重排，每次回到 App 也会自动补排。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 28)
            }
            .background(Color.pageBackground)
            .navigationTitle("闹钟")
            .refreshable {
                await service.refreshAuth()
                let booked = await service.sync(plan: store.plan)
                store.plan.booked = booked
            }
        }
    }

    @ViewBuilder
    private var weatherBanner: some View {
        if let note = weather.note {
            HStack(spacing: 10) {
                Image(systemName: "cloud.rain.fill")
                    .foregroundStyle(Color.brand)
                Text(note)
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
            }
            .padding(.horizontal, 14)
            .frame(height: 46)
            .background(Color.brand.opacity(0.14))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var sleepCard: some View {
        HStack(spacing: 10) {
            Image(systemName: "bed.double.fill")
                .foregroundStyle(Color.brand)
            Text(SleepAdvice.suggestion(plan: plan))
                .font(.system(size: 13, weight: .semibold))
            Spacer()
        }
        .padding(.horizontal, 14)
        .frame(height: 46)
        .card(padding: 0)
    }

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("总开关")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.66))
                Spacer()
                Toggle("", isOn: Binding(
                    get: { plan.masterOn },
                    set: { store.plan.masterOn = $0 }
                ))
                .labelsHidden()
                .tint(Color.brand)
            }

            if let next = upcoming.first {
                Text(CalendarX.timeLabel(next.minutes))
                    .font(.system(size: 50, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text("\(CalendarX.relativeDay(next.fireDate)) \(CalendarX.week(next.fireDate)) · \(plan.shiftDef(next.kind).name) \(CalendarX.timeLabel(plan.shiftDef(next.kind).startMinute)) 开始")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.7))
            } else {
                Text("--:--")
                    .font(.system(size: 50, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.45))
                Text(plan.masterOn ? "未来 30 天没有需要响铃的班次" : "总开关已关闭，所有闹钟暂停")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.7))
            }

            HStack {
                Text("已排入系统 \(plan.booked.count) 个 · 排到 \(horizonText)")
                    .foregroundStyle(.white.opacity(0.6))
                Spacer()
                Button {
                    Task {
                        let booked = await service.sync(plan: store.plan)
                        store.plan.booked = booked
                    }
                } label: {
                    Text("重新同步")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(hex: "#FFB340"))
                }
                .buttonStyle(.plain)
            }
            .font(.system(size: 13))
        }
        .padding(16)
        .background {
            ZStack {
                LinearGradient(colors: [Color(hex: "#1B1F2E"), Color(hex: "#0C0E15")],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                RadialGradient(colors: [Color.brand.opacity(0.4), .clear],
                               center: .topTrailing, startRadius: 10, endRadius: 240)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var authCard: some View {
        HStack(spacing: 11) {
            Image(systemName: service.auth == .granted ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                .font(.system(size: 19))
                .foregroundStyle(service.auth == .granted ? .green : Color.orange)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color.restGray))

            VStack(alignment: .leading, spacing: 2) {
                Text("系统闹钟权限")
                    .font(.system(size: 13.5, weight: .semibold))
                Text(authDetail)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer()

            Button(service.auth == .granted ? "管理" : "去授权") {
                Task { await service.requestAuth() }
            }
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(service.auth == .granted ? Color.restGray : Color.brand))
            .foregroundStyle(service.auth == .granted ? Color.primary : .white)
            .buttonStyle(.plain)
        }
        .card()
    }

    private var authDetail: String {
        switch service.auth {
        case .granted: return "已授权，静音与专注模式下也会响铃"
        case .denied: return "已拒绝，闹钟不会响；请到系统设置里打开"
        case .unknown: return "未授权，系统闹钟不会响铃"
        }
    }

    // MARK: 试验闹钟

    private var testCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color.brand)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Color.brand.opacity(0.12)))

                VStack(alignment: .leading, spacing: 2) {
                    Text("试验闹钟")
                        .font(.system(size: 14, weight: .semibold))
                    Text(testHint)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                Spacer()

                Button(service.testAlarmID == nil ? "试一下" : "取消") {
                    Task {
                        if service.testAlarmID == nil {
                            await service.scheduleTestAlarm(in: 20)
                        } else {
                            await service.cancelTestAlarm()
                        }
                    }
                }
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 13)
                .padding(.vertical, 7)
                .background(Capsule().fill(service.testAlarmID == nil ? Color.brand : Color.restGray))
                .foregroundStyle(service.testAlarmID == nil ? Color.white : Color.primary)
                .buttonStyle(.plain)
            }

            if let fire = service.testFireDate, service.testAlarmID != nil {
                HStack(spacing: 6) {
                    Text("锁屏也会响 · 现在把手机锁上试")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(timerInterval: Date()...max(fire, Date().addingTimeInterval(1)), countsDown: true)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color.brand)
                }
            }
        }
        .card()
    }

    private var testHint: String {
        if service.testAlarmID != nil {
            return "已排好，20 秒后响 —— 现在锁屏，等它叫"
        }
        return "点一下，20 秒后由系统闹钟叫你。用来确认免费签名下闹钟真的能响"
    }

    private var listCard: some View {
        VStack(spacing: 0) {
            if upcoming.isEmpty {
                Text(plan.masterOn ? "暂无闹钟" : "总开关已关闭")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 22)
            } else {
                ForEach(upcoming) { alarm in
                    AlarmRow(alarm: alarm,
                             def: plan.shiftDef(alarm.kind),
                             isOn: store.plan.alarmDate(on: alarm.shiftDate) != nil) {
                        store.toggleAlarm(alarm.shiftDate)
                    }
                    .padding(.vertical, 10)
                    .padding(.horizontal, 14)

                    if alarm.id != upcoming.last?.id {
                        Divider()
                    }
                }
            }
        }
        .card(padding: 0)
    }
}

struct AlarmRow: View {
    let alarm: PlannedAlarm
    let def: ShiftDef
    let isOn: Bool
    let onToggle: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(CalendarX.timeLabel(alarm.minutes))
                .font(.system(size: 19, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .frame(width: 62, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                Text("\(CalendarX.md(alarm.fireDate)) \(CalendarX.week(alarm.fireDate))")
                    .font(.system(size: 13, weight: .semibold))
                HStack(spacing: 4) {
                    Circle()
                        .fill(Color(hex: def.colorHex))
                        .frame(width: 6, height: 6)
                    Text("\(def.name) \(def.timeRangeLabel)")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            Toggle("", isOn: Binding(get: { isOn }, set: { _ in onToggle() }))
                .labelsHidden()
                .tint(.green)
        }
    }
}
