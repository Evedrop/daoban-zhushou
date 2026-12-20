import Foundation
import Combine

/// 杭州未来 24 小时天气（Open-Meteo，免 key）。
/// 有雨雪 / 结冰 / 大风时，把「次日」的闹钟提前 10 分钟。
/// 接口失败一律当作「无预警」，绝不影响闹钟本身。
@MainActor
final class WeatherService: ObservableObject {
    static let shared = WeatherService()

    /// 次日闹钟提前多少分钟（0 或 10）
    @Published private(set) var advanceMinutes = 0
    /// 给界面显示的一句话：雨雪天，已提前 10 分钟，带伞防滑
    @Published private(set) var note: String?
    @Published private(set) var updatedAt: Date?

    private let latitude = 30.2741      // 杭州
    private let longitude = 120.1551
    private var task: Task<Void, Never>?

    private init() {}

    func refresh() {
        task?.cancel()
        task = Task { await fetch() }
    }

    private func fetch() async {
        var comps = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        comps?.queryItems = [
            URLQueryItem(name: "latitude", value: "\(latitude)"),
            URLQueryItem(name: "longitude", value: "\(longitude)"),
            URLQueryItem(name: "hourly", value: "weather_code,temperature_2m,precipitation_probability,wind_speed_10m"),
            URLQueryItem(name: "timezone", value: "Asia/Shanghai"),
            URLQueryItem(name: "forecast_days", value: "2")
        ]
        guard let url = comps?.url else { return }

        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 12
            let (data, _) = try await URLSession.shared.data(for: request)
            let decoded = try JSONDecoder().decode(Response.self, from: data)
            apply(decoded)
            updatedAt = Date()
        } catch {
            // 天气拿不到：保持上一次状态（首次就是无预警），闹钟按原时间排
        }
    }

    private func apply(_ response: Response) {
        let now = Date()
        let deadline = now.addingTimeInterval(24 * 3600)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"

        var rainPicked = false
        var snowPicked = false
        var windPicked = false
        var icePicked = false

        let hourly = response.hourly
        let count = min(hourly.time.count, hourly.weather_code.count)

        for index in 0..<count {
            guard let time = formatter.date(from: hourly.time[index]),
                  time > now, time <= deadline else { continue }

            let code = hourly.weather_code[index]
            let temp = index < hourly.temperature_2m.count ? hourly.temperature_2m[index] : 10
            let chance = index < hourly.precipitation_probability.count
                ? (hourly.precipitation_probability[index] ?? 0) : 0
            let wind = index < hourly.wind_speed_10m.count ? hourly.wind_speed_10m[index] : 0

            if (71...77).contains(code) || (85...86).contains(code) { snowPicked = true }
            if (51...67).contains(code) || (80...82).contains(code) || (95...99).contains(code) { rainPicked = true }
            if wind >= 39 { windPicked = true }                       // ≈ 6 级风
            if temp <= 0 && chance >= 40 { icePicked = true }
        }

        if snowPicked || rainPicked || icePicked {
            advanceMinutes = 10
            note = icePicked && !snowPicked && !rainPicked
                ? "低温结冰，已提前 10 分钟，注意防滑"
                : "雨雪天，已提前 10 分钟，带伞防滑"
        } else if windPicked {
            advanceMinutes = 10
            note = "大风天，已提前 10 分钟，注意保暖"
        } else {
            advanceMinutes = 0
            note = nil
        }
    }

    // MARK: Open-Meteo 响应

    private struct Response: Decodable {
        struct Hourly: Decodable {
            let time: [String]
            let weather_code: [Int]
            let temperature_2m: [Double]
            let precipitation_probability: [Int?]
            let wind_speed_10m: [Double]
        }
        let hourly: Hourly
    }
}
