import Foundation
import SapphireCore
import SwiftUI

public enum TemperatureUnit: String, Codable, CaseIterable, Sendable {
    /// °F where the Mac uses US units, °C elsewhere.
    case automatic, celsius, fahrenheit

    var usesFahrenheit: Bool {
        switch self {
        case .automatic: Locale.current.measurementSystem == .us
        case .celsius: false
        case .fahrenheit: true
        }
    }
}

public struct WeatherWidget: SapphireWidget {
    public struct Options: Codable, Equatable, Sendable {
        /// `nil` uses the city of the Mac's time zone.
        public var location: GeoLocation?
        public var unit: TemperatureUnit

        public init(location: GeoLocation? = nil, unit: TemperatureUnit = .automatic) {
            self.location = location
            self.unit = unit
        }

        private enum CodingKeys: String, CodingKey { case location, unit }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            location = container.value(.location, default: nil)
            unit = container.value(.unit, default: .automatic)
        }
    }

    public static let kind = "weather"
    public static let displayName = "Weather"
    public static let symbol = "cloud.sun.fill"
    public static let color = Color.cyan
    public static let sizes: [WidgetSize] = [.medium, .small, .large]
    public static let defaultOptions = Options()
    public static let category = WidgetCategory.glance

    /// The place is the person's.
    public static func shared(_ options: Options) -> Options {
        var options = options
        options.location = nil
        return options
    }

    public static func onlineService(for options: Options) -> OnlineService? { .forecasts }

    enum Layout: String {
        case now, big, hourly, daily, forecast, details
    }

    public static func variants(for size: WidgetSize) -> [WidgetVariant] {
        switch size {
        case .small: [WidgetVariant("now", "Now"), WidgetVariant("big", "Big")]
        case .medium, .wide: [WidgetVariant("hourly", "Hourly"), WidgetVariant("daily", "Daily")]
        case .large: [WidgetVariant("forecast", "Forecast"), WidgetVariant("details", "Details")]
        }
    }

    public static func makeView(options: Options, context: WidgetContext) -> some View {
        WeatherView(options: options, context: context)
    }
}

struct WeatherView: View {
    @Environment(WeatherState.self) private var weather
    @Environment(\.isWidgetMonochrome) private var isMonochrome
    let options: WeatherWidget.Options
    let context: WidgetContext

    private typealias Layout = WeatherWidget.Layout

    var body: some View {
        Group {
            if let forecast = weather.forecast(for: options.location), let place = weather.place(for: options.location) {
                content(forecast, place: place)
            } else if weather.hasFailed(for: options.location) {
                WidgetPlaceholder(symbol: "wifi.exclamationmark", text: "The weather can't be loaded right now")
            } else {
                WidgetPlaceholder(symbol: "cloud.sun", text: "Loading the weather…")
            }
        }
        .onAppear { weather.beginUse(options.location) }
        .onDisappear { weather.endUse(options.location) }
        .onChange(of: options.location) { old, new in
            weather.endUse(old)
            weather.beginUse(new)
        }
    }

    @ViewBuilder
    private func content(_ forecast: Forecast, place: GeoLocation) -> some View {
        switch Layout(rawValue: context.variant) {
        case .big: big(forecast, place: place)
        case .daily: daily(forecast, place: place)
        case .hourly: hourly(forecast, place: place)
        case .forecast: large(forecast, place: place)
        case .details: details(forecast, place: place)
        default: context.size == .small ? AnyView(now(forecast, place: place)) : AnyView(hourly(forecast, place: place))
        }
    }

    // MARK: Layouts

    private func now(_ forecast: Forecast, place: GeoLocation) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            placeName(place, size: 14)
            Text(temperature(forecast.temperature))
                .widgetFont(size: 44, weight: .regular, design: .rounded)
            Spacer(minLength: 0)
            symbol(forecast.code, isDay: forecast.isDay, size: 20)
            Text(WeatherCondition.name(forecast.code))
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                .padding(.top, 4)
            highLow(forecast.days.first, size: 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(16)
    }

    private func big(_ forecast: Forecast, place: GeoLocation) -> some View {
        VStack(spacing: 2) {
            symbol(forecast.code, isDay: forecast.isDay, size: 50)
                .frame(height: 60)
            Text(temperature(forecast.temperature))
                .widgetFont(size: 40, weight: .semibold, design: .rounded)
            placeName(place, size: 12)
                .foregroundStyle(.secondary)
        }
        .padding(14)
    }

    /// Now on top, the next hours underneath.
    private func hourly(_ forecast: Forecast, place: GeoLocation) -> some View {
        VStack(spacing: 0) {
            header(forecast, place: place)
            Spacer(minLength: 6)
            hourRow(forecast, count: 6)
        }
        .padding(16)
    }

    /// Now on the left, the next days on the right.
    private func daily(_ forecast: Forecast, place: GeoLocation) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                placeName(place, size: 14)
                Text(temperature(forecast.temperature))
                    .widgetFont(size: 40, weight: .regular, design: .rounded)
                Spacer(minLength: 0)
                symbol(forecast.code, isDay: forecast.isDay, size: 18)
                Text(WeatherCondition.name(forecast.code))
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .padding(.top, 3)
            }
            .frame(width: 104, alignment: .leading)
            dayRows(forecast, count: 4, fontSize: 13)
        }
        .padding(16)
    }

    private func large(_ forecast: Forecast, place: GeoLocation) -> some View {
        VStack(spacing: 12) {
            header(forecast, place: place)
            hourRow(forecast, count: 6)
            Divider().opacity(0.5)
            dayRows(forecast, count: 5, fontSize: 14)
        }
        .padding(18)
    }

    private func details(_ forecast: Forecast, place: GeoLocation) -> some View {
        let today = forecast.days.first
        let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
        return VStack(spacing: 12) {
            header(forecast, place: place)
            LazyVGrid(columns: columns, spacing: 10) {
                tile("thermometer.medium", "Feels Like", temperature(forecast.feelsLike))
                tile("humidity.fill", "Humidity", forecast.humidity.map { "\($0)%" } ?? "–")
                tile("wind", "Wind", forecast.windSpeed.map(wind) ?? "–")
                tile("sun.max.fill", "UV Index", today?.uvIndex.map { "\(Int($0.rounded()))" } ?? "–")
                tile("aqi.medium", "Air Quality", forecast.airQuality.map(String.init) ?? "–")
                tile("umbrella.fill", "Rain", today?.precipitationChance.map { "\($0)%" } ?? "–")
            }
            HStack {
                if let sunrise = today?.sunrise {
                    Label(time(sunrise, in: forecast.timeZone), systemImage: "sunrise.fill")
                }
                Spacer()
                if let sunset = today?.sunset {
                    Label(time(sunset, in: forecast.timeZone), systemImage: "sunset.fill")
                }
            }
            .font(.system(size: 13, weight: .semibold))
            .symbolRenderingMode(isMonochrome ? .monochrome : .multicolor)
            Spacer(minLength: 0)
        }
        .padding(18)
    }

    // MARK: Pieces

    private func header(_ forecast: Forecast, place: GeoLocation) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 0) {
                placeName(place, size: 14)
                Text(temperature(forecast.temperature))
                    .widgetFont(size: 38, weight: .regular, design: .rounded)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                symbol(forecast.code, isDay: forecast.isDay, size: 20)
                Text(WeatherCondition.name(forecast.code))
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                highLow(forecast.days.first, size: 12)
            }
        }
    }

    private func hourRow(_ forecast: Forecast, count: Int) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(forecast.hours(from: .now).prefix(count).enumerated()), id: \.offset) { index, hour in
                VStack(spacing: 6) {
                    Text(index == 0 ? "Now" : time(hour.time, in: forecast.timeZone, hourOnly: true))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    symbol(hour.code, isDay: hour.isDay, size: 16)
                        .frame(height: 20)
                    Text(temperature(hour.temperature))
                        .font(.system(size: 13, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    /// Each day's low and high on a bar spanning the coldest and warmest of the days shown, as Apple's Weather does.
    private func dayRows(_ forecast: Forecast, count: Int, fontSize: CGFloat) -> some View {
        let days = Array(forecast.days.prefix(count))
        let coldest = days.map(\.low).min() ?? 0, warmest = days.map(\.high).max() ?? 1
        return VStack(spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                if index > 0 { Spacer(minLength: 2) }
                HStack(spacing: 8) {
                    Text(index == 0 ? "Today" : weekday(day.date, in: forecast.timeZone))
                        .font(.system(size: fontSize, weight: .semibold))
                        .frame(width: fontSize * 3.3, alignment: .leading)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    symbol(day.code, isDay: true, size: fontSize + 1)
                        .frame(width: fontSize * 1.8)
                    Text(temperature(day.low))
                        .foregroundStyle(.secondary)
                        .frame(width: fontSize * 2.4, alignment: .trailing)
                    TemperatureRange(low: day.low, high: day.high, coldest: coldest, warmest: warmest,
                                     isMonochrome: isMonochrome)
                    Text(temperature(day.high))
                        .frame(width: fontSize * 2.4, alignment: .trailing)
                }
                .font(.system(size: fontSize, weight: .semibold))
                .monospacedDigit()
            }
        }
    }

    private func tile(_ symbol: String, _ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(value)
                .widgetFont(size: 17, weight: .semibold, design: .rounded)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(9)
        .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func placeName(_ place: GeoLocation, size: CGFloat) -> some View {
        HStack(spacing: 3) {
            Text(place.name).lineLimit(1)
            if options.location == nil {
                Image(systemName: "location.fill").font(.system(size: size * 0.7))
            }
        }
        .font(.system(size: size, weight: .semibold))
    }

    private func highLow(_ day: Forecast.Day?, size: CGFloat) -> some View {
        Text(day.map { "H:\(temperature($0.high))  L:\(temperature($0.low))" } ?? " ")
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }

    private func symbol(_ code: Int, isDay: Bool, size: CGFloat) -> some View {
        Image(systemName: WeatherCondition.symbol(code, isDay: isDay))
            .symbolRenderingMode(isMonochrome ? .monochrome : .multicolor)
            .font(.system(size: size))
    }

    // MARK: Formatting

    private func temperature(_ celsius: Double) -> String {
        let value = options.unit.usesFahrenheit ? celsius * 9 / 5 + 32 : celsius
        return "\(Int(value.rounded()))°"
    }

    private func wind(_ kilometresPerHour: Double) -> String {
        options.unit.usesFahrenheit ? "\(Int((kilometresPerHour / 1.609).rounded())) mph" : "\(Int(kilometresPerHour.rounded())) km/h"
    }

    private func time(_ date: Date, in timeZone: TimeZone, hourOnly: Bool = false) -> String {
        var style = hourOnly ? Date.FormatStyle().hour() : Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = timeZone
        return date.formatted(style)
    }

    private func weekday(_ date: Date, in timeZone: TimeZone) -> String {
        var style = Date.FormatStyle().weekday(.abbreviated)
        style.timeZone = timeZone
        return date.formatted(style)
    }
}

/// A day's low to high, placed on a scale from the coldest to the warmest of the days around it.
private struct TemperatureRange: View {
    let low: Double
    let high: Double
    let coldest: Double
    let warmest: Double
    let isMonochrome: Bool

    var body: some View {
        GeometryReader { proxy in
            let span = max(1, warmest - coldest)
            let start = (low - coldest) / span, end = (high - coldest) / span
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.15))
                Capsule()
                    .fill(isMonochrome ? AnyShapeStyle(Color.primary)
                          : AnyShapeStyle(LinearGradient(colors: [.cyan, .green, .yellow, .orange], startPoint: .leading, endPoint: .trailing)))
                    .frame(width: max(5, proxy.size.width * (end - start)))
                    .offset(x: proxy.size.width * start)
            }
        }
        .frame(height: 5)
        .frame(minWidth: 30)
    }
}
