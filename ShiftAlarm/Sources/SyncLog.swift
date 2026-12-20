import Foundation

/// 一次「补排」的结果记录 —— 用来在设置页留痕，也用来算 toast 里的「新增几个」。
struct SyncRecord: Codable {
    var date: Date
    var horizon: Date?
    var added: Int
    var total: Int
}

enum SyncLog {
    private static let key = "shiftAlarm.lastSync.v1"

    static func load() -> SyncRecord? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(SyncRecord.self, from: data)
    }

    static func save(_ record: SyncRecord) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(record) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    /// 「今天 23:12」/「昨天 09:03」/「11月28日 23:12」
    static func timeLabel(_ date: Date, now: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "HH:mm"
        let time = formatter.string(from: date)
        switch CalendarX.daysBetween(now, date) {
        case 0: return "今天 \(time)"
        case -1: return "昨天 \(time)"
        default:
            formatter.dateFormat = "M月d日 HH:mm"
            return formatter.string(from: date)
        }
    }

    /// 「排到 12月29日 · 共 27 个」
    static func summary(_ record: SyncRecord?) -> String {
        guard let record else { return "还没有补排记录" }
        let horizon = record.horizon.map { CalendarX.md($0) } ?? "—"
        return "排到 \(horizon) · 共 \(record.total) 个"
    }
}
