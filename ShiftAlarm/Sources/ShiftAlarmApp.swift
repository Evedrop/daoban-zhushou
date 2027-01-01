import SwiftUI
import UIKit

@main
struct ShiftAlarmApp: App {
    @StateObject private var store = PlanStore.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .tint(Color.brand)
        }
    }
}

/// 什么时候弹「已补排」的顶部提示
enum SyncAnnounce {
    case always        // 冷启动：总是给一条，让人心里有数
    case onlyChanges   // 回前台：只有真的排了新闹钟才提示
    case silent        // 改班/改设置触发的静默重排
}

struct RootView: View {
    @EnvironmentObject private var store: PlanStore
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var service = AlarmService.shared
    @ObservedObject private var weather = WeatherService.shared
    @ObservedObject private var marks = DayMarksStore.shared
    @ObservedObject private var extraAlarms = ExtraAlarmStore.shared
    @AppStorage(AppFont.storageKey) private var fontScaleRaw = FontScaleChoice.standard.rawValue
    @AppStorage("shiftAlarm.didOnboard") private var didOnboard = false
    @State private var showOnboarding = false

    /// 每次启动只提醒一次权限，避免每次切前台都弹
    @State private var warnedAboutAuth = false
    @State private var showAuthAlert = false

    /// 顶部一次性提示
    @State private var toastText: String?
    @State private var toastToken = 0

    @State private var tab = 0
    @Namespace private var tabNamespace

    /// 底部四个入口（顺序与 TabView 的 tag 对应）
    private struct TabDef { let title: String; let icon: String }
    private let tabs: [TabDef] = [
        TabDef(title: "排班", icon: "calendar"),
        TabDef(title: "班组", icon: "square.grid.2x2"),
        TabDef(title: "规律", icon: "arrow.triangle.2.circlepath"),
        TabDef(title: "闹钟", icon: "bell")
    ]

    var body: some View {
        // 自己画标签栏：不用系统 TabView（否则系统那条会留着，跟玻璃胶囊叠成两条）
        // 四页都保持挂载，只切换可见性，这样切页不丢滚动/月份状态
        ZStack {
            CalendarTab()
                .opacity(tab == 0 ? 1 : 0)
                .allowsHitTesting(tab == 0)
                .accessibilityHidden(tab != 0)
            CrewsTab()
                .opacity(tab == 1 ? 1 : 0)
                .allowsHitTesting(tab == 1)
                .accessibilityHidden(tab != 1)
            RulesTab()
                .opacity(tab == 2 ? 1 : 0)
                .allowsHitTesting(tab == 2)
                .accessibilityHidden(tab != 2)
            AlarmsTab()
                .opacity(tab == 3 ? 1 : 0)
                .allowsHitTesting(tab == 3)
                .accessibilityHidden(tab != 3)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            glassTabBar
        }
        .environment(\.appFontScale, FontScaleChoice(rawValue: fontScaleRaw)?.factor ?? 1.0)
        .fullScreenCover(isPresented: $showOnboarding, onDismiss: {
            Task { await ensureAlarmsReady(checkAuth: true, announce: .always) }
        }) {
            OnboardingView()
                .environmentObject(store)
        }
        .task {
            WeatherService.shared.refresh()
            if !didOnboard && UserDefaults.standard.data(forKey: "shiftAlarm.plan.v2") == nil {
                // 等引导页选完模板和班组再排闹钟，避免未选前就把默认排班写进系统
                showOnboarding = true
                return
            }
            await ensureAlarmsReady(checkAuth: true, announce: .always)
        }
        // 只监听影响排班的字段，避免「写回 booked」再次触发同步
        .onChange(of: store.plan.signature) { _, _ in
            guard !showOnboarding else { return }
            Task { await syncAlarms(announce: .silent) }
        }
        // 回到前台：顺手补排，只有真排了新闹钟才提示
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, !showOnboarding else { return }
            WeatherService.shared.refresh()
            LiveActivityManager.shared.sync(plan: store.plan)
            Task { await ensureAlarmsReady(checkAuth: true, announce: .onlyChanges) }
        }
        // 天气预警结果变了（0 ↔ 10 分钟）→ 重新排一次闹钟
        .onChange(of: weather.advanceMinutes) { _, _ in
            guard !showOnboarding else { return }
            Task { await syncAlarms(announce: .silent) }
        }
        .onChange(of: marks.version) { _, _ in
            guard !showOnboarding else { return }
            Task { await syncAlarms(announce: .silent) }
        }
        .onChange(of: extraAlarms.version) { _, _ in
            guard !showOnboarding else { return }
            Task { await syncAlarms(announce: .silent) }
        }
        .onAppear {
            LiveActivityManager.shared.sync(plan: store.plan)
            WidgetBridge.update(plan: store.plan, weatherAdvance: WeatherService.shared.advanceMinutes)
        }
        .overlay(alignment: .top) { toastView }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: toastText)
        .alert("系统闹钟权限没开", isPresented: $showAuthAlert) {
            Button("去设置") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("稍后再说", role: .cancel) {}
        } message: {
            Text("没有闹钟权限，班次到点不会响。去「设置 › 班表闹钟 › 闹钟」里打开即可，打开后回到 App 会自动补排。")
        }
    }

    // MARK: 浮动胶囊玻璃标签栏

    private var glassTabBar: some View {
        HStack(spacing: 4) {
            ForEach(Array(tabs.enumerated()), id: \.offset) { index, item in
                Button {
                    if tab != index {
                        Haptics.selection()
                        withAnimation(.snappy(duration: 0.24, extraBounce: 0.08)) { tab = index }
                    }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: item.icon)
                            .font(.app(19, weight: tab == index ? .bold : .semibold))
                        Text(item.title)
                            .font(.app(11, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .foregroundStyle(tab == index ? Color.brand : Color.secondary)
                    .background {
                        if tab == index {
                            Capsule()
                                .fill(Color.brand.opacity(0.16))
                                .matchedGeometryEffect(id: "activeTab", in: tabNamespace)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(tab == index ? [.isSelected] : [])
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .controlGlass(in: Capsule())
        .overlay {
            Capsule().strokeBorder(Color.cardBorder, lineWidth: 0.75)
        }
        .shadow(color: Color.black.opacity(0.10), radius: 14, x: 0, y: 6)
        .contentShape(Capsule())
        .onTapGesture { }
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
    }

    // MARK: 顶部提示

    @ViewBuilder
    private var toastView: some View {
        if let toastText {
            HStack(spacing: 8) {
                Image(systemName: "bell.badge.fill")
                    .foregroundStyle(Color.brand)
                Text(toastText)
            }
            .font(.app(13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Capsule().fill(Color.black.opacity(0.86)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
            .padding(.top, 10)
            .padding(.horizontal, 16)
            .transition(.move(edge: .top).combined(with: .opacity))
            .allowsHitTesting(false)
        }
    }

    private func showToast(_ text: String) {
        toastText = text
        toastToken += 1
        let token = toastToken
        Task {
            try? await Task.sleep(nanoseconds: 3_200_000_000)
            await MainActor.run {
                if token == toastToken { toastText = nil }
            }
        }
    }

    // MARK: 补排

    /// 打开 App / 回到前台时统一做三件事：确认授权 → 补排 → 必要时提示去设置
    private func ensureAlarmsReady(checkAuth: Bool, announce: SyncAnnounce) async {
        await service.refreshAuth()

        if checkAuth, service.auth == .unknown {
            // 首次使用会弹系统授权框；用户点允许后这里就是 .granted
            await service.requestAuth()
        }

        await syncAlarms(announce: announce)

        if service.auth != .granted, !warnedAboutAuth {
            warnedAboutAuth = true
            showAuthAlert = true
        }
    }

    private func syncAlarms(announce: SyncAnnounce) async {
        let outcome = await service.syncStore(store, record: true)

        await SleepReminder.shared.reschedule(plan: store.plan)
        WidgetBridge.update(plan: store.plan, weatherAdvance: WeatherService.shared.advanceMinutes)

        let horizon = outcome.record.horizon.map { CalendarX.md($0) } ?? "—"
        let orphanSuffix = outcome.removedOrphans > 0 ? "（已清理 \(outcome.removedOrphans) 个残留）" : ""
        switch announce {
        case .always:
            showToast(outcome.added > 0
                      ? "已自动补排 \(outcome.added) 个 · 排到 \(horizon)\(orphanSuffix)"
                      : "闹钟已是最新 · 排到 \(horizon)（共 \(outcome.record.total) 个）\(orphanSuffix)")
        case .onlyChanges:
            if outcome.added > 0 {
                showToast("已补齐 \(outcome.added) 个闹钟 · 排到 \(horizon)\(orphanSuffix)")
            } else if outcome.removedOrphans > 0 {
                showToast("已自动清理 \(outcome.removedOrphans) 个残留系统闹钟")
            }
        case .silent:
            break
        }
    }
}
