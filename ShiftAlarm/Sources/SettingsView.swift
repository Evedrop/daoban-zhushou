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
    @State private var systemAlarmCount = 0
    @State private var orphanAlarmCount = 0

    // 备份 / 迁移
    @State private var backupURL: URL?
    @State private var showImporter = false
    @State private var importMessage = ""
    @State private var showImportAlert = false

    var body: some View {
        NavigationStack {
            Form {
                // 1. 排班
                Section("排班") {
                    NavigationLink("班次时间与提前量") {
                        ShiftSettingsView()
                            .environmentObject(store)
                    }
                    NavigationLink("年度排班盘点") {
                        AnnualReportView()
                            .environmentObject(store)
                    }
                }

                // 2. 闹钟
                Section("闹钟") {
                    HStack {
                        Text("权限")
                        Spacer()
                        Text(authText)
                            .foregroundStyle(.secondary)
                    }
                    NavigationLink {
                        SystemAlarmsDetailView()
                            .environmentObject(store)
                    } label: {
                        HStack {
                            Text("系统里挂着")
                            Spacer()
                            if orphanAlarmCount > 0 {
                                Text("\(systemAlarmCount) 个（含 \(orphanAlarmCount) 个残留）")
                                    .foregroundStyle(.orange)
                            } else {
                                Text("\(systemAlarmCount) 个闹钟")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    Button {
                        Task {
                            let outcome = await service.syncStore(store, record: true)
                            backupURL = PlanTransfer.writeTempFile(plan: store.plan)
                            WidgetBridge.update(plan: store.plan, weatherAdvance: WeatherService.shared.advanceMinutes)
                            await reloadAlarmStats()
                            let horizon = outcome.record.horizon.map { CalendarX.md($0) } ?? "—"
                            let extra = outcome.removedOrphans > 0 ? "，已清理 \(outcome.removedOrphans) 个残留闹钟" : ""
                            announce("已重新排闹钟：新增 \(outcome.added) 个，共 \(outcome.record.total) 个，排到 \(horizon)\(extra)。")
                        }
                    } label: {
                        Label("立即重新排闹钟", systemImage: "arrow.clockwise")
                    }
                    if service.auth != .granted {
                        Button("重新申请授权") {
                            Task { await service.requestAuth() }
                        }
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

                // 3. 偏好
                Section("偏好") {
                    Picker("字号", selection: $fontScaleRaw) {
                        ForEach(FontScaleChoice.allCases) { choice in
                            Text(choice.label).tag(choice.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)

                    Toggle("雨雪天提前 10 分钟（自动定位）", isOn: Binding(
                        get: { weather.autoLocate },
                        set: { newValue in
                            weather.autoLocate = newValue
                            weather.refresh()
                        }
                    ))

                    NavigationLink {
                        CityPickerView()
                    } label: {
                        HStack {
                            Text("城市")
                            Spacer()
                            Text(weather.resolvedCityName ?? weather.city.name)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Toggle("睡前 20 分钟提醒", isOn: Binding(
                        get: { SleepReminder.shared.enabled },
                        set: { value in
                            SleepReminder.shared.enabled = value
                            Task { await SleepReminder.shared.reschedule(plan: store.plan) }
                        }
                    ))
                }

                // 4. 日历
                Section("日历") {
                    if calendar.available.isEmpty {
                        Button("加载手机里的日历") {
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

                    if !calendar.status.isEmpty {
                        Text(calendar.status)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                // 5. 签名与续签
                signingSection

                // 6. 备份与重置
                Section {
                    if let url = backupURL {
                        ShareLink(item: url) {
                            Label("导出备份文件（.json）", systemImage: "square.and.arrow.up")
                        }
                    }
                    Button {
                        showImporter = true
                    } label: {
                        Label("从文件导入备份", systemImage: "square.and.arrow.down")
                    }
                    Button {
                        do {
                            try PlanTransfer.copyToPasteboard(plan: store.plan)
                            announce("已复制到剪贴板。")
                        } catch {
                            announce("复制失败：\(error.localizedDescription)")
                        }
                    } label: {
                        Label("复制备份到剪贴板", systemImage: "doc.on.doc")
                    }
                    Button {
                        do {
                            apply(try PlanTransfer.payloadFromPasteboard(), source: "剪贴板")
                        } catch {
                            announce("导入失败：\(error.localizedDescription)")
                        }
                    } label: {
                        Label("从剪贴板导入备份", systemImage: "doc.on.clipboard")
                    }
                    Button("恢复默认设置", role: .destructive) {
                        confirmReset = true
                    }
                } header: {
                    Text("备份与重置")
                } footer: {
                    Text(versionText)
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.large)
            .task {
                backupURL = PlanTransfer.writeTempFile(plan: store.plan)
                await calendar.prepare()
                await watch.reschedule()
                watch.reloadPendingDates()
                await reloadAlarmStats()
            }
            .onChange(of: store.plan.signature) { _, _ in
                backupURL = PlanTransfer.writeTempFile(plan: store.plan)
                Task { await reloadAlarmStats() }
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
                        let raw = try Data(contentsOf: url)
                        apply(try PlanTransfer.payload(from: raw), source: url.lastPathComponent)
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
                Button("恢复", role: .destructive) {
                    Task {
                        _ = await service.purgeAllSystemAlarms()
                        store.resetAll()
                        await service.syncStore(store, record: true)
                        await reloadAlarmStats()
                    }
                }
            } message: {
                Text("会清掉自定义规律、班组名称和手动改班，并撤销原有系统闹钟。")
            }
            .alert("清除所有系统闹钟？", isPresented: $confirmPurge) {
                Button("取消", role: .cancel) {}
                Button("全部清除", role: .destructive) {
                    Task {
                        let removed = await service.purgeAllSystemAlarms()
                        store.clearBooked()
                        await reloadAlarmStats()
                        announce("已清除 \(removed) 个系统闹钟。排班数据没动，下次重排或重开 App 会按排班重新排。")
                    }
                }
            } message: {
                Text("会撤销本 App 在系统里排的全部闹钟。")
            }
        }
        .alert("提示", isPresented: $showImportAlert) {
            Button("好", role: .cancel) {}
        } message: {
            Text(importMessage)
        }
    }

    // MARK: 备份

    private func reloadAlarmStats() async {
        let stats = await service.systemAlarmStats(plan: store.plan)
        systemAlarmCount = stats.total
        orphanAlarmCount = stats.orphans
    }

    private func apply(_ imported: PlanTransfer.ImportedPayload, source: String) {
        let name = imported.plan.patternName
        let crew = imported.plan.crewName(imported.plan.myCrew)
        if let second = imported.secondAlarms {
            SecondAlarmConfig.replaceAll(second)
        }
        if let third = imported.thirdAlarms {
            ThirdAlarmConfig.replaceAll(third)
        }
        if imported.secondAlarms != nil || imported.thirdAlarms != nil {
            ExtraAlarmStore.shared.touch()
        }
        store.importPlan(imported.plan)
        backupURL = PlanTransfer.writeTempFile(plan: store.plan)
        Task {
            await service.syncStore(store, record: true)
            await reloadAlarmStats()
        }
        announce("已从\(source)导入：\(name) · \(crew)。旧系统闹钟会自动撤销并按新排班重新排一遍。")
    }

    private func announce(_ message: String) {
        importMessage = message
        showImportAlert = true
    }

    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "倒班助手 v\(short) (\(build))"
    }

    // MARK: 签名

    @ViewBuilder
    private var signingSection: some View {
        Section {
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

                if watch.enabled {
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
            } else {
                Text("未读到签名有效期信息")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("签名与续签")
        } footer: {
            if let profile = SigningInfo.shared, profile.isFreeAccount {
                Text("免费签名 \(profile.durationDays) 天有效，到期前记得续签。")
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

// MARK: - 系统里当前挂着的闹钟明细（核对是否有孤儿/残留闹钟）

private struct SystemAlarmsDetailView: View {
    @EnvironmentObject private var store: PlanStore
    @ObservedObject private var service = AlarmService.shared

    @State private var items: [SystemAlarmSnapshot] = []
    @State private var isLoading = true
    @State private var statusMessage: String?

    private static let dateTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 E HH:mm"
        return f
    }()

    private var orphanCount: Int {
        items.filter { !$0.isTracked && !$0.isTest }.count
    }

    var body: some View {
        List {
            Section {
                HStack {
                    Text("系统闹钟总数")
                    Spacer()
                    Text("\(items.count) 个")
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Text("当前排班已登记")
                    Spacer()
                    Text("\(store.plan.booked.count) 个")
                        .foregroundStyle(.secondary)
                }
                if orphanCount > 0 {
                    HStack {
                        Text("未登记的残留闹钟")
                        Spacer()
                        Text("\(orphanCount) 个")
                            .fontWeight(.semibold)
                            .foregroundStyle(.orange)
                    }
                }
                Button {
                    Task {
                        let outcome = await service.syncStore(store, record: true)
                        await reload()
                        statusMessage = outcome.removedOrphans > 0
                            ? "已对齐并清理 \(outcome.removedOrphans) 个残留闹钟，现共 \(items.count) 个。"
                            : "已与当前排班对齐，现共 \(items.count) 个。"
                    }
                } label: {
                    Label("重新对齐并清理残留", systemImage: "arrow.triangle.2.circlepath")
                }
                if let statusMessage {
                    Text(statusMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } footer: {
                Text("这里直接从 iOS 系统读取本 App 名下真实挂着的闹钟。标记为「残留」的闹钟会在同步时自动撤销。")
            }

            Section("明细（按响铃时间排序）") {
                if isLoading {
                    ProgressView()
                } else if items.isEmpty {
                    Text("系统里当前没有挂着任何闹钟")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(items) { item in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.fireDate.map { Self.dateTimeFormatter.string(from: $0) } ?? "未指定时刻")
                                    .font(.app(14, weight: .semibold))
                                    .monospacedDigit()
                                Text(item.title)
                                    .font(.app(12.5))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if item.isTest {
                                badge("测试", color: .blue)
                            } else if !item.isTracked {
                                badge("残留", color: .orange)
                            } else {
                                Text(item.stateLabel)
                                    .font(.app(11.5))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
        .navigationTitle("系统闹钟明细")
        .navigationBarTitleDisplayMode(.inline)
        .task { await reload() }
        .refreshable { await reload() }
    }

    private func reload() async {
        isLoading = true
        items = await service.systemAlarms(plan: store.plan)
        isLoading = false
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.app(11, weight: .bold))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.15)))
    }
}
