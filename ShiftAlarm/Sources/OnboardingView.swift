import SwiftUI

/// 首次启动的三步引导：选模板 → 选班组 → 确认生成
struct OnboardingView: View {
    @EnvironmentObject private var store: PlanStore
    @Environment(\.dismiss) private var dismiss

    @State private var step = 0
    @State private var presetIndex = 0
    @State private var crews = 1
    @State private var myCrew = 0

    private var presets: [Preset] { Presets.all }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                header
                content
                Spacer(minLength: 0)
                footer
            }
            .padding(16)
            .background(Color.pageBackground)
            .navigationTitle("开始使用")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("跳过") { finish(save: false) }
                }
            }
        }
    }

    // MARK: 头部步骤

    private var header: some View {
        HStack(spacing: 8) {
            ForEach(0..<3, id: \.self) { index in
                HStack(spacing: 6) {
                    Circle()
                        .fill(index <= step ? Color.brand : Color.restGray)
                        .frame(width: 8, height: 8)
                    Text(["选模板", "选班组", "确认"][index])
                        .font(.app(13, weight: index == step ? .semibold : .regular))
                        .foregroundStyle(index == step ? Color.primary : Color.secondary)
                }
                if index < 2 { Spacer(minLength: 0) }
            }
        }
        .card(padding: 12)
    }

    // MARK: 内容

    @ViewBuilder
    private var content: some View {
        switch step {
        case 0:
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(Array(presets.enumerated()), id: \.element.id) { index, preset in
                        Button {
                            presetIndex = index
                            crews = max(1, preset.crews)
                            myCrew = 0
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(preset.name)
                                        .font(.app(15, weight: .semibold))
                                    Text("\(preset.pattern.count) 天循环 · 上 \(preset.workDays) 休 \(preset.pattern.count - preset.workDays)"
                                         + (preset.crews > 1 ? " · \(preset.crews) 个班组" : ""))
                                        .font(.app(13))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if presetIndex == index {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Color.brand)
                                }
                            }
                            .padding(14)
                            .background(Color.cardBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay {
                                if presetIndex == index {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(Color.brand, lineWidth: 1.5)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        case 1:
            VStack(spacing: 16) {
                card {
                    Stepper("班组数量：\(crews)", value: $crews, in: 1...8)
                }
                card {
                    Picker("我在哪个班组", selection: $myCrew) {
                        ForEach(0..<max(1, crews), id: \.self) { index in
                            Text(crewLabel(index)).tag(index)
                        }
                    }
                }
                Text("班组数量为 1 时表示只有你一个人，不需要轮班。")
                    .font(.app(13))
                    .foregroundStyle(.secondary)
            }
        default:
            VStack(spacing: 16) {
                let preset = presets[presetIndex]
                card {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(preset.name).font(.app(17, weight: .semibold))
                        Text("\(preset.pattern.count) 天循环 · 上 \(preset.workDays) 休 \(preset.pattern.count - preset.workDays)")
                            .font(.app(13))
                            .foregroundStyle(.secondary)
                        Text("班组：\(crews) 个 · 我在「\(crewLabel(myCrew))」")
                            .font(.app(13))
                            .foregroundStyle(.secondary)
                    }
                }
                Text("生成后可以在「规律」页随时改模板、改班次时间，在「班组」页看整月排班。")
                    .font(.app(13))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func crewLabel(_ index: Int) -> String {
        let names = ["甲班", "乙班", "丙班", "丁班", "戊班", "己班", "庚班", "辛班"]
        return index < names.count ? names[index] : "第\(index + 1)班"
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
    }

    // MARK: 底部按钮

    private var footer: some View {
        HStack(spacing: 12) {
            if step > 0 {
                Button("上一步") { step -= 1 }
                    .buttonStyle(.bordered)
                    .frame(height: 48)
            }
            Button(step < 2 ? "下一步" : "生成排班") {
                if step < 2 {
                    step += 1
                } else {
                    finish(save: true)
                }
            }
            .buttonStyle(PrimaryButtonStyle())
        }
    }

    private func finish(save: Bool) {
        if save {
            let preset = presets[presetIndex]
            store.apply(preset: preset)
            store.plan.myCrew = min(myCrew, max(0, crews - 1))
            store.plan.crews = crews
            store.plan.anchor = CalendarX.startOfDay(Date())
        }
        UserDefaults.standard.set(true, forKey: "shiftAlarm.didOnboard")
        dismiss()
    }
}
