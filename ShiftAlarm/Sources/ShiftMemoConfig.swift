import SwiftUI
import Combine

/// 可选的「按班次固定出门备忘」（独立存 UserDefaults，不影响 Plan 解码）
/// 分天备忘复用 `DayMarks.note(iso)`，两者会在首页、闹钟页及列表自动合并显示。
@MainActor
final class ShiftMemoStore: ObservableObject {
    static let shared = ShiftMemoStore()
    private static let key = "shiftAlarm.shiftMemos"
    private static let maxLength = 40

    @Published private(set) var memos: [String: String] = [:]

    struct ResolvedMemo {
        let dayNote: String
        let shiftMemo: String

        var isEmpty: Bool { dayNote.isEmpty && shiftMemo.isEmpty }

        var combinedText: String {
            if !dayNote.isEmpty && !shiftMemo.isEmpty {
                return "\(dayNote) · \(shiftMemo)"
            }
            return dayNote.isEmpty ? shiftMemo : dayNote
        }
    }

    private init() {
        if let dict = UserDefaults.standard.dictionary(forKey: Self.key) as? [String: String] {
            memos = dict
        }
    }

    func rawMemo(for kind: ShiftKind) -> String {
        memos[kind.rawValue] ?? ""
    }

    func memo(for kind: ShiftKind) -> String {
        rawMemo(for: kind).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func setMemo(_ text: String, for kind: ShiftKind) {
        let singleLine = text
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
        let capped = String(singleLine.prefix(Self.maxLength))
        if capped.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            memos.removeValue(forKey: kind.rawValue)
        } else {
            memos[kind.rawValue] = capped
        }
        UserDefaults.standard.set(memos, forKey: Self.key)
    }

    func resolved(date: Date, kind: ShiftKind) -> ResolvedMemo {
        let iso = CalendarX.isoKey(date)
        return ResolvedMemo(
            dayNote: DayMarks.note(iso),
            shiftMemo: memo(for: kind)
        )
    }
}

// MARK: - 快捷编辑出门备忘弹窗（支持分天 + 按班次固定）

struct MemoEditTarget: Identifiable {
    let id = UUID()
    let date: Date
    let kind: ShiftKind
    let shiftName: String
}

struct MemoEditorSheet: View {
    let target: MemoEditTarget
    @Environment(\.dismiss) private var dismiss

    @State private var dayDraft: String
    @State private var shiftDraft: String
    @FocusState private var dayFieldFocused: Bool

    init(target: MemoEditTarget) {
        self.target = target
        let iso = CalendarX.isoKey(target.date)
        _dayDraft = State(initialValue: DayMarks.note(iso))
        _shiftDraft = State(initialValue: ShiftMemoStore.shared.rawMemo(for: target.kind))
    }

    private var dateLabel: String {
        "\(CalendarX.md(target.date)) \(CalendarX.week(target.date))"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("这一天出门要带或注意什么（如：带充电宝、交接）", text: $dayDraft)
                        .focused($dayFieldFocused)
                        .submitLabel(.done)
                    if !dayDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button("清空当天备忘", role: .destructive) {
                            dayDraft = ""
                        }
                    }
                } header: {
                    Text("\(dateLabel) · 只记这一天（推荐）")
                } footer: {
                    Text("只针对 \(CalendarX.md(target.date)) 这一天生效，并会同步到日历小圆点和单日详情备注。")
                }

                if !target.kind.isRest {
                    Section {
                        TextField("每次上\(target.shiftName)都带（如：工牌、外套）", text: $shiftDraft)
                            .submitLabel(.done)
                        if !shiftDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Button("清空班次固定备忘", role: .destructive) {
                                shiftDraft = ""
                            }
                        }
                    } header: {
                        Text("每次「\(target.shiftName)」固定备忘（选填）")
                    } footer: {
                        Text("写在这里后，今后每次轮到「\(target.shiftName)」都会自动提醒，与「班次时间」里同步。")
                    }
                }
            }
            .navigationTitle("出门备忘")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") {
                        DayMarks.setNote(dayDraft, iso: CalendarX.isoKey(target.date))
                        DayMarksStore.shared.touch()
                        if !target.kind.isRest {
                            ShiftMemoStore.shared.setMemo(shiftDraft, for: target.kind)
                        }
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    dayFieldFocused = true
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
