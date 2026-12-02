import Foundation
import SwiftUI

/// Where widgets keep what isn't part of a layout, such as habit check-offs and imported photos.
enum SapphireFolders {
    static var support: URL {
        URL.applicationSupportDirectory.appending(path: "Sapphire")
    }
}

/// A calendar day as "2026-12-02", in the Mac's own time zone, for things kept per day.
enum DayKey {
    static func string(for date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let year = parts.year ?? 0, month = parts.month ?? 0, day = parts.day ?? 0
        return "\(year)-\(month < 10 ? "0" : "")\(month)-\(day < 10 ? "0" : "")\(day)"
    }
}

/// A place picked for the weather or the sun, by name. Personal: never written into exported setups.
public struct GeoLocation: Codable, Hashable, Sendable, Identifiable {
    public var name: String
    /// Such as "Bavaria, Germany", to tell places with the same name apart.
    public var region: String?
    public var latitude: Double
    public var longitude: Double
    public var timeZone: String?

    public init(name: String, region: String? = nil, latitude: Double, longitude: Double, timeZone: String? = nil) {
        self.name = name
        self.region = region
        self.latitude = latitude
        self.longitude = longitude
        self.timeZone = timeZone
    }

    public var id: String { "\(latitude),\(longitude)" }
}

/// Finds places by name with Open-Meteo's geocoding, which is free and needs no account.
public enum PlaceSearch {
    public static func places(matching query: String) async throws -> [GeoLocation] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return [] }
        var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        components.queryItems = [
            URLQueryItem(name: "name", value: trimmed),
            URLQueryItem(name: "count", value: "8"),
            URLQueryItem(name: "language", value: Locale.current.language.languageCode?.identifier ?? "en"),
            URLQueryItem(name: "format", value: "json"),
        ]
        let (data, _) = try await URLSession.shared.data(from: components.url!)
        return try decode(data)
    }

    static func decode(_ data: Data) throws -> [GeoLocation] {
        struct Response: Decodable {
            struct Result: Decodable {
                var name: String
                var latitude: Double
                var longitude: Double
                var country: String?
                var admin1: String?
                var timezone: String?
            }
            var results: [Result]?
        }
        return try JSONDecoder().decode(Response.self, from: data).results?.map { result in
            let region = [result.admin1, result.country].compactMap { $0 }.filter { $0 != result.name }.joined(separator: ", ")
            return GeoLocation(name: result.name, region: region.isEmpty ? nil : region, latitude: result.latitude,
                               longitude: result.longitude, timeZone: result.timezone)
        } ?? []
    }

    /// The city in the Mac's time zone, such as "Bratislava" for Europe/Bratislava, for widgets that need a place
    /// before one is picked.
    static func timeZoneCity(_ timeZone: TimeZone = .current) -> String? {
        let parts = timeZone.identifier.split(separator: "/")
        guard parts.count >= 2, let city = parts.last else { return nil }
        return city.replacingOccurrences(of: "_", with: " ")
    }
}

/// What a widget shows when it has nothing to show yet, such as before a place is picked.
struct WidgetPlaceholder: View {
    let symbol: String
    let text: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 26))
            Text(text)
                .font(.system(size: 13, weight: .medium))
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(.secondary)
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A capsule filled as far as `fraction` goes.
struct ProgressCapsule: View {
    let fraction: Double
    let color: Color
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.15))
                Capsule()
                    .fill(color)
                    .frame(width: max(height, proxy.size.width * min(1, max(0, fraction))))
            }
        }
        .frame(height: height)
    }
}

/// A ring filled clockwise from the top as far as `fraction` goes, with anything in the middle.
struct ProgressRing<Label: View>: View {
    let fraction: Double
    let color: Color
    var lineWidth: CGFloat = 8
    @ViewBuilder var label: Label

    var body: some View {
        ZStack {
            Circle().stroke(.primary.opacity(0.15), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(1, max(0, fraction)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            label
        }
        .padding(lineWidth / 2)
    }
}

/// Colours a user picks for a widget, such as a note or a countdown.
public enum WidgetColor: String, Codable, CaseIterable, Sendable {
    case yellow, orange, red, pink, purple, blue, teal, green, gray

    public var displayName: String { rawValue.capitalized }

    public var color: Color {
        switch self {
        case .yellow: .yellow
        case .orange: .orange
        case .red: .red
        case .pink: .pink
        case .purple: .purple
        case .blue: .blue
        case .teal: .teal
        case .green: .green
        case .gray: .gray
        }
    }

    /// A softer version, for paper.
    var paper: Color {
        switch self {
        case .yellow: Color(red: 1, green: 0.91, blue: 0.48)
        case .orange: Color(red: 1, green: 0.8, blue: 0.55)
        case .red: Color(red: 1, green: 0.7, blue: 0.68)
        case .pink: Color(red: 1, green: 0.76, blue: 0.86)
        case .purple: Color(red: 0.84, green: 0.78, blue: 1)
        case .blue: Color(red: 0.72, green: 0.86, blue: 1)
        case .teal: Color(red: 0.68, green: 0.93, blue: 0.9)
        case .green: Color(red: 0.76, green: 0.94, blue: 0.7)
        case .gray: Color(red: 0.9, green: 0.9, blue: 0.9)
        }
    }
}

extension KeyedDecodingContainer {
    /// For widget options: a missing or unreadable key takes its default, so options from another version load.
    func value<T: Decodable>(_ key: Key, default value: T) -> T {
        (try? decodeIfPresent(T.self, forKey: key)) ?? value
    }
}
