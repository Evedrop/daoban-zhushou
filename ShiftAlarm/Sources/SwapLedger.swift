import Foundation
import Combine

/// 欠班方向：明确记录到底是谁欠谁的班
enum SwapDirection: String, Codable, CaseIterable, Identifiable {
    case iOweThem    // 我欠对方（对方替我上班）
    case theyOweMe   // 对方欠我（我替对方上班）
    case mutual      // 互相对调（当场换班已两清）

    var id: String { rawValue }

    var title: String {
        switch self {
        case .iOweThem: return "我欠对方"
        case .theyOweMe: return "对方欠我"
        case .mutual: return "互相对调"
        }
    }

    var hint: String {
        switch self {
        case .iOweThem: return "对方替我上班，我以后要还"
        case .theyOweMe: return "我替对方上班，对方以后要还"
        case .mutual: return "当场互换，已两清"
        }
    }
}

/// 换班欠班记账条目（向后兼容旧版 partner / detail 字段）
struct SwapRecord: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var dateISO: String
    var personName: String
    var crewName: String
    var direction: SwapDirection
    var shiftName: String
    var note: String
    var settled: Bool
    var createdAt: Date

    private enum CodingKeys: String, CodingKey {
        case id, dateISO, personName, crewName, direction, shiftName, note, settled, createdAt
        case partner, detail // 旧版兼容
    }

    init(
        id: UUID = UUID(),
        dateISO: String,
        personName: String,
        crewName: String,
        direction: SwapDirection,
        shiftName: String,
        note: String,
        settled: Bool,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.dateISO = dateISO
        self.personName = personName
        self.crewName = crewName
        self.direction = direction
        self.shiftName = shiftName
        self.note = note
        self.settled = settled
        self.createdAt = createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        dateISO = try c.decodeIfPresent(String.self, forKey: .dateISO) ?? ""
        let legacyPartner = try c.decodeIfPresent(String.self, forKey: .partner) ?? ""
        let legacyDetail = try c.decodeIfPresent(String.self, forKey: .detail) ?? ""
        personName = try c.decodeIfPresent(String.self, forKey: .personName) ?? legacyPartner
        crewName = try c.decodeIfPresent(String.self, forKey: .crewName) ?? ""
        direction = try c.decodeIfPresent(SwapDirection.self, forKey: .direction) ?? .iOweThem
        shiftName = try c.decodeIfPresent(String.self, forKey: .shiftName) ?? ""
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? legacyDetail
        settled = try c.decodeIfPresent(Bool.self, forKey: .settled) ?? false
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(dateISO, forKey: .dateISO)
        try c.encode(personName, forKey: .personName)
        try c.encode(crewName, forKey: .crewName)
        try c.encode(direction, forKey: .direction)
        try c.encode(shiftName, forKey: .shiftName)
        try c.encode(note, forKey: .note)
        try c.encode(settled, forKey: .settled)
        try c.encode(createdAt, forKey: .createdAt)
    }

    var displayPerson: String {
        let p = personName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !p.isEmpty { return p }
        let cr = crewName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cr.isEmpty { return cr }
        return "同事"
    }

    var headline: String {
        switch direction {
        case .iOweThem: return "我欠 \(displayPerson)"
        case .theyOweMe: return "\(displayPerson) 欠我"
        case .mutual: return "与 \(displayPerson) 对调"
        }
    }
}

/// 换班欠班账本（独立存 UserDefaults，不影响 Plan 解码）
@MainActor
final class SwapLedger: ObservableObject {
    static let shared = SwapLedger()
    private static let key = "shiftAlarm.swapLedger"

    @Published private(set) var records: [SwapRecord] = []

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode([SwapRecord].self, from: data) {
            records = decoded
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(records) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }

    var iOweCount: Int {
        records.filter { !$0.settled && $0.direction == .iOweThem }.count
    }

    var owedToMeCount: Int {
        records.filter { !$0.settled && $0.direction == .theyOweMe }.count
    }

    func add(
        date: Date,
        personName: String,
        crewName: String,
        direction: SwapDirection,
        shiftName: String,
        note: String
    ) {
        let record = SwapRecord(
            dateISO: CalendarX.isoKey(date),
            personName: personName.trimmingCharacters(in: .whitespacesAndNewlines),
            crewName: crewName.trimmingCharacters(in: .whitespacesAndNewlines),
            direction: direction,
            shiftName: shiftName.trimmingCharacters(in: .whitespacesAndNewlines),
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            settled: direction == .mutual
        )
        records.insert(record, at: 0)
        save()
    }

    func toggleSettled(_ id: UUID) {
        guard let idx = records.firstIndex(where: { $0.id == id }) else { return }
        records[idx].settled.toggle()
        save()
    }

    func remove(_ id: UUID) {
        records.removeAll { $0.id == id }
        save()
    }
}
