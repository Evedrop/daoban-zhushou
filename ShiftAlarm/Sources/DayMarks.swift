import Foundation
import Combine

// 请假 / 加班 / 调休 / 单日备注 —— 按天标记，存在 UserDefaults（不塞进 Plan，旧数据解码不会失败）

enum DayMarkKind: String, Codable {
    case leave      // 请假：当天闹钟跳过
    case comp       // 调休：当天闹钟跳过
    case overtime   // 加班：延长下班时间
}

enum DayMarks {
    private static let key = "shiftAlarm.dayMarks"

    struct Marks: Codable, Equatable {
        var leave: Set<String> = []          // ISO 日期
        var comp: Set<String> = []           // ISO 日期
        var overtime: [String: Int] = [:]    // ISO 日期 -> 延长分钟
        var notes: [String: String] = [:]    // ISO 日期 -> 单日备注

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            leave = try c.decodeIfPresent(Set<String>.self, forKey: .leave) ?? []
            comp = try c.decodeIfPresent(Set<String>.self, forKey: .comp) ?? []
            overtime = try c.decodeIfPresent([String: Int].self, forKey: .overtime) ?? [:]
            notes = try c.decodeIfPresent([String: String].self, forKey: .notes) ?? [:]
        }
    }

    static var current: Marks {
        get {
            guard let data = UserDefaults.standard.data(forKey: key),
                  let marks = try? JSONDecoder().decode(Marks.self, from: data) else { return Marks() }
            return marks
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: key)
            }
        }
    }

    /// 当天是否按「不上班」处理（请假或调休）
    static func isOff(_ iso: String) -> Bool {
        let m = current
        return m.leave.contains(iso) || m.comp.contains(iso)
    }

    static func overtimeMinutes(_ iso: String) -> Int { current.overtime[iso] ?? 0 }

    static func isLeave(_ iso: String) -> Bool { current.leave.contains(iso) }
    static func isComp(_ iso: String) -> Bool { current.comp.contains(iso) }

    static func note(_ iso: String) -> String { current.notes[iso] ?? "" }

    static func setNote(_ text: String, iso: String) {
        var m = current
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            m.notes.removeValue(forKey: iso)
        } else {
            m.notes[iso] = trimmed
        }
        current = m
    }

    static func hasAnyMark(_ iso: String) -> Bool {
        let m = current
        return m.leave.contains(iso)
            || m.comp.contains(iso)
            || (m.overtime[iso] ?? 0) > 0
            || !(m.notes[iso] ?? "").isEmpty
    }

    static func toggle(_ kind: DayMarkKind, iso: String) {
        var m = current
        switch kind {
        case .leave:
            if m.leave.contains(iso) { m.leave.remove(iso) } else { m.leave.insert(iso) }
        case .comp:
            if m.comp.contains(iso) { m.comp.remove(iso) } else { m.comp.insert(iso) }
        case .overtime:
            let now = m.overtime[iso] ?? 0
            if now >= 240 { m.overtime.removeValue(forKey: iso) } else { m.overtime[iso] = now + 60 }
        }
        current = m
    }

    static func clear(_ iso: String) {
        var m = current
        m.leave.remove(iso)
        m.comp.remove(iso)
        m.overtime.removeValue(forKey: iso)
        m.notes.removeValue(forKey: iso)
        current = m
    }

    /// 影响闹钟的标记指纹（备注不纳入，避免打字时反复重排系统闹钟）
    static var signature: String {
        let m = current
        let l = m.leave.sorted().joined(separator: ",")
        let c = m.comp.sorted().joined(separator: ",")
        let o = m.overtime.keys.sorted().map { "\($0)=\(m.overtime[$0]!)" }.joined(separator: ",")
        return "L:\(l)|C:\(c)|O:\(o)"
    }
}

/// 让界面在标记变化时刷新
@MainActor
final class DayMarksStore: ObservableObject {
    static let shared = DayMarksStore()
    @Published private(set) var version = 0
    private init() {}

    func touch() { version += 1 }
}
