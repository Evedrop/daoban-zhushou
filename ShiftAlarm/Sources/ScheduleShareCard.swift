import SwiftUI
import UIKit

/// 让 `.sheet(item:)` 直接持有渲染好的图片，避免 SwiftUI 首次点击抓到 nil
struct ShareImageItem: Identifiable {
    let id = UUID()
    let image: UIImage
}

/// 一键导出「本月班表精美长图」，方便发微信或保存相册。
/// 使用 eager VStack + HStack（不用 LazyVGrid），确保 ImageRenderer 完整渲染所有日期格。
struct SchedulePosterView: View {
    let month: Date
    let plan: Plan

    private var today: Date { CalendarX.startOfDay(Date()) }

    private var cells: [MonthCell] {
        let lead = CalendarX.weekdayIndex(month)
        let total = CalendarX.daysInMonth(month)
        let count = ((lead + total + 6) / 7) * 7
        return (0..<count).map { index in
            let date = CalendarX.addDays(month, index - lead)
            let inMonth = CalendarX.cal.isDate(date, equalTo: month, toGranularity: .month)
            return MonthCell(id: CalendarX.isoKey(date), date: date, inMonth: inMonth)
        }
    }

    private var weekRows: [[MonthCell]] {
        let all = cells
        return stride(from: 0, to: all.count, by: 7).map {
            Array(all[$0..<min($0 + 7, all.count)])
        }
    }

    private var counts: [ShiftKind: Int] {
        var result: [ShiftKind: Int] = [:]
        for cell in cells where cell.inMonth {
            result[plan.shift(on: cell.date), default: 0] += 1
        }
        return result
    }

    private var workDays: Int {
        counts.filter { !$0.key.isRest }.reduce(0) { $0 + $1.value }
    }

    private var workHours: Int {
        var minutes = 0
        for cell in cells where cell.inMonth {
            let iso = CalendarX.isoKey(cell.date)
            if DayMarks.isOff(iso) { continue }
            let def = plan.shiftDef(plan.shift(on: cell.date))
            if !def.isRest {
                minutes += def.hours * 60 + DayMarks.overtimeMinutes(iso)
            }
        }
        return Int((Double(minutes) / 60.0).rounded())
    }

    private var holidayWorkDays: Int {
        cells.filter { cell in
            guard cell.inMonth else { return false }
            let iso = CalendarX.isoKey(cell.date)
            return ChinaHolidays.isStatutory(cell.date)
                && !plan.shiftDef(plan.shift(on: cell.date)).isRest
                && !DayMarks.isOff(iso)
        }.count
    }

    var body: some View {
        let totalDays = max(1, cells.filter(\.inMonth).count)
        let activeKinds = plan.kindsInPattern.filter { (counts[$0] ?? 0) > 0 }
        let brand = Color(hex: "#FF7A00")
        let barTotalWidth: CGFloat = 322
        let barGap: CGFloat = 2.5
        let barUsable = max(0, barTotalWidth - barGap * CGFloat(max(0, activeKinds.count - 1)))

        VStack(alignment: .leading, spacing: 14) {
            // 顶部品牌与月份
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
                    Text(CalendarX.monthTitle(month))
                        .font(.system(size: 24, weight: .bold, design: .rounded))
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

            // 星期栏
            HStack(spacing: 0) {
                ForEach(Array(CalendarX.weekShort.enumerated()), id: \.offset) { idx, s in
                    Text(s)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(idx >= 5 ? brand.opacity(0.85) : Color.black.opacity(0.45))
                        .frame(maxWidth: .infinity)
                }
            }

            // 月历网格（eager 周行，保证 ImageRenderer 完整渲染）
            VStack(spacing: 6) {
                ForEach(0..<weekRows.count, id: \.self) { row in
                    HStack(spacing: 2) {
                        ForEach(weekRows[row]) { cell in
                            posterCell(cell, brand: brand)
                        }
                    }
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white))

            // 统计卡片（固定宽度比例条，不依赖 GeometryReader）
            VStack(spacing: 10) {
                HStack(spacing: barGap) {
                    ForEach(activeKinds) { kind in
                        let c = counts[kind] ?? 0
                        let def = plan.shiftDef(kind)
                        let w = max(6, barUsable * CGFloat(c) / CGFloat(totalDays))
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .fill(def.isRest ? Color.black.opacity(0.08) : Color(hex: def.colorHex))
                            .frame(width: w, height: 7)
                    }
                }
                .frame(width: barTotalWidth, alignment: .leading)

                HStack(spacing: 6) {
                    ForEach(plan.kindsInPattern) { kind in
                        let def = plan.shiftDef(kind)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(counts[kind] ?? 0)")
                                .font(.system(size: 17, weight: .bold, design: .rounded))
                                .foregroundStyle(def.isRest ? Color.black.opacity(0.45) : Color(hex: def.colorHex))
                            Text(def.name)
                                .font(.system(size: 10.5))
                                .foregroundStyle(Color.black.opacity(0.5))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                Divider()

                HStack {
                    Text("出勤 \(workDays) 天 · 休息 \(counts[.rest] ?? 0) 天"
                         + (holidayWorkDays > 0 ? " · 法定假日 \(holidayWorkDays) 天" : ""))
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.black.opacity(0.58))
                    Spacer()
                    Text("约 \(workHours) 小时")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color(hex: "#141722"))
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white))
        }
        .padding(20)
        .frame(width: 390)
        .background(Color(hex: "#F4F5F7"))
    }

    private func posterCell(_ cell: MonthCell, brand: Color) -> some View {
        let def = plan.shiftDef(plan.shift(on: cell.date))
        let isT = CalendarX.startOfDay(cell.date) == today
        let badge = ChinaHolidays.badge(for: cell.date)
        let iso = CalendarX.isoKey(cell.date)
        let off = DayMarks.isOff(iso)
        let c = Color(hex: def.colorHex)

        return VStack(spacing: 2) {
            Text("\(CalendarX.cal.component(.day, from: cell.date))")
                .font(.system(size: 14, weight: isT ? .bold : .medium, design: .rounded))
                .foregroundStyle(isT ? Color.white : Color(hex: "#141722"))
                .frame(width: 24, height: 24)
                .background {
                    if isT { Circle().fill(brand) }
                }
            Text(badge.label)
                .font(.system(size: 8.5, weight: badge.isFestival ? .semibold : .regular))
                .foregroundStyle(badge.isStatutory ? Color(hex: "#FF3B30") : (badge.isFestival ? brand : Color.black.opacity(0.4)))
                .lineLimit(1)
            Text(def.short)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(def.isRest ? Color.black.opacity(0.45) : (isT ? Color.white : c))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(def.isRest ? Color.black.opacity(0.055) : (isT ? c : c.opacity(0.15)))
                }
                .opacity(off ? 0.45 : 1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 3)
        .opacity(cell.inMonth ? 1 : 0.3)
    }
}

@MainActor
enum SchedulePosterRenderer {
    static func renderImage(month: Date, plan: Plan) -> UIImage? {
        let poster = SchedulePosterView(month: month, plan: plan)
            .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: poster)
        renderer.scale = 3.0
        renderer.isOpaque = true
        return renderer.uiImage
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
