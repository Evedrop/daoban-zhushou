import Foundation

/// 离线中国法定节假日与农历工具（基于系统 Calendar(.chinese) + 公历规则）
enum ChinaHolidays {
    struct HolidayBadge {
        let label: String
        let isStatutory: Bool   // 法定节假日（三倍工资日）
        let isFestival: Bool    // 传统/法定节日（用于着色强调）
    }

    struct UpcomingHoliday: Identifiable {
        let id: String
        let name: String
        let date: Date
    }

    private static let chineseCal: Calendar = {
        var c = Calendar(identifier: .chinese)
        c.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        return c
    }()

    private static let solarCal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        return c
    }()

    /// 清明公历日期表（2025–2032，默认 4 月 5 日）
    private static let qingmingDay: [Int: Int] = [
        2025: 4, 2026: 5, 2027: 5, 2028: 4,
        2029: 4, 2030: 5, 2031: 5, 2032: 4
    ]

    private static let lunarMonths = [
        "", "正月", "二月", "三月", "四月", "五月", "六月",
        "七月", "八月", "九月", "十月", "冬月", "腊月"
    ]

    private static let lunarDays = [
        "", "初一", "初二", "初三", "初四", "初五", "初六", "初七", "初八", "初九", "初十",
        "十一", "十二", "十三", "十四", "十五", "十六", "十七", "十八", "十九", "二十",
        "廿一", "廿二", "廿三", "廿四", "廿五", "廿六", "廿七", "廿八", "廿九", "三十"
    ]

    private static func lunarComponents(for date: Date) -> (month: Int, day: Int, isLeap: Bool) {
        let comps = chineseCal.dateComponents([.month, .day], from: date)
        return (comps.month ?? 1, comps.day ?? 1, comps.isLeapMonth ?? false)
    }

    private static func isQingming(_ date: Date) -> Bool {
        let y = solarCal.component(.year, from: date)
        let m = solarCal.component(.month, from: date)
        let d = solarCal.component(.day, from: date)
        return m == 4 && d == (qingmingDay[y] ?? 5)
    }

    private static func isChuxi(_ date: Date) -> Bool {
        guard let tomorrow = solarCal.date(byAdding: .day, value: 1, to: date) else { return false }
        let l = lunarComponents(for: tomorrow)
        return !l.isLeap && l.month == 1 && l.day == 1
    }

    /// 是否为中国法定节假日（三倍薪日）
    static func isStatutory(_ date: Date) -> Bool {
        badge(for: date).isStatutory
    }

    /// 获取某天的节假日 / 农历角标
    static func badge(for date: Date) -> HolidayBadge {
        let m = solarCal.component(.month, from: date)
        let d = solarCal.component(.day, from: date)
        let l = lunarComponents(for: date)

        // 1. 法定节假日（2025+ 最新法定假日口径，13 天）
        if m == 1 && d == 1 {
            return HolidayBadge(label: "元旦", isStatutory: true, isFestival: true)
        }
        if isChuxi(date) {
            return HolidayBadge(label: "除夕", isStatutory: true, isFestival: true)
        }
        if !l.isLeap && l.month == 1 {
            if l.day == 1 { return HolidayBadge(label: "春节", isStatutory: true, isFestival: true) }
            if l.day == 2 { return HolidayBadge(label: "初二", isStatutory: true, isFestival: true) }
            if l.day == 3 { return HolidayBadge(label: "初三", isStatutory: true, isFestival: true) }
        }
        if isQingming(date) {
            return HolidayBadge(label: "清明", isStatutory: true, isFestival: true)
        }
        if m == 5 && (d == 1 || d == 2) {
            return HolidayBadge(label: d == 1 ? "劳动节" : "五一", isStatutory: true, isFestival: true)
        }
        if !l.isLeap && l.month == 5 && l.day == 5 {
            return HolidayBadge(label: "端午", isStatutory: true, isFestival: true)
        }
        if !l.isLeap && l.month == 8 && l.day == 15 {
            return HolidayBadge(label: "中秋", isStatutory: true, isFestival: true)
        }
        if m == 10 && (1...3).contains(d) {
            return HolidayBadge(label: d == 1 ? "国庆" : "10/\(d)", isStatutory: true, isFestival: true)
        }

        // 2. 常见传统节日
        if !l.isLeap {
            if l.month == 1 && l.day == 15 { return HolidayBadge(label: "元宵", isStatutory: false, isFestival: true) }
            if l.month == 7 && l.day == 7 { return HolidayBadge(label: "七夕", isStatutory: false, isFestival: true) }
            if l.month == 9 && l.day == 9 { return HolidayBadge(label: "重阳", isStatutory: false, isFestival: true) }
            if l.month == 12 && l.day == 8 { return HolidayBadge(label: "腊八", isStatutory: false, isFestival: true) }
            if l.month == 12 && l.day == 23 { return HolidayBadge(label: "小年", isStatutory: false, isFestival: true) }
        }

        // 3. 普通农历日期
        if l.day == 1 {
            let monthName = (1...12).contains(l.month) ? lunarMonths[l.month] : "\(l.month)月"
            return HolidayBadge(label: (l.isLeap ? "闰" : "") + monthName, isStatutory: false, isFestival: false)
        }
        let dayName = (1...30).contains(l.day) ? lunarDays[l.day] : "\(l.day)"
        return HolidayBadge(label: dayName, isStatutory: false, isFestival: false)
    }

    /// 接下来几个主要法定节假日（只取首日，方便一眼查「春节/国庆我上什么班」）
    static func upcomingMajorHolidays(from now: Date = Date(), limit: Int = 5) -> [UpcomingHoliday] {
        let start = CalendarX.startOfDay(now)
        var result: [UpcomingHoliday] = []

        for offset in 0..<370 {
            let day = CalendarX.addDays(start, offset)
            let m = solarCal.component(.month, from: day)
            let d = solarCal.component(.day, from: day)
            let l = lunarComponents(for: day)

            var name: String?
            if m == 1 && d == 1 { name = "元旦" }
            else if isChuxi(day) { name = "除夕" }
            else if !l.isLeap && l.month == 1 && l.day == 1 { name = "春节" }
            else if isQingming(day) { name = "清明" }
            else if m == 5 && d == 1 { name = "劳动节" }
            else if !l.isLeap && l.month == 5 && l.day == 5 { name = "端午" }
            else if !l.isLeap && l.month == 8 && l.day == 15 { name = "中秋" }
            else if m == 10 && d == 1 { name = "国庆节" }

            if let name {
                result.append(UpcomingHoliday(id: "\(CalendarX.isoKey(day))-\(name)", name: name, date: day))
                if result.count >= limit { break }
            }
        }
        return result
    }
}
