import SwiftUI

/// 城市选择页：热门城市快捷列表 + 搜索（Open-Meteo 地理编码）
struct CityPickerView: View {
    @ObservedObject private var weather = WeatherService.shared
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var results: [WeatherService.SearchResult] = []
    @State private var state: SearchState = .idle
    @State private var searchTask: Task<Void, Never>?

    enum SearchState {
        case idle
        case searching
        case done
        case empty
        case failed
    }

    var body: some View {
        List {
            Section("当前城市") {
                HStack {
                    Text(weather.city.name)
                    Spacer()
                    if weather.autoLocate {
                        Text("自动定位已开启")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                Section("搜索结果") {
                    switch state {
                    case .idle, .searching:
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("搜索中…")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                        }
                    case .done:
                        ForEach(results) { result in
                            Button {
                                select(result)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(result.name)
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundStyle(.primary)
                                        if !result.region.isEmpty {
                                            Text(result.region)
                                                .font(.system(size: 13))
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer()
                                    if result.city == weather.city {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(Color.brand)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    case .empty:
                        Text("没找到，换个关键词试试")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    case .failed:
                        HStack {
                            Text("网络出错，请重试")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("重试") {
                                runSearch(query.trimmingCharacters(in: .whitespaces))
                            }
                        }
                    }
                }
            } else {
                Section("热门城市") {
                    ForEach(WeatherService.cities) { city in
                        Button {
                            select(city)
                        } label: {
                            HStack {
                                Text(city.name)
                                    .font(.system(size: 15))
                                    .foregroundStyle(.primary)
                                Spacer()
                                if city == weather.city {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Color.brand)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索城市 / 区县（如 余杭）")
        .navigationTitle("选择城市")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: query) { _, newValue in
            debounce(newValue)
        }
        .onDisappear {
            searchTask?.cancel()
        }
    }

    // MARK: 搜索（300ms 防抖）

    private func debounce(_ text: String) {
        searchTask?.cancel()
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2 else {
            results = []
            state = .idle
            return
        }
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            await performSearch(q)
        }
    }

    @MainActor
    private func runSearch(_ q: String) {
        searchTask?.cancel()
        guard q.count >= 2 else {
            results = []
            state = .idle
            return
        }
        searchTask = Task { await performSearch(q) }
    }

    @MainActor
    private func performSearch(_ q: String) async {
        state = .searching
        do {
            let found = try await WeatherService.search(q)
            results = found
            state = found.isEmpty ? .empty : .done
        } catch {
            results = []
            state = .failed
        }
    }

    // MARK: 选中

    private func select(_ city: WeatherCity) {
        weather.city = city
        weather.autoLocate = false      // 手动选的优先；想用定位可在设置里再打开
        weather.refresh()
        dismiss()
    }

    private func select(_ result: WeatherService.SearchResult) {
        weather.city = result.city
        weather.autoLocate = false
        weather.refresh()
        dismiss()
    }
}
