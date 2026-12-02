import Foundation
import Observation
import OSLog

/// A place's weather from Open-Meteo: now, the next hours and the next days. Temperatures in °C, wind in km/h.
public struct Forecast: Equatable, Sendable {
    public struct Hour: Equatable, Sendable {
        public var time: Date
        public var temperature: Double
        public var code: Int
        public var isDay: Bool
        public var precipitationChance: Int?
    }

    public struct Day: Equatable, Sendable {
        public var date: Date
        public var code: Int
        public var high: Double
        public var low: Double
        public var sunrise: Date?
        public var sunset: Date?
        public var uvIndex: Double?
        public var precipitationChance: Int?
    }

    public var temperature: Double
    public var feelsLike: Double
    public var code: Int
    public var isDay: Bool
    public var humidity: Int?
    public var windSpeed: Double?
    /// Starting with the hour under way.
    public var hours: [Hour]
    /// Starting today.
    public var days: [Day]
    /// The European air quality index, 0 (good) and up, or the US one where the Mac uses US units.
    public var airQuality: Int?
    public var timeZone: TimeZone
    public var fetchedAt: Date

    /// Reads Open-Meteo's forecast, asked for with Unix times.
    static func decode(_ data: Data, fetchedAt: Date = .now) throws -> Forecast {
        struct Response: Decodable {
            struct Current: Decodable {
                var temperature_2m: Double
                var apparent_temperature: Double
                var relative_humidity_2m: Int?
                var weather_code: Int
                var is_day: Int
                var wind_speed_10m: Double?
            }
            struct Hourly: Decodable {
                var time: [Double]
                var temperature_2m: [Double?]
                var weather_code: [Int?]
                var is_day: [Int?]
                var precipitation_probability: [Int?]?
            }
            struct Daily: Decodable {
                var time: [Double]
                var weather_code: [Int?]
                var temperature_2m_max: [Double?]
                var temperature_2m_min: [Double?]
                var sunrise: [Double?]?
                var sunset: [Double?]?
                var uv_index_max: [Double?]?
                var precipitation_probability_max: [Int?]?
            }
            var timezone: String?
            var utc_offset_seconds: Int?
            var current: Current
            var hourly: Hourly
            var daily: Daily
        }
        let response = try JSONDecoder().decode(Response.self, from: data)
        let hourly = response.hourly, daily = response.daily
        let hours = hourly.time.indices.compactMap { index -> Hour? in
            guard let temperature = hourly.temperature_2m[safe: index] ?? nil,
                  let code = hourly.weather_code[safe: index] ?? nil
            else { return nil }
            return Hour(time: Date(timeIntervalSince1970: hourly.time[index]), temperature: temperature, code: code,
                        isDay: (hourly.is_day[safe: index] ?? nil) != 0,
                        precipitationChance: hourly.precipitation_probability?[safe: index] ?? nil)
        }
        let days = daily.time.indices.compactMap { index -> Day? in
            guard let code = daily.weather_code[safe: index] ?? nil,
                  let high = daily.temperature_2m_max[safe: index] ?? nil,
                  let low = daily.temperature_2m_min[safe: index] ?? nil
            else { return nil }
            return Day(date: Date(timeIntervalSince1970: daily.time[index]), code: code, high: high, low: low,
                       sunrise: (daily.sunrise?[safe: index] ?? nil).map(Date.init(timeIntervalSince1970:)),
                       sunset: (daily.sunset?[safe: index] ?? nil).map(Date.init(timeIntervalSince1970:)),
                       uvIndex: daily.uv_index_max?[safe: index] ?? nil,
                       precipitationChance: daily.precipitation_probability_max?[safe: index] ?? nil)
        }
        let timeZone = response.timezone.flatMap(TimeZone.init(identifier:))
            ?? response.utc_offset_seconds.flatMap(TimeZone.init(secondsFromGMT:)) ?? .current
        return Forecast(temperature: response.current.temperature_2m, feelsLike: response.current.apparent_temperature,
                        code: response.current.weather_code, isDay: response.current.is_day != 0,
                        humidity: response.current.relative_humidity_2m, windSpeed: response.current.wind_speed_10m,
                        hours: hours, days: days, airQuality: nil, timeZone: timeZone, fetchedAt: fetchedAt)
    }

    /// The hours from the one under way at `date`.
    func hours(from date: Date) -> [Hour] {
        Array(hours.drop { $0.time.addingTimeInterval(3600) <= date })
    }
}

/// What the weather codes Open-Meteo uses (WMO 4677) look like and are called.
public enum WeatherCondition {
    public static func symbol(_ code: Int, isDay: Bool = true) -> String {
        switch code {
        case 0, 1: isDay ? "sun.max.fill" : "moon.stars.fill"
        case 2: isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: "cloud.fill"
        case 45, 48: "cloud.fog.fill"
        case 51, 53, 55: "cloud.drizzle.fill"
        case 56, 57, 66, 67: "cloud.sleet.fill"
        case 61, 63: "cloud.rain.fill"
        case 65, 82: "cloud.heavyrain.fill"
        case 71, 73, 75, 77, 85, 86: "cloud.snow.fill"
        case 80, 81: isDay ? "cloud.sun.rain.fill" : "cloud.moon.rain.fill"
        case 95, 96, 99: "cloud.bolt.rain.fill"
        default: "cloud.fill"
        }
    }

    public static func name(_ code: Int) -> String {
        switch code {
        case 0: "Clear"
        case 1: "Mostly Clear"
        case 2: "Partly Cloudy"
        case 3: "Cloudy"
        case 45, 48: "Fog"
        case 51, 53, 55: "Drizzle"
        case 56, 57: "Freezing Drizzle"
        case 61, 63: "Rain"
        case 65: "Heavy Rain"
        case 66, 67: "Freezing Rain"
        case 71, 73, 75: "Snow"
        case 77: "Snow Grains"
        case 80, 81: "Showers"
        case 82: "Heavy Showers"
        case 85, 86: "Snow Showers"
        case 95: "Thunderstorm"
        case 96, 99: "Thunderstorm, Hail"
        default: "Unknown"
        }
    }
}

/// Forecasts for the places widgets show, from Open-Meteo (free, no account). Each is fetched when a widget for
/// it appears, then every 30 minutes while one stays on screen; nothing is fetched otherwise.
///
/// A widget without a place uses the city of the Mac's time zone, found once by name.
@MainActor
@Observable
public final class WeatherState {
    /// By `GeoLocation.id`.
    public private(set) var forecasts: [String: Forecast] = [:]
    /// The city of the Mac's time zone, once found.
    public private(set) var timeZonePlace: GeoLocation?
    /// Places whose last fetch failed, so widgets can say so rather than wait.
    public private(set) var failed: Set<String> = []

    static let refreshInterval: TimeInterval = 30 * 60
    static let retryInterval: TimeInterval = 5 * 60

    @ObservationIgnored private let isLive: Bool
    @ObservationIgnored private var users: [String: (place: GeoLocation?, count: Int)] = [:]
    @ObservationIgnored private var lastAttempt: [String: Date] = [:]
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var resolvingTimeZone: Task<GeoLocation?, Never>?
    private let log = Logger(subsystem: "dev.patrikrepkovsky.sapphire", category: "Weather")

    public init() {
        isLive = true
    }

    /// Fixed forecasts that are never fetched, for tests.
    init(forecasts: [GeoLocation: Forecast], timeZonePlace: GeoLocation? = nil) {
        isLive = false
        self.forecasts = Dictionary(uniqueKeysWithValues: forecasts.map { ($0.key.id, $0.value) })
        self.timeZonePlace = timeZonePlace
    }

    /// The place a widget shows: its own, or the time zone's city.
    public func place(for chosen: GeoLocation?) -> GeoLocation? {
        chosen ?? timeZonePlace
    }

    public func forecast(for chosen: GeoLocation?) -> Forecast? {
        place(for: chosen).flatMap { forecasts[$0.id] }
    }

    public func hasFailed(for chosen: GeoLocation?) -> Bool {
        failed.contains(Self.key(chosen))
    }

    public func beginUse(_ chosen: GeoLocation?) {
        let key = Self.key(chosen)
        users[key] = (chosen, (users[key]?.count ?? 0) + 1)
        guard isLive else { return }
        if loop == nil {
            loop = Task { [weak self] in await self?.run() }
        } else {
            Task { [weak self] in await self?.refresh(key: key, place: chosen) }
        }
    }

    public func endUse(_ chosen: GeoLocation?) {
        let key = Self.key(chosen)
        guard let entry = users[key] else { return }
        users[key] = entry.count > 1 ? (entry.place, entry.count - 1) : nil
        if users.isEmpty {
            loop?.cancel()
            loop = nil
        }
    }

    /// Finds the time zone's city, for widgets that need a place before one is picked.
    @discardableResult
    public func resolveTimeZonePlace() async -> GeoLocation? {
        if let timeZonePlace { return timeZonePlace }
        guard isLive, let city = PlaceSearch.timeZoneCity() else { return nil }
        if resolvingTimeZone == nil {
            let identifier = TimeZone.current.identifier
            resolvingTimeZone = Task {
                let places = (try? await PlaceSearch.places(matching: city)) ?? []
                // A city of that name in the same time zone, if there is one.
                return places.first { $0.timeZone == identifier } ?? places.first
            }
        }
        let place = await resolvingTimeZone?.value
        resolvingTimeZone = nil
        if let place { timeZonePlace = place }
        return place
    }

    private static func key(_ chosen: GeoLocation?) -> String {
        chosen?.id ?? "timeZone"
    }

    private func run() async {
        while !Task.isCancelled, !users.isEmpty {
            for (key, entry) in users {
                await refresh(key: key, place: entry.place)
            }
            try? await Task.sleep(for: .seconds(Self.retryInterval), tolerance: .seconds(30))
        }
    }

    /// Fetches if the forecast is old, or missing and not just tried.
    private func refresh(key: String, place chosen: GeoLocation?) async {
        let now = Date.now
        if let fetchedAt = forecast(for: chosen)?.fetchedAt, now.timeIntervalSince(fetchedAt) < Self.refreshInterval { return }
        if let attempt = lastAttempt[key], now.timeIntervalSince(attempt) < Self.retryInterval { return }
        lastAttempt[key] = now
        let place: GeoLocation?
        if let chosen {
            place = chosen
        } else {
            place = await resolveTimeZonePlace()
        }
        guard let place else {
            failed.insert(key)
            return
        }
        do {
            var forecast = try await Self.fetch(place)
            forecast.airQuality = try? await Self.fetchAirQuality(place)
            forecasts[place.id] = forecast
            failed.remove(key)
        } catch {
            failed.insert(key)
            log.error("Couldn't fetch the weather: \(String(describing: error), privacy: .public)")
        }
    }

    private static var usesUSAirQuality: Bool {
        Locale.current.measurementSystem == .us
    }

    private static func fetch(_ place: GeoLocation) async throws -> Forecast {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(place.latitude)),
            URLQueryItem(name: "longitude", value: String(place.longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,is_day,wind_speed_10m"),
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code,is_day,precipitation_probability"),
            URLQueryItem(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,uv_index_max,precipitation_probability_max"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "timeformat", value: "unixtime"),
            URLQueryItem(name: "forecast_days", value: "7"),
            URLQueryItem(name: "forecast_hours", value: "25"),
        ]
        let (data, response) = try await URLSession.shared.data(from: components.url!)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try Forecast.decode(data)
    }

    private static func fetchAirQuality(_ place: GeoLocation) async throws -> Int? {
        struct Response: Decodable {
            struct Current: Decodable {
                var european_aqi: Int?
                var us_aqi: Int?
            }
            var current: Current
        }
        var components = URLComponents(string: "https://air-quality-api.open-meteo.com/v1/air-quality")!
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(place.latitude)),
            URLQueryItem(name: "longitude", value: String(place.longitude)),
            URLQueryItem(name: "current", value: "european_aqi,us_aqi"),
        ]
        let (data, _) = try await URLSession.shared.data(from: components.url!)
        let current = try JSONDecoder().decode(Response.self, from: data).current
        return usesUSAirQuality ? current.us_aqi : current.european_aqi
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
