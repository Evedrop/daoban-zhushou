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
                    HStack {
                        Text("系统里挂着")
                        Spacer()
                        Text("\(systemAlarmCount) 个闹钟")
                            .foregroundStyle(.secondary)
                    }
                    Button {
                        Task {
                            let result = await service.syncAndRecord(plan: store.plan)
                            store.plan.booked = result.booked
                            backupURL = PlanTransfer.writeTempFile(plan: store.plan)
                            WidgetBridge.update(plan: store.plan, weatherAdvance: WeatherService.shared.advanceMinutes)
                            systemAlarmCount = await service.systemAlarmCount()
                            let horizon = result.record.horizon.map { CalendarX.md($0) } ?? "—"
                            announce("已重新排闹钟：新增 \(result.added) 个，共 \(result.record.total) 个，排到 \(horizon)。")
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
                            apply(try PlanTransfer.planFromPasteboard(), source: "剪贴板")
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
                systemAlarmCount = await service.systemAlarmCount()
            }
            .onChange(of: store.plan.signature) { _, _ in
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
