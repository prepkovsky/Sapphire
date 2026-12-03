import Foundation
import SapphireCore
import SwiftUI

/// Sunrise, sunset and the moon's phase, worked out on the Mac. Good to a minute or two for the sun and a few
/// hours for the moon, plenty for a widget.
enum Astronomy {
    struct SunTimes: Equatable {
        /// `nil` during polar day or night.
        var sunrise: Date?
        var sunset: Date?
        var isPolarDay: Bool
    }

    private static let unixEpochJulian = 2440587.5
    private static let j2000 = 2451545.0

    /// The sunrise equation (as on Wikipedia, after NOAA), for the day `date` falls on in `timeZone`.
    static func sunTimes(on date: Date, latitude: Double, longitude: Double, timeZone: TimeZone = .current) -> SunTimes {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: date) ?? date
        let julian = noon.timeIntervalSince1970 / 86400 + unixEpochJulian
        let n = (julian - j2000 + 0.0008).rounded()
        let meanSolarTime = n - longitude / 360
        let anomaly = (357.5291 + 0.98560028 * meanSolarTime).truncatingRemainder(dividingBy: 360)
        let m = anomaly * .pi / 180
        let center = 1.9148 * sin(m) + 0.02 * sin(2 * m) + 0.0003 * sin(3 * m)
        let eclipticLongitude = (anomaly + center + 180 + 102.9372).truncatingRemainder(dividingBy: 360) * .pi / 180
        let transit = j2000 + meanSolarTime + 0.0053 * sin(m) - 0.0069 * sin(2 * eclipticLongitude)
        let declination = asin(sin(eclipticLongitude) * sin(23.4397 * .pi / 180))
        let phi = latitude * .pi / 180
        let cosHourAngle = (sin(-0.833 * .pi / 180) - sin(phi) * sin(declination)) / (cos(phi) * cos(declination))
        guard cosHourAngle >= -1 else { return SunTimes(sunrise: nil, sunset: nil, isPolarDay: true) }
        guard cosHourAngle <= 1 else { return SunTimes(sunrise: nil, sunset: nil, isPolarDay: false) }
        let hourAngle = acos(cosHourAngle) * 180 / .pi
        let toDate = { (julian: Double) in Date(timeIntervalSince1970: (julian - unixEpochJulian) * 86400) }
        return SunTimes(sunrise: toDate(transit - hourAngle / 360), sunset: toDate(transit + hourAngle / 360), isPolarDay: false)
    }

    /// The moon's age through its cycle, from 0 (new) through 0.5 (full) to 1, counted from the new moon of
    /// 6 January 2000.
    static func moonPhase(at date: Date) -> Double {
        let reference = Date(timeIntervalSince1970: 947_182_440)
        let days = date.timeIntervalSince(reference) / 86400
        let phase = (days / synodicMonth).truncatingRemainder(dividingBy: 1)
        return phase < 0 ? phase + 1 : phase
    }

    static let synodicMonth = 29.530588853

    /// How much of the moon is lit, from 0 to 1.
    static func illumination(phase: Double) -> Double {
        (1 - cos(2 * .pi * phase)) / 2
    }

    /// When the moon next reaches `target` (0 new, 0.5 full).
    static func next(_ target: Double, after date: Date) -> Date {
        let phase = moonPhase(at: date)
        var wait = target - phase
        if wait <= 0.01 { wait += 1 }
        return date.addingTimeInterval(wait * synodicMonth * 86400)
    }

    static func phaseName(_ phase: Double) -> String {
        ["New Moon", "Waxing Crescent", "First Quarter", "Waxing Gibbous", "Full Moon", "Waning Gibbous", "Last Quarter",
         "Waning Crescent"][phaseIndex(phase)]
    }

    static func phaseSymbol(_ phase: Double) -> String {
        ["moonphase.new.moon", "moonphase.waxing.crescent", "moonphase.first.quarter", "moonphase.waxing.gibbous",
         "moonphase.full.moon", "moonphase.waning.gibbous", "moonphase.last.quarter", "moonphase.waning.crescent"][phaseIndex(phase)]
    }

    private static func phaseIndex(_ phase: Double) -> Int {
        Int((phase * 8).rounded()) % 8
    }
}

public struct SunMoonWidget: SapphireWidget {
    public struct Options: Codable, Equatable, Sendable {
        /// `nil` uses the city of the Mac's time zone.
        public var location: GeoLocation?

        public init(location: GeoLocation? = nil) {
            self.location = location
        }

        private enum CodingKeys: String, CodingKey { case location }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            location = container.value(.location, default: nil)
        }
    }

    public static let kind = "sunMoon"
    public static let displayName = "Sun & Moon"
    public static let symbol = "sun.horizon.fill"
    public static let color = Color.yellow
    public static let sizes: [WidgetSize] = [.small, .medium]
    public static let defaultOptions = Options()
    public static let category = WidgetCategory.glance

    /// The place is the person's.
    public static func shared(_ options: Options) -> Options {
        var options = options
        options.location = nil
        return options
    }

    public static func variants(for size: WidgetSize) -> [WidgetVariant] {
        size == .small
            ? [WidgetVariant("sun", "Sun"), WidgetVariant("moon", "Moon")]
            : [WidgetVariant("both", "Sun and Moon"), WidgetVariant("daylight", "Daylight")]
    }

    public static func makeView(options: Options, context: WidgetContext) -> some View {
        SunMoonView(options: options, context: context)
    }
}

struct SunMoonView: View {
    @Environment(WeatherState.self) private var weather
    @Environment(\.isWidgetMonochrome) private var isMonochrome
    let options: SunMoonWidget.Options
    let context: WidgetContext

    var body: some View {
        TimelineView(.periodic(from: .now, by: 300)) { timeline in
            content(at: timeline.date)
        }
        .task {
            if options.location == nil { await weather.resolveTimeZonePlace() }
        }
    }

    private var place: GeoLocation? { weather.place(for: options.location) }

    private var timeZone: TimeZone {
        place?.timeZone.flatMap(TimeZone.init(identifier:)) ?? .current
    }

    @ViewBuilder
    private func content(at date: Date) -> some View {
        switch context.variant {
        case "moon":
            moon(at: date, large: true).padding(16)
        case "both":
            HStack(spacing: 16) {
                sun(at: date)
                Divider().opacity(0.5)
                moon(at: date, large: false)
            }
            .padding(16)
        case "daylight":
            daylight(at: date).padding(18)
        default:
            sun(at: date).padding(16)
        }
    }

    @ViewBuilder
    private func sun(at date: Date) -> some View {
        if let place {
            let times = Astronomy.sunTimes(on: date, latitude: place.latitude, longitude: place.longitude, timeZone: timeZone)
            VStack(alignment: .leading, spacing: 6) {
                Text(place.name)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                SunArc(sunrise: times.sunrise, sunset: times.sunset, now: date, isMonochrome: isMonochrome)
                    .frame(maxHeight: .infinity)
                HStack {
                    timeLabel("sunrise.fill", times.sunrise)
                    Spacer(minLength: 4)
                    timeLabel("sunset.fill", times.sunset)
                }
                .font(.system(size: 12, weight: .semibold))
            }
        } else {
            WidgetPlaceholder(symbol: "location", text: "Pick a place in the editor")
        }
    }

    private func moon(at date: Date, large: Bool) -> some View {
        let phase = Astronomy.moonPhase(at: date)
        let full = Astronomy.next(0.5, after: date)
        return VStack(spacing: large ? 6 : 4) {
            Image(systemName: Astronomy.phaseSymbol(phase))
                .font(.system(size: large ? 56 : 44))
                .symbolRenderingMode(.hierarchical)
                .frame(height: large ? 66 : 52)
            Text(Astronomy.phaseName(phase))
                .font(.system(size: large ? 14 : 13, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text("\(StatFormat.percent(Astronomy.illumination(phase: phase))) lit")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            Text("Full moon \(full.formatted(.dateTime.day().month()))")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func daylight(at date: Date) -> some View {
        if let place {
            let times = Astronomy.sunTimes(on: date, latitude: place.latitude, longitude: place.longitude, timeZone: timeZone)
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(place.name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    Spacer()
                    Text(daylightSummary(times, now: date))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                SunArc(sunrise: times.sunrise, sunset: times.sunset, now: date, isMonochrome: isMonochrome)
                    .frame(maxHeight: .infinity)
                HStack {
                    timeLabel("sunrise.fill", times.sunrise)
                    Spacer()
                    if let rise = times.sunrise, let set = times.sunset {
                        Text("\(Self.duration(set.timeIntervalSince(rise))) of daylight")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    timeLabel("sunset.fill", times.sunset)
                }
                .font(.system(size: 13, weight: .semibold))
            }
        } else {
            WidgetPlaceholder(symbol: "location", text: "Pick a place in the editor")
        }
    }

    private func daylightSummary(_ times: Astronomy.SunTimes, now: Date) -> String {
        guard let rise = times.sunrise, let set = times.sunset else { return times.isPolarDay ? "Sun all day" : "No sun today" }
        if now < rise { return "Sunrise in \(Self.duration(rise.timeIntervalSince(now)))" }
        if now < set { return "\(Self.duration(set.timeIntervalSince(now))) of light left" }
        return "Sun has set"
    }

    private func timeLabel(_ symbol: String, _ date: Date?) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .symbolRenderingMode(isMonochrome ? .monochrome : .multicolor)
            Text(date.map(time) ?? "–")
        }
        .lineLimit(1)
    }

    private func time(_ date: Date) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = timeZone
        return date.formatted(style)
    }

    /// "9 h 12 min".
    nonisolated static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        return minutes >= 60 ? "\(minutes / 60) h \(minutes % 60) min" : "\(minutes) min"
    }
}

/// The sun's path across the sky from sunrise to sunset, with where it is now.
private struct SunArc: View {
    let sunrise: Date?
    let sunset: Date?
    let now: Date
    let isMonochrome: Bool

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let horizon = size.height * 0.82
            let progress: Double? = {
                guard let sunrise, let sunset, sunset > sunrise else { return nil }
                return (now.timeIntervalSince(sunrise) / sunset.timeIntervalSince(sunrise))
            }()
            let point = { (t: Double) in
                CGPoint(x: size.width * t, y: horizon - (horizon - 6) * sin(.pi * t))
            }
            ZStack {
                Path { path in
                    path.move(to: point(0))
                    for step in 1...40 { path.addLine(to: point(Double(step) / 40)) }
                }
                .stroke(.primary.opacity(0.3), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                Path { path in
                    path.move(to: CGPoint(x: 0, y: horizon))
                    path.addLine(to: CGPoint(x: size.width, y: horizon))
                }
                .stroke(.primary.opacity(0.4), lineWidth: 1)
                if let progress, progress >= 0, progress <= 1 {
                    Path { path in
                        path.move(to: point(0))
                        for step in 1...40 where Double(step) / 40 <= progress { path.addLine(to: point(Double(step) / 40)) }
                        path.addLine(to: point(progress))
                    }
                    .stroke(Color.accent(.orange, monochrome: isMonochrome), lineWidth: 2.5)
                    Circle()
                        .fill(Color.accent(.yellow, monochrome: isMonochrome))
                        .frame(width: 14, height: 14)
                        .shadow(color: .accent(.yellow, monochrome: isMonochrome).opacity(0.8), radius: 6)
                        .position(point(progress))
                }
            }
        }
    }
}
