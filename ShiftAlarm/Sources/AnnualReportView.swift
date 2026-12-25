import SwiftUI
import UIKit

// MARK: - 年度统计数据

struct AnnualStats {
    let year: Int
    let totalDays: Int
    let counts: [ShiftKind: Int]
    let workDays: Int
    let restDays: Int
    let workHours: Int
    let statutoryWorkDays: Int
    let leaveDays: Int
    let overtimeDays: Int
    let overtimeHours: Int
    let orderedKinds: [ShiftKind]

    static func compute(year: Int, plan: Plan) -> AnnualStats {
        let cal = CalendarX.cal
        let start = cal.date(from: DateComponents(year: year, month: 1, day: 1)) ?? CalendarX.startOfDay(Date())
        let totalDays = cal.range(of: .day, in: .year, for: start)?.count ?? 365

        var counts: [ShiftKind: Int] = [:]
        var workDays = 0
        var workMinutes = 0
        var statutoryWorkDays = 0
        var leaveDays = 0
        var overtimeDays = 0
        var overtimeMinutesTotal = 0

        for offset in 0..<totalDays {
            let date = CalendarX.addDays(start, offset)
            let iso = CalendarX.isoKey(date)
            let kind = plan.shift(on: date)
            let def = plan.shiftDef(kind)
            counts[kind, default: 0] += 1

            let off = DayMarks.isOff(iso)
            if off { leaveDays += 1 }
            let ot = DayMarks.overtimeMinutes(iso)
            if ot > 0 {
                overtimeDays += 1
                overtimeMinutesTotal += ot
            }

            if !def.isRest && !off {
                workDays += 1
                workMinutes += def.hours * 60 + ot
                if ChinaHolidays.isStatutory(date) {
                    statutoryWorkDays += 1
                }
            }
        }

        let restDays = max(0, totalDays - workDays)
        let workHours = Int((Double(workMinutes) / 60.0).rounded())
        let overtimeHours = Int((Double(overtimeMinutesTotal) / 60.0).rounded())

        var ordered: [ShiftKind] = []
        for k in plan.kindsInPattern where (counts[k] ?? 0) > 0 {
            ordered.append(k)
        }
        for k in ShiftKind.allCases where (counts[k] ?? 0) > 0 && !ordered.contains(k) {
            ordered.append(k)
        }

        return AnnualStats(
            year: year,
            totalDays: totalDays,
            counts: counts,
            workDays: workDays,
            restDays: restDays,
            workHours: workHours,
            statutoryWorkDays: statutoryWorkDays,
            leaveDays: leaveDays,
            overtimeDays: overtimeDays,
            overtimeHours: overtimeHours,
            orderedKinds: ordered
        )
    }
}

// MARK: - 年度排班盘点页

struct AnnualReportView: View {
    @EnvironmentObject private var store: PlanStore
    @ObservedObject private var marks = DayMarksStore.shared
    @State private var year = CalendarX.cal.component(.year, from: Date())
    @State private var shareItem: ShareImageItem?

    private let minYear = 2024
    private let maxYear = 2032

    private var plan: Plan { store.plan }
    private var stats: AnnualStats {
        _ = marks.version
        return AnnualStats.compute(year: year, plan: plan)
    }

    var body: some View {
        let s = stats
        ScrollView {
            VStack(spacing: 14) {
                yearSwitcher
                heroSummaryCard(s)
                breakdownCard(s)
                if s.leaveDays > 0 || s.overtimeDays > 0 {
                    marksSummaryCard(s)
                }
                Button {
                    Haptics.light()
                    if let img = AnnualPosterRenderer.renderImage(year: year, plan: plan, stats: s) {
                        shareItem = ShareImageItem(image: img)
                    }
                } label: {
                    Label("导出年度长图", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(PrimaryButtonStyle())
                .padding(.top, 4)

                Text("统计基于当前循环规律、手动改班与请假/加班记录，含 1 月 1 日至 12 月 31 日全年。")
                    .font(.app(12))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(Color.pageBackground)
        .navigationTitle("年度排班盘点")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $shareItem) { item in
            ShareSheet(items: [item.image])
        }
    }

    private var yearSwitcher: some View {
        HStack {
            Button {
                Haptics.selection()
                year = max(minYear, year - 1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.app(13, weight: .bold))
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Color.restGray))
            }
            .buttonStyle(.plain)
            .disabled(year <= minYear)
            .opacity(year <= minYear ? 0.4 : 1)

            Spacer()

            Text("\(String(year)) 年")
                .font(.app(19, weight: .bold, design: .rounded))
                .monospacedDigit()

            Spacer()

            Button {
                Haptics.selection()
                year = min(maxYear, year + 1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.app(13, weight: .bold))
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Color.restGray))
            }
            .buttonStyle(.plain)
            .disabled(year >= maxYear)
            .opacity(year >= maxYear ? 0.4 : 1)
        }
        .card(padding: 12)
    }

    private func heroSummaryCard(_ s: AnnualStats) -> some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(String(s.year)) 年度排班盘点")
                        .font(.app(13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                    Text(plan.patternName)
                        .font(.app(18, weight: .bold))
                        .foregroundStyle(.white)
                }
                Spacer()
                if plan.crews > 1 {
                    Text(plan.crewName(plan.myCrew))
                        .font(.app(12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.white.opacity(0.14)))
                }
            }

            HStack(spacing: 12) {
                heroMetric(value: "\(s.workDays)", unit: "天", label: "出勤天数", color: .white)
                heroMetric(value: "\(s.workHours)", unit: "h", label: "累计工时", color: Color(hex: "#FFB340"))
                heroMetric(value: "\(s.restDays)", unit: "天", label: "休息天数", color: .white.opacity(0.78))
            }

            if s.statutoryWorkDays > 0 {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.app(11.5, weight: .bold))
                    Text("法定节假日坚守 \(s.statutoryWorkDays) 天")
                        .font(.app(12.5, weight: .semibold))
                }
                .foregroundStyle(Color(hex: "#FF8A80"))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color(hex: "#FF3B30").opacity(0.22)))
            }
        }
        .padding(18)
        .background {
            ZStack {
                LinearGradient(colors: [Color(hex: "#141722"), Color(hex: "#0A0C12")],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                RadialGradient(colors: [Color.brand.opacity(0.42), .clear],
                               center: .topTrailing, startRadius: 8, endRadius: 240)
            }
        }
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(Color.white.opacity(0.10), lineWidth: 0.75)
        }
        .shadow(color: Color.black.opacity(0.18), radius: 14, x: 0, y: 8)
    }

    private func heroMetric(value: String, unit: String, label: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .lastTextBaseline, spacing: 2) {
                Text(value)
                    .font(.app(28, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(color)
                Text(unit)
                    .font(.app(12, weight: .semibold))
                    .foregroundStyle(color.opacity(0.75))
            }
            Text(label)
                .font(.app(11.5))
                .foregroundStyle(.white.opacity(0.62))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func breakdownCard(_ s: AnnualStats) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("各班次分布")
                    .font(.app(13, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("全年 \(s.totalDays) 天")
                    .font(.app(12))
                    .foregroundStyle(.secondary)
            }

            GeometryReader { geo in
                let gap: CGFloat = 2.5
                let usable = max(0, geo.size.width - gap * CGFloat(max(0, s.orderedKinds.count - 1)))
                HStack(spacing: gap) {
                    ForEach(s.orderedKinds) { kind in
                        let c = s.counts[kind] ?? 0
                        let def = plan.shiftDef(kind)
                        let w = max(6, usable * CGFloat(c) / CGFloat(max(1, s.totalDays)))
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(def.isRest ? Color.restGray : Color(hex: def.colorHex))
                            .frame(width: w, height: 8)
                    }
                }
            }
            .frame(height: 8)

            VStack(spacing: 10) {
                ForEach(s.orderedKinds) { kind in
                    let c = s.counts[kind] ?? 0
                    let def = plan.shiftDef(kind)
                    let pct = Int((Double(c) * 100.0 / Double(max(1, s.totalDays))).rounded())
                    HStack(spacing: 10) {
                        Circle()
                            .fill(def.isRest ? Color.secondary.opacity(0.45) : Color(hex: def.colorHex))
                            .frame(width: 8, height: 8)
                        Text(def.name)
                            .font(.app(14, weight: .semibold))
                        Spacer()
                        Text("\(c) 天")
                            .font(.app(14, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(def.isRest ? Color.secondary : Color(hex: def.colorHex))
                        Text("\(pct)%")
                            .font(.app(12, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 38, alignment: .trailing)
                    }
                }
            }
        }
        .card()
    }

    private func marksSummaryCard(_ s: AnnualStats) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("年度考勤标记")
                .font(.app(13, weight: .semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                if s.leaveDays > 0 {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(s.leaveDays) 天")
                            .font(.app(18, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Text("请假 / 调休")
                            .font(.app(12))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if s.overtimeDays > 0 {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(s.overtimeDays) 次 · +\(s.overtimeHours)h")
                            .font(.app(18, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Color.brand)
                        Text("加班记录")
                            .font(.app(12))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .card()
    }
}

// MARK: - 年度长图导出视图（eager VStack + HStack，保证 ImageRenderer 完整渲染）

struct AnnualPosterView: View {
    let year: Int
    let plan: Plan
    let stats: AnnualStats

    var body: some View {
        let brand = Color(hex: "#FF7A00")
        let barTotalWidth: CGFloat = 322
        let barGap: CGFloat = 2.5
        let barUsable = max(0, barTotalWidth - barGap * CGFloat(max(0, stats.orderedKinds.count - 1)))

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(brand)
                            .frame(width: 10, height: 10)
                        Text("倒班助手")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(brand)
                        if plan.crews > 1 {
                            Text(plan.crewName(plan.myCrew))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Color.black.opacity(0.6))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.black.opacity(0.06)))
                        }
                    }
                    Text("\(String(year)) 年度排班盘点")
                        .font(.system(size: 23, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(hex: "#141722"))
                }
                Spacer()
                Text(plan.patternName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color(hex: "#141722").opacity(0.72))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.black.opacity(0.06)))
            }

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    posterStat("\(stats.workDays) 天", "出勤天数", color: .white)
                    posterStat("\(stats.workHours) h", "累计工时", color: Color(hex: "#FFB340"))
                    posterStat("\(stats.restDays) 天", "休息天数", color: .white.opacity(0.8))
                }
                if stats.statutoryWorkDays > 0 {
                    Text("法定节假日坚守 \(stats.statutoryWorkDays) 天")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(hex: "#FF8A80"))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color(hex: "#FF3B30").opacity(0.24)))
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: "#141722"), Color(hex: "#0A0C12")],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
            )

            VStack(alignment: .leading, spacing: 10) {
                Text("全年 \(stats.totalDays) 天 · 班次构成")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.black.opacity(0.5))

                HStack(spacing: barGap) {
                    ForEach(stats.orderedKinds) { kind in
                        let c = stats.counts[kind] ?? 0
                        let def = plan.shiftDef(kind)
                        let w = max(6, barUsable * CGFloat(c) / CGFloat(max(1, stats.totalDays)))
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .fill(def.isRest ? Color.black.opacity(0.08) : Color(hex: def.colorHex))
                            .frame(width: w, height: 8)
                    }
                }
                .frame(width: barTotalWidth, alignment: .leading)

                VStack(spacing: 8) {
                    ForEach(stats.orderedKinds) { kind in
                        let c = stats.counts[kind] ?? 0
                        let def = plan.shiftDef(kind)
                        let pct = Int((Double(c) * 100.0 / Double(max(1, stats.totalDays))).rounded())
                        HStack(spacing: 8) {
                            Circle()
                                .fill(def.isRest ? Color.black.opacity(0.3) : Color(hex: def.colorHex))
                                .frame(width: 7, height: 7)
                            Text(def.name)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Color(hex: "#141722"))
                            Spacer()
                            Text("\(c) 天")
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .foregroundStyle(def.isRest ? Color.black.opacity(0.5) : Color(hex: def.colorHex))
                            Text("\(pct)%")
                                .font(.system(size: 11.5, design: .rounded))
                                .foregroundStyle(Color.black.opacity(0.45))
                                .frame(width: 34, alignment: .trailing)
                        }
                    }
                }

                if stats.leaveDays > 0 || stats.overtimeDays > 0 {
                    Divider()
                    Text((stats.leaveDays > 0 ? "请假/调休 \(stats.leaveDays) 天" : "")
                         + (stats.leaveDays > 0 && stats.overtimeDays > 0 ? " · " : "")
                         + (stats.overtimeDays > 0 ? "加班 \(stats.overtimeDays) 次（+\(stats.overtimeHours)h）" : ""))
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.black.opacity(0.58))
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white))
        }
        .padding(20)
        .frame(width: 390)
        .background(Color(hex: "#F4F5F7"))
    }

    private func posterStat(_ value: String, _ label: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundStyle(color)
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.62))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

@MainActor
enum AnnualPosterRenderer {
    static func renderImage(year: Int, plan: Plan, stats: AnnualStats) -> UIImage? {
        let poster = AnnualPosterView(year: year, plan: plan, stats: stats)
            .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: poster)
        renderer.scale = 3.0
        renderer.isOpaque = true
        return renderer.uiImage
    }
}
