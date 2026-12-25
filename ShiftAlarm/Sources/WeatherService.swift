import Foundation
import Combine
import CoreLocation

/// 城市：用于天气查询
struct WeatherCity: Codable, Hashable, Identifiable {
    var name: String
    var latitude: Double
    var longitude: Double
    var id: String { name }
}

/// 未来 24 小时天气（Open-Meteo，免 key）。
/// 有雨雪 / 结冰 / 大风时，把「次日」的闹钟提前 10 分钟。
/// 接口失败一律当作「无预警」，绝不影响闹钟本身。
@MainActor
final class WeatherService: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = WeatherService()

    static let cities: [WeatherCity] = [
        WeatherCity(name: "杭州", latitude: 30.2741, longitude: 120.1551),
        WeatherCity(name: "北京", latitude: 39.9042, longitude: 116.4074),
        WeatherCity(name: "上海", latitude: 31.2304, longitude: 121.4737),
        WeatherCity(name: "广州", latitude: 23.1291, longitude: 113.2644),
        WeatherCity(name: "深圳", latitude: 22.5431, longitude: 114.0579),
        WeatherCity(name: "成都", latitude: 30.5728, longitude: 104.0668),
        WeatherCity(name: "重庆", latitude: 29.5630, longitude: 106.5516),
        WeatherCity(name: "武汉", latitude: 30.5928, longitude: 114.3055),
        WeatherCity(name: "西安", latitude: 34.3416, longitude: 108.9398),
        WeatherCity(name: "南京", latitude: 32.0603, longitude: 118.7969),
        WeatherCity(name: "苏州", latitude: 31.2989, longitude: 120.5853),
        WeatherCity(name: "天津", latitude: 39.0842, longitude: 117.2009),
        WeatherCity(name: "长沙", latitude: 28.2282, longitude: 112.9388),
        WeatherCity(name: "郑州", latitude: 34.7466, longitude: 113.6254),
        WeatherCity(name: "青岛", latitude: 36.0671, longitude: 120.3826),
        WeatherCity(name: "沈阳", latitude: 41.8057, longitude: 123.4315),
        WeatherCity(name: "哈尔滨", latitude: 45.8038, longitude: 126.5349),
        WeatherCity(name: "昆明", latitude: 25.0389, longitude: 102.7183),
        WeatherCity(name: "厦门", latitude: 24.4798, longitude: 118.0894),
        WeatherCity(name: "福州", latitude: 26.0745, longitude: 119.2965),
        WeatherCity(name: "合肥", latitude: 31.8206, longitude: 117.2272),
        WeatherCity(name: "济南", latitude: 36.6512, longitude: 117.1201),
        WeatherCity(name: "宁波", latitude: 29.8683, longitude: 121.5440),
        WeatherCity(name: "无锡", latitude: 31.4912, longitude: 120.3119),
        WeatherCity(name: "佛山", latitude: 23.0218, longitude: 113.1219),
        WeatherCity(name: "东莞", latitude: 23.0207, longitude: 113.7518),
        WeatherCity(name: "石家庄", latitude: 38.0428, longitude: 114.5149),
        WeatherCity(name: "太原", latitude: 37.8706, longitude: 112.5489),
        WeatherCity(name: "南昌", latitude: 28.6820, longitude: 115.8579),
        WeatherCity(name: "贵阳", latitude: 26.6470, longitude: 106.6302),
        WeatherCity(name: "兰州", latitude: 36.0611, longitude: 103.8343),
        WeatherCity(name: "乌鲁木齐", latitude: 43.8256, longitude: 87.6168),
        WeatherCity(name: "呼和浩特", latitude: 40.8424, longitude: 111.7500),
        WeatherCity(name: "海口", latitude: 20.0440, longitude: 110.1999),
        WeatherCity(name: "三亚", latitude: 18.2528, longitude: 109.5119),
        WeatherCity(name: "银川", latitude: 38.4872, longitude: 106.2309),
        WeatherCity(name: "西宁", latitude: 36.6171, longitude: 101.7782),
        WeatherCity(name: "拉萨", latitude: 29.6500, longitude: 91.1000),
        WeatherCity(name: "长春", latitude: 43.8171, longitude: 125.3235),
        WeatherCity(name: "大连", latitude: 38.9140, longitude: 121.6147)
    ]

    static let defaultCity = cities[0]

    // MARK: - 地理编码搜索（Open-Meteo，免 key）

    struct SearchResult: Identifiable, Hashable {
        var id: String { "\(name)|\(latitude)|\(longitude)" }
        let name: String
        let region: String          // "省 市"
        let latitude: Double
        let longitude: Double

        var displayName: String { region.isEmpty ? name : "\(name) · \(region)" }

        var city: WeatherCity {
            WeatherCity(name: name, latitude: latitude, longitude: longitude)
        }
    }

    private static var lastNominatimCall = Date.distantPast

    /// 搜索城市 / 区县。失败抛错，调用方显示「网络出错，请重试」
    /// Open-Meteo 的中文地名库不全（「余杭」「萧山」搜不到、中文「绍兴」只匹配到小村庄），
    /// 所以中文查询会再补一次 OSM Nominatim（免费、无需 key，限 1 次/秒）。
    static func search(_ query: String) async throws -> [SearchResult] {
        var merged: [SearchResult] = []
        var failure: Error?

        do {
            merged = try await searchOpenMeteo(query)
        } catch {
            failure = error
        }

        if query.range(of: "\\p{Han}", options: .regularExpression) != nil {
            if let extra = try? await searchNominatim(query) {
                for item in extra where !merged.contains(where: { same($0, item) }) {
                    merged.insert(item, at: 0)
                }
                failure = nil
            }
        }

        if merged.isEmpty, let failure { throw failure }
        return Array(merged.prefix(20))
    }

    private static func same(_ a: SearchResult, _ b: SearchResult) -> Bool {
        a.name == b.name && abs(a.latitude - b.latitude) < 0.02 && abs(a.longitude - b.longitude) < 0.02
    }

    private static func searchOpenMeteo(_ query: String) async throws -> [SearchResult] {
        var comps = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")
        comps?.queryItems = [
            URLQueryItem(name: "name", value: query),
            URLQueryItem(name: "count", value: "10"),
            URLQueryItem(name: "language", value: "zh"),
            URLQueryItem(name: "format", value: "json")
        ]
        guard let url = comps?.url else { return [] }
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
            throw URLError(.badServerResponse)
        }
        let decoded = try JSONDecoder().decode(GeocodingResponse.self, from: data)
        return (decoded.results ?? []).map { item in
            let parts = [item.admin1, item.admin2]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
            return SearchResult(name: item.name,
                                region: parts.joined(separator: " "),
                                latitude: item.latitude,
                                longitude: item.longitude)
        }
    }

    private static func searchNominatim(_ query: String) async throws -> [SearchResult] {
        // 遵守 Nominatim 使用政策：最多 1 次/秒
        let wait = Date().timeIntervalSince(lastNominatimCall)
        if wait < 1.0 {
            try? await Task.sleep(nanoseconds: UInt64((1.0 - wait) * 1_000_000_000))
        }
        lastNominatimCall = Date()

        var comps = URLComponents(string: "https://nominatim.openstreetmap.org/search")
        comps?.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "format", value: "jsonv2"),
            URLQueryItem(name: "accept-language", value: "zh"),
            URLQueryItem(name: "limit", value: "8"),
            URLQueryItem(name: "countrycodes", value: "cn")
        ]
        guard let url = comps?.url else { return [] }
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("ShiftAlarm/1.0 (personal iOS app)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
            throw URLError(.badServerResponse)
        }
        let items = try JSONDecoder().decode([NominatimItem].self, from: data)
        return items.compactMap { item in
            guard let lat = Double(item.lat), let lon = Double(item.lon) else { return nil }
            let parts = item.displayName
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
            guard let first = parts.first else { return nil }
            let region = parts.dropFirst().prefix(2).joined(separator: " ")
            return SearchResult(name: first, region: region, latitude: lat, longitude: lon)
        }
    }

    private struct NominatimItem: Decodable {
        let displayName: String
        let lat: String
        let lon: String
        enum CodingKeys: String, CodingKey {
            case displayName = "display_name"
            case lat
            case lon
        }
    }

    private struct GeocodingResponse: Decodable {
        let results: [Item]?
        struct Item: Decodable {
            let name: String
            let admin1: String?
            let admin2: String?
            let latitude: Double
            let longitude: Double
        }
    }

    enum Keys {
        static let city = "shiftAlarm.weatherCity"
        static let autoLocate = "shiftAlarm.weatherAutoLocate"
    }

    /// 次日闹钟提前多少分钟（0 或 10）
    @Published private(set) var advanceMinutes = 0
    /// 给界面显示的一句话：雨雪天，已提前 10 分钟，带伞防滑
    @Published private(set) var note: String?
    /// 简短天气摘要：晴 4°~12°
    @Published private(set) var summary: String?
    @Published private(set) var weatherSymbol: String = "cloud.sun.fill"
    @Published private(set) var lastError: String?
    @Published private(set) var isLoading = false
    @Published private(set) var updatedAt: Date?
    /// 实际用到的城市（自动定位时是定位结果，手动时是选的城市）
    @Published private(set) var resolvedCityName: String?

    var displayCityName: String {
        resolvedCityName ?? (autoLocate ? "定位中" : city.name)
    }

    /// 是否自动定位（定位失败自动回退到手动城市）
    @Published var autoLocate: Bool {
        didSet { UserDefaults.standard.set(autoLocate, forKey: Keys.autoLocate) }
    }

    /// 手动选择的城市（默认杭州）
    @Published var city: WeatherCity {
        didSet {
            if let data = try? JSONEncoder().encode(city) {
                UserDefaults.standard.set(data, forKey: Keys.city)
            }
        }
    }

    private let manager = CLLocationManager()
    private var task: Task<Void, Never>?
    private var locationTimeoutTask: Task<Void, Never>?

    private override init() {
        let auto = UserDefaults.standard.object(forKey: Keys.autoLocate) as? Bool ?? true
        let saved: WeatherCity? = {
            guard let data = UserDefaults.standard.data(forKey: Keys.city) else { return nil }
            return try? JSONDecoder().decode(WeatherCity.self, from: data)
        }()
        self.autoLocate = auto
        self.city = saved ?? Self.defaultCity
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func refresh() {
        task?.cancel()
        locationTimeoutTask?.cancel()
        guard autoLocate else {
            fetch(city: city, name: city.name)
            return
        }
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            isLoading = true
            manager.requestLocation()
            locationTimeoutTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self else { return }
                    self.fetch(city: self.city, name: self.city.name)
                }
            }
        case .notDetermined:
            isLoading = true
            manager.requestWhenInUseAuthorization()
            locationTimeoutTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self else { return }
                    self.fetch(city: self.city, name: self.city.name)
                }
            }
        default:
            // 被拒绝 / 受限：回退手动城市
            fetch(city: city, name: city.name)
        }
    }

    // MARK: 定位回调

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        Task { @MainActor [weak self] in
            self?.locationTimeoutTask?.cancel()
            self?.resolve(location)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.locationTimeoutTask?.cancel()
            self.fetch(city: self.city, name: self.city.name)   // 定位失败 → 回退手动城市
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            guard let self else { return }
            switch status {
            case .authorizedWhenInUse, .authorizedAlways:
                self.locationTimeoutTask?.cancel()
                self.isLoading = true
                manager.requestLocation()
                self.locationTimeoutTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 8_000_000_000)
                    guard !Task.isCancelled else { return }
                    await MainActor.run {
                        guard let self else { return }
                        self.fetch(city: self.city, name: self.city.name)
                    }
                }
            case .denied, .restricted:
                self.locationTimeoutTask?.cancel()
                self.fetch(city: self.city, name: self.city.name)
            default:
                break
            }
        }
    }

    private func resolve(_ location: CLLocation) {
        let located = WeatherCity(name: "当前位置",
                                  latitude: location.coordinate.latitude,
                                  longitude: location.coordinate.longitude)
        // 不等反地理编码回调，立刻拉取天气（避免 CLGeocoder 卡住导致天气不更新）
        fetch(city: located, name: resolvedCityName ?? "当前位置")

        let geocoder = CLGeocoder()
        geocoder.reverseGeocodeLocation(location) { [weak self] placemarks, _ in
            let name = placemarks?.first?.locality
                ?? placemarks?.first?.administrativeArea
            guard let name, !name.isEmpty else { return }
            Task { @MainActor [weak self] in
                self?.resolvedCityName = name
            }
        }
    }

    // MARK: 天气请求

    private func fetch(city: WeatherCity, name: String) {
        task?.cancel()
        task = Task { await request(city: city, name: name) }
    }

    private func request(city: WeatherCity, name: String) async {
        isLoading = true
        defer { isLoading = false }

        var comps = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        comps?.queryItems = [
            URLQueryItem(name: "latitude", value: "\(city.latitude)"),
            URLQueryItem(name: "longitude", value: "\(city.longitude)"),
            URLQueryItem(name: "hourly", value: "weather_code,temperature_2m,precipitation_probability,wind_speed_10m"),
            URLQueryItem(name: "timezone", value: "Asia/Shanghai"),
            URLQueryItem(name: "forecast_days", value: "2")
        ]
        guard let url = comps?.url else { return }

        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 12
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw URLError(.badServerResponse)
            }
            let decoded = try JSONDecoder().decode(Response.self, from: data)
            if name != "当前位置" || resolvedCityName == nil {
                resolvedCityName = name
            }
            lastError = nil
            apply(decoded)
            updatedAt = Date()
        } catch is CancellationError {
            // 被新请求取消，忽略
        } catch {
            lastError = "天气获取失败，点此重试"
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
        var fogPicked = false
        var overcastPicked = false
        var cloudyPicked = false
        var minTemp: Double?
        var maxTemp: Double?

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

            minTemp = min(minTemp ?? temp, temp)
            maxTemp = max(maxTemp ?? temp, temp)

            if (71...77).contains(code) || (85...86).contains(code) { snowPicked = true }
            if (51...67).contains(code) || (80...82).contains(code) || (95...99).contains(code) { rainPicked = true }
            if code == 45 || code == 48 { fogPicked = true }
            if code == 3 { overcastPicked = true }
            if code == 1 || code == 2 { cloudyPicked = true }
            if wind >= 39 { windPicked = true }                       // ≈ 6 级风
            if temp <= 0 && chance >= 40 { icePicked = true }
        }

        let cond: String
        if snowPicked {
            cond = "降雪"
            weatherSymbol = "cloud.snow.fill"
        } else if rainPicked {
            cond = "有雨"
            weatherSymbol = "cloud.rain.fill"
        } else if icePicked {
            cond = "低温结冰"
            weatherSymbol = "thermometer.snowflake"
        } else if windPicked {
            cond = "大风"
            weatherSymbol = "wind"
        } else if fogPicked {
            cond = "有雾"
            weatherSymbol = "cloud.fog.fill"
        } else if overcastPicked {
            cond = "阴"
            weatherSymbol = "cloud.fill"
        } else if cloudyPicked {
            cond = "多云"
            weatherSymbol = "cloud.sun.fill"
        } else {
            cond = "晴"
            weatherSymbol = "sun.max.fill"
        }

        if let lo = minTemp, let hi = maxTemp {
            summary = "\(cond) \(Int(lo.rounded()))°~\(Int(hi.rounded()))°"
        } else {
            summary = cond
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
