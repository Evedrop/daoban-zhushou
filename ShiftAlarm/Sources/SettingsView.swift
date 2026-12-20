import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var store: PlanStore
    @ObservedObject private var service = AlarmService.shared
    @ObservedObject private var calendar = CalendarSync.shared
    @ObservedObject private var watch = SigningWatch.shared
    @ObservedObject private var weather = WeatherService.shared
    @AppStorage(AppFont.storageKey) private var fontScaleRaw = FontScaleChoice.standard.rawValue
    @Environment(\.dismiss) private var dismiss

    @State private var confirmReset = false
    @State private var confirmPurge = false
    @State private var confirmClearBooked = false
    @State private var systemAlarmCount = 0

    // 备份 / 迁移
    @State private var backupURL: URL?
    @State private var showImporter = false
    @State private var importMessage = ""
    @State private var showImportAlert = false

    var body: some View {
        NavigationStack {
            Form {
                Section("排班") {
                    NavigationLink("班次时间与提前量") {
                        ShiftSettingsView()
                            .environmentObject(store)
                    }
                }

                Section("日历") {
                    if calendar.available.isEmpty {
                        Button("加载我手机里的日历") {
                            Task { await calendar.prepare() }
                        }
                    } else {
                        Picker("写入哪个日历", selection: Binding(
                            get: { calendar.selectedID ?? calendar.available.first?.id ?? "" },
                            set: { calendar.selectedID = $0 }
                        )) {
                            ForEach(calendar.available) { choice in
                                Text(choice.title).tag(choice.id)
                            }
                        }
                    }

                    Button {
                        Task { await calendar.sync(plan: store.plan) }
                    } label: {
                        HStack {
                            Text(calendar.isSyncing ? "正在写入…" : "写入未来 30 天班表")
                            Spacer()
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .foregroundStyle(Color.brand)
                        }
                    }
                    .disabled(calendar.isSyncing)

                    Text(calendar.status)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("系统闹钟") {
                    HStack {
                        Text("权限")
                        Spacer()
                        Text(authText)
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("系统里挂着")
                        Spacer()
                        Text("\(systemAlarmCount) 个闹钟")
                            .foregroundStyle(.secondary)
                    }
                    Button("重新申请授权") {
                        Task { await service.requestAuth() }
                    }
                    Button("清除所有系统闹钟", role: .destructive) {
                        confirmPurge = true
                    }
                    if let error = service.lastError {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                signingSection

                Section("闹钟声音") {
                    Picker("响铃音色", selection: Binding(
                        get: { SoundConfig.currentID },
                        set: { newValue in
                            SoundConfig.currentID = newValue
                            Task {
                                let booked = await service.sync(plan: store.plan)
                                store.plan.booked = booked
                            }
                        }
                    )) {
                        ForEach(SoundConfig.options) { option in
                            Text(option.name).tag(option.id)
                        }
                    }
                    Text("当前使用系统默认闹钟音。自定义歌曲线已从仓库移除，需要时把 mp3 放回 VoiceSources/ 重新出包即可恢复。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("字号") {
                    Picker("字号", selection: $fontScaleRaw) {
                        ForEach(FontScaleChoice.allCases) { choice in
                            Text(choice.label).tag(choice.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    Text("全局生效，深浅色自动适配。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("天气城市") {
                    Toggle("自动定位", isOn: Binding(
                        get: { weather.autoLocate },
                        set: { newValue in
                            weather.autoLocate = newValue
                            weather.refresh()
                        }
                    ))
                    Picker("城市", selection: Binding(
                        get: { weather.city },
                        set: { newValue in
                            weather.city = newValue
                            weather.refresh()
                        }
                    )) {
                        ForEach(WeatherService.cities) { city in
                            Text(city.name).tag(city)
                        }
                    }
                    if let name = weather.resolvedCityName {
                        Text("当前天气城市：\(name)" + (weather.autoLocate ? "（定位）" : ""))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("睡眠提醒") {
                    Toggle("睡前提醒我", isOn: Binding(
                        get: { SleepReminder.shared.enabled },
                        set: { value in
                            SleepReminder.shared.enabled = value
                            Task { await SleepReminder.shared.reschedule(plan: store.plan) }
                        }
                    ))
                    Text("按明天班次倒推的入睡时间，提前 20 分钟轻提醒一次。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("桌面小组件") {
                    Text(WidgetBridge.groupAvailable
                         ? "App Group：可用"
                         : "App Group：不可用（签名没给 App Group 权限）")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text("容器：" + WidgetBridge.containerPath)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    if let date = WidgetBridge.lastWrite {
                        Text("上次写入：" + date.formatted(date: .omitted, time: .shortened))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("还没有写入过小组件数据")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if let read = WidgetBridge.lastRead {
                        Text("小组件读取：" + read.formatted(date: .omitted, time: .shortened))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("小组件还没读过数据")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Text("小组件配置参考：模板 \(store.plan.patternName) · 班组 \(store.plan.crewName(store.plan.myCrew))（第 \(store.plan.myCrew + 1) 个）· 起始日 \(CalendarX.isoKey(store.plan.anchor))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text("长按小组件 → 编辑小组件 → 选「今天是什么班」= 今天的班次，最省事")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("重新写入小组件数据") {
                        WidgetBridge.update(plan: store.plan)
                    }
                }

                Section("锁屏卡片") {
                    Button("关闭锁屏 / 灵动岛卡片") {
                        Task { await LiveActivityManager.shared.endActivity() }
                    }
                    Text("下班后会自动消失；万一卡住了点这里立刻清掉。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("自动补排") {
                    if let record = SyncLog.load() {
                        HStack {
                            Text("上次补排")
                            Spacer()
                            Text(SyncLog.timeLabel(record.date))
                                .foregroundStyle(.secondary)
                        }
                        HStack {
                            Text("已排到")
                            Spacer()
                            Text(record.horizon.map { CalendarX.md($0) } ?? "—")
                                .foregroundStyle(.secondary)
                        }
                        HStack {
                            Text("挂起闹钟")
                            Spacer()
                            Text("\(record.total) 个 · 本次新增 \(record.added) 个")
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text("还没有补排记录。回前台或点下面的按钮试一次。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    Button {
                        Task {
                            let result = await service.syncAndRecord(plan: store.plan)
                            store.plan.booked = result.booked
                            backupURL = PlanTransfer.writeTempFile(plan: store.plan)
                            let horizon = result.record.horizon.map { CalendarX.md($0) } ?? "—"
                            announce("已补排：新增 \(result.added) 个，共 \(result.record.total) 个，排到 \(horizon)。")
                        }
                    } label: {
                        Label("立即补排一次", systemImage: "arrow.clockwise")
                    }
                }

                Section("备份与迁移") {
                    if let url = backupURL {
                        ShareLink(item: url) {
                            Label("导出备份文件（.json）", systemImage: "square.and.arrow.up")
                        }
                    } else {
                        Label("备份文件生成失败", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }

                    Button {
                        do {
                            try PlanTransfer.copyToPasteboard(plan: store.plan)
                            announce("已复制到剪贴板。换到另一个安装（比如从 LiveContainer 换到 SideStore 直装）后，用下面的「从剪贴板导入」粘过去。")
                        } catch {
                            announce("复制失败：\(error.localizedDescription)")
                        }
                    } label: {
                        Label("复制备份到剪贴板", systemImage: "doc.on.doc")
                    }

                    Button {
                        showImporter = true
                    } label: {
                        Label("从文件导入备份", systemImage: "square.and.arrow.down")
                    }

                    Button {
                        do {
                            apply(try PlanTransfer.planFromPasteboard(), source: "剪贴板")
                        } catch {
                            announce("导入失败：\(error.localizedDescription)")
                        }
                    } label: {
                        Label("从剪贴板导入备份", systemImage: "doc.on.clipboard")
                    }

                    Text("LiveContainer 里跑的 App 和 SideStore 直装的 App 各有独立容器，数据互不相通；换着装之前先导出一份。导入只搬排班方案，本机闹钟会重新排一遍。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("数据") {
                    HStack {
                        Text("已排入系统")
                        Spacer()
                        Text("\(store.plan.booked.count) 个")
                            .foregroundStyle(.secondary)
                    }
                    Button("清空已排闹钟记录", role: .destructive) {
                        confirmClearBooked = true
                    }
                    Button("恢复默认设置", role: .destructive) {
                        confirmReset = true
                    }
                }

                Section {
                    Text(versionText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text("数据存在本机，换手机不会同步。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.large)
            .task {
                backupURL = PlanTransfer.writeTempFile(plan: store.plan)
                await calendar.prepare()
                await watch.reschedule()
                watch.reloadPendingDates()
                systemAlarmCount = await service.systemAlarmCount()
            }
            .onChange(of: store.plan.signature) { _, _ in
                // 改了排班/班次时间后，备份文件也跟着更新，免得导出到旧数据
                backupURL = PlanTransfer.writeTempFile(plan: store.plan)
            }
            .fileImporter(
                isPresented: $showImporter,
                allowedContentTypes: [.json, .plainText],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    do {
                        let payload = try Data(contentsOf: url)
                        apply(try PlanTransfer.plan(from: payload), source: url.lastPathComponent)
                    } catch {
                        announce("导入失败：\(error.localizedDescription)")
                    }
                case .failure(let error):
                    announce("没读到文件：\(error.localizedDescription)")
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .alert("恢复默认设置？", isPresented: $confirmReset) {
                Button("取消", role: .cancel) {}
                Button("恢复", role: .destructive) { store.resetAll() }
            } message: {
                Text("会清掉自定义规律、班组名称和手动改班。")
            }
            .alert("清除所有系统闹钟？", isPresented: $confirmPurge) {
                Button("取消", role: .cancel) {}
                Button("全部清除", role: .destructive) {
                    Task {
                        let removed = await service.purgeAllSystemAlarms()
                        store.clearBooked()
                        systemAlarmCount = await service.systemAlarmCount()
                        announce("已清除 \(removed) 个系统闹钟。排班数据没动，下次改排班或重开 App 会按排班重新排。")
                    }
                }
            } message: {
                Text("会撤销本 App 在系统里排的全部闹钟，包括记不住 id 的历史遗留。\n想彻底不再响，清完再把「闹钟」页的总开关关掉。")
            }
            .alert("清空已排闹钟记录？", isPresented: $confirmClearBooked) {
                Button("取消", role: .cancel) {}
                Button("清空", role: .destructive) {
                    store.clearBooked()
                    announce("已清空清单。系统里的闹钟还在，要撤销请用上面的「清除所有系统闹钟」。")
                }
            } message: {
                Text("只清掉 App 里「已排入系统」的记录，不会撤销系统里真实的闹钟。")
            }
        }
        .alert("提示", isPresented: $showImportAlert) {
            Button("好", role: .cancel) {}
        } message: {
            Text(importMessage)
        }
    }

    // MARK: 备份

    private func apply(_ imported: Plan, source: String) {
        let name = imported.patternName
        let crew = imported.crewName(imported.myCrew)
        store.importPlan(imported)
        backupURL = PlanTransfer.writeTempFile(plan: store.plan)
        announce("已从\(source)导入：\(name) · \(crew)。本机闹钟会按新排班重新排一遍。")
    }

    private func announce(_ message: String) {
        importMessage = message
        showImportAlert = true
    }

    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "班表闹钟 v\(short) (\(build))"
    }

    // MARK: 签名

    @ViewBuilder
    private var signingSection: some View {
        Section("签名与续签") {
            if let profile = SigningInfo.shared {
                HStack {
                    Text("剩余")
                    Spacer()
                    Text(remainingText)
                        .fontWeight(.semibold)
                        .foregroundStyle(remainingColor)
                }
                HStack {
                    Text("到期时刻")
                    Spacer()
                    Text(SigningInfo.expiryLabel(profile.expires))
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Text("有效期")
                    Spacer()
                    Text(profile.isFreeAccount
                         ? "\(profile.durationDays) 天（免费 Apple ID）"
                         : "\(profile.durationDays) 天")
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Text("掉签提醒")
                    Spacer()
                    Text(watch.enabled ? "已开启" : "未开启")
                        .foregroundStyle(watch.enabled ? .green : .secondary)
                }

                if watch.enabled {
                    ForEach(watch.pendingDates, id: \.self) { date in
                        HStack {
                            Text("待发提醒")
                            Spacer()
                            Text(SigningInfo.expiryLabel(date))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Button("重新排掉签提醒") {
                        Task {
                            await watch.reschedule()
                            announce(watch.status.isEmpty ? "已重新排好" : watch.status)
                        }
                    }
                } else {
                    Button("开启掉签提醒") {
                        Task {
                            await watch.enable()
                            announce(watch.status.isEmpty ? "已开启掉签提醒" : watch.status)
                        }
                    }
                }

                if !watch.status.isEmpty {
                    Text(watch.status)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Text("到期后 App 会打不开，系统闹钟也跟着失效。用 SideStore 刷新一下就能续 7 天；想彻底不用管，就买 99 美元/年的开发者账号，有效期直接变 365 天。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Text("读不到 embedded.mobileprovision —— 说明这次不是用常规侧载器装的，算不出剩余天数。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var remainingText: String {
        guard let hours = SigningInfo.hoursRemaining() else { return "未知" }
        if hours <= 0 { return "已过期" }
        if hours < 48 { return String(format: "%.0f 小时", hours) }
        return "\(Int(hours / 24)) 天"
    }

    private var remainingColor: Color {
        guard let hours = SigningInfo.hoursRemaining() else { return Color.secondary }
        if hours <= 0 { return .red }
        if hours <= 48 { return .orange }
        return .green
    }

    private var authText: String {
        switch service.auth {
        case .granted: return "已授权"
        case .denied: return "已拒绝"
        case .unknown: return "未授权"
        }
    }
}
