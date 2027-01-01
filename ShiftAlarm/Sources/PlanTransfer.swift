import Foundation
import SwiftUI
import UIKit

// ============================================================================
//  排班备份的导出 / 导入
//
//  为什么需要它：装在 LiveContainer 里跑的 App 有自己独立的容器，装在 SideStore
//  里的又是另一个容器，两者的 UserDefaults 互不相通。所以换安装方式（或换手机）
//  时必须能把手上的排班方案搬过去。
//
//  文件格式是一个带信封的 JSON：
//    {
//      "schema": "shiftalarm.plan",
//      "version": 1,
//      "exportedAt": "2026-11-29T14:20:00Z",
//      "appVersion": "0.5.0",
//      "plan": { ... }            ← Plan 本体
//    }
//  日期统一用 ISO8601，人能读、也能手改。导入时既认信封，也认裸 Plan（老备份）。
//
//  刻意不做的事：不导入 booked。那是「本机已排进系统的闹钟 id 映射」，换机器
//  之后这些 id 全都不存在，带过来只会让 App 以为已经排过、实际一个都不响。
//  importPlan() 里会强制清空，重新 sync 时由 AlarmService 排新的。
// ============================================================================

/// 备份文件信封
struct PlanBackup: Codable {
    var schema: String
    var version: Int
    var exportedAt: Date
    var appVersion: String
    var plan: Plan
    var secondAlarms: [String: Int]?
    var thirdAlarms: [String: Int]?

    init(plan: Plan,
         appVersion: String,
         secondAlarms: [String: Int] = SecondAlarmConfig.all,
         thirdAlarms: [String: Int] = ThirdAlarmConfig.all) {
        self.schema = "shiftalarm.plan"
        self.version = 1
        self.exportedAt = Date()
        self.appVersion = appVersion
        self.plan = plan
        self.secondAlarms = secondAlarms.isEmpty ? nil : secondAlarms
        self.thirdAlarms = thirdAlarms.isEmpty ? nil : thirdAlarms
    }
}

enum PlanTransferError: LocalizedError, Equatable {
    case empty
    case unreadable
    case emptyPattern

    var errorDescription: String? {
        switch self {
        case .empty:
            return "剪贴板 / 文件里是空的，没读到内容"
        case .unreadable:
            return "这不是班表闹钟的备份文件（JSON 解析失败）"
        case .emptyPattern:
            return "备份里的循环规律是空的，文件可能损坏了"
        }
    }
}

enum PlanTransfer {

    /// 备份文件名（导出到「文件」App 时看到的就是它）
    static let fileName = "班表闹钟备份.json"

    // MARK: 编解码

    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    static var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    }

    /// Plan -> 备份 JSON 数据
    static func data(plan: Plan) throws -> Data {
        try makeEncoder().encode(PlanBackup(plan: plan, appVersion: appVersion))
    }

    /// Plan -> 备份 JSON 文本（复制到剪贴板用）
    static func text(plan: Plan) throws -> String {
        String(decoding: try data(plan: plan), as: UTF8.self)
    }

    /// 写一份到临时目录，给 ShareLink 分享成 .json 文件
    static func writeTempFile(plan: Plan) -> URL? {
        guard let payload = try? data(plan: plan) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        do {
            try payload.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    // MARK: 解析

    struct ImportedPayload {
        let plan: Plan
        let secondAlarms: [String: Int]?
        let thirdAlarms: [String: Int]?
    }

    static func payload(from data: Data) throws -> ImportedPayload {
        guard !data.isEmpty else { throw PlanTransferError.empty }
        let decoder = makeDecoder()
        // 1) 优先按信封解析
        if let backup = try? decoder.decode(PlanBackup.self, from: data) {
            return ImportedPayload(
                plan: try validated(backup.plan),
                secondAlarms: backup.secondAlarms,
                thirdAlarms: backup.thirdAlarms
            )
        }
        // 2) 兼容只有 Plan 的裸 JSON
        if let plan = try? decoder.decode(Plan.self, from: data) {
            return ImportedPayload(plan: try validated(plan), secondAlarms: nil, thirdAlarms: nil)
        }
        throw PlanTransferError.unreadable
    }

    static func payload(from text: String) throws -> ImportedPayload {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw PlanTransferError.empty }
        guard let raw = trimmed.data(using: .utf8) else { throw PlanTransferError.unreadable }
        return try payload(from: raw)
    }

    static func plan(from data: Data) throws -> Plan {
        try payload(from: data).plan
    }

    static func plan(from text: String) throws -> Plan {
        try payload(from: text).plan
    }

    private static func validated(_ plan: Plan) throws -> Plan {
        guard !plan.pattern.isEmpty else { throw PlanTransferError.emptyPattern }
        return plan
    }

    // MARK: 剪贴板

    static func copyToPasteboard(plan: Plan) throws {
        let payload = try text(plan: plan)
        UIPasteboard.general.string = payload
    }

    static func planFromPasteboard() throws -> Plan {
        let raw = UIPasteboard.general.string ?? ""
        return try plan(from: raw)
    }

    static func payloadFromPasteboard() throws -> ImportedPayload {
        let raw = UIPasteboard.general.string ?? ""
        return try payload(from: raw)
    }
}
