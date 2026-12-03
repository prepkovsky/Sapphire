import Foundation
import SapphireCore
import SwiftUI

// MARK: World Clocks

public struct WorldClocksWidget: SapphireWidget {
    public struct Options: Codable, Equatable, Sendable {
        /// Time zone identifiers, such as "Asia/Tokyo", in the order shown.
        public var zones: [String]

        public init(zones: [String] = ["America/New_York", "Europe/London", "Asia/Tokyo"]) {
            self.zones = zones
        }

        private enum CodingKeys: String, CodingKey { case zones }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            zones = container.value(.zones, default: Options().zones)
        }
    }

    public static let kind = "worldClocks"
    public static let displayName = "World Clocks"
    public static let symbol = "globe"
    public static let color = Color.teal
    public static let sizes: [WidgetSize] = [.medium, .small, .large]
    public static let defaultOptions = Options()
    public static let category = WidgetCategory.time

    public static func variants(for size: WidgetSize) -> [WidgetVariant] {
        size == .small
            ? [WidgetVariant("list", "List"), WidgetVariant("dials", "Dials")]
            : [WidgetVariant("dials", "Dials"), WidgetVariant("list", "List")]
    }

    /// "New York" for America/New_York.
    public static func cityName(_ identifier: String) -> String {
        (identifier.split(separator: "/").last.map(String.init) ?? identifier).replacingOccurrences(of: "_", with: " ")
    }

    /// How a zone's time differs from here: "Same time", "+6 h", "−5 h 30 min".
    static func offset(of zone: TimeZone, from local: TimeZone = .current, at date: Date) -> String {
        let seconds = zone.secondsFromGMT(for: date) - local.secondsFromGMT(for: date)
        guard seconds != 0 else { return "Same time" }
        let sign = seconds > 0 ? "+" : "−"
        let minutes = abs(seconds) / 60
        return minutes % 60 == 0 ? "\(sign)\(minutes / 60) h" : "\(sign)\(minutes / 60) h \(minutes % 60) min"
    }

    /// "Today", "Tomorrow" or "Yesterday", as the zone's date compares with the local one.
    static func day(in zone: TimeZone, local: TimeZone = .current, at date: Date) -> String {
        var there = Calendar(identifier: .gregorian), here = Calendar(identifier: .gregorian)
        there.timeZone = zone
        here.timeZone = local
        let a = there.dateComponents([.year, .month, .day], from: date), b = here.dateComponents([.year, .month, .day], from: date)
        guard let thereDay = Calendar(identifier: .gregorian).date(from: a), let hereDay = Calendar(identifier: .gregorian).date(from: b) else { return "Today" }
        let difference = Int((thereDay.timeIntervalSince(hereDay) / 86400).rounded())
        return difference > 0 ? "Tomorrow" : difference < 0 ? "Yesterday" : "Today"
    }

    public static func makeView(options: Options, context: WidgetContext) -> some View {
        WorldClocksView(options: options, context: context)
    }
}

struct WorldClocksView: View {
    let options: WorldClocksWidget.Options
    let context: WidgetContext

    private var zones: [TimeZone] {
        let limit = context.size == .large ? 6 : context.size == .medium ? 4 : (context.variant == "dials" ? 4 : 3)
        return Array(options.zones.compactMap(TimeZone.init(identifier:)).prefix(limit))
    }

    var body: some View {
        if zones.isEmpty {
            WidgetPlaceholder(symbol: "globe", text: "Add cities in the editor")
        } else {
            TimelineView(.everyMinute) { timeline in
                if context.variant == "dials" {
                    dials(at: timeline.date)
                } else {
                    list(at: timeline.date)
                }
            }
        }
    }

    private func dials(at date: Date) -> some View {
        let columns = context.size == .medium ? min(4, zones.count) : 2
        let rows = stride(from: 0, to: zones.count, by: columns).map { Array(zones[$0..<min($0 + columns, zones.count)]) }
        return VStack(spacing: context.size == .small ? 6 : 12) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 10) {
                    ForEach(row, id: \.identifier) { zone in
                        VStack(spacing: 4) {
                            AnalogDial(date: date, showsSeconds: false, timeZone: zone)
                                .environment(\.colorScheme, isNight(zone, at: date) ? .dark : .light)
                                .background(Circle().fill(isNight(zone, at: date) ? Color.black.opacity(0.55) : Color.white.opacity(0.9)))
                            Text(WorldClocksWidget.cityName(zone.identifier))
                                .font(.system(size: context.size == .small ? 10 : 12, weight: .semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                            if context.size != .small {
                                Text(WorldClocksWidget.offset(of: zone, at: date))
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .padding(context.size == .small ? 12 : 16)
    }

    private func list(at date: Date) -> some View {
        let fontSize: CGFloat = context.size == .small ? 13 : context.size == .large ? 17 : 15
        let spreads = context.size == .large
        return VStack(spacing: 0) {
            ForEach(Array(zones.enumerated()), id: \.offset) { index, zone in
                if index > 0 {
                    Divider().opacity(0.4).padding(.vertical, context.size == .small ? 4 : 6)
                }
                HStack(spacing: 8) {
                    Image(systemName: isNight(zone, at: date) ? "moon.fill" : "sun.max.fill")
                        .font(.system(size: fontSize - 3))
                        .foregroundStyle(.secondary)
                        .frame(width: fontSize)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(WorldClocksWidget.cityName(zone.identifier))
                            .font(.system(size: fontSize, weight: .semibold))
                            .lineLimit(1)
                        Text("\(WorldClocksWidget.day(in: zone, at: date)), \(WorldClocksWidget.offset(of: zone, at: date))")
                            .font(.system(size: fontSize - 4, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Text(time(date, in: zone))
                        .widgetFont(size: fontSize + (context.size == .small ? 3 : 9), weight: .medium, design: .rounded)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .frame(maxHeight: spreads ? .infinity : nil)
            }
        }
        .padding(16)
    }

    private func time(_ date: Date, in zone: TimeZone) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = zone
        return date.formatted(style)
    }

    /// Night from 7 pm to 7 am, near enough for a glance.
    private func isNight(_ zone: TimeZone, at date: Date) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let hour = calendar.component(.hour, from: date)
        return hour < 7 || hour >= 19
    }
}

// MARK: Countdown

public struct CountdownWidget: SapphireWidget {
    public struct Options: Codable, Equatable, Sendable {
        public var title: String
        public var date: Date
        public var symbol: String
        public var color: WidgetColor

        public init(title: String = "New Year", date: Date = CountdownWidget.nextNewYear(), symbol: String = "party.popper.fill",
                    color: WidgetColor = .orange) {
            self.title = title
            self.date = date
            self.symbol = symbol
            self.color = color
        }

        private enum CodingKeys: String, CodingKey { case title, date, symbol, color }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let defaults = Options()
            title = container.value(.title, default: defaults.title)
            date = container.value(.date, default: defaults.date)
            symbol = container.value(.symbol, default: defaults.symbol)
            color = container.value(.color, default: defaults.color)
        }
    }

    public static let kind = "countdown"
    public static let displayName = "Countdown"
    public static let symbol = "hourglass"
    public static let color = Color.yellow
    public static let sizes: [WidgetSize] = [.small, .medium]
    public static let defaultOptions = Options()
    public static let category = WidgetCategory.time

    /// What's counted down to can be personal, such as a birthday. Its colour stays.
    public static func shared(_ options: Options) -> Options {
        var options = options
        let fresh = Options()
        options.title = fresh.title
        options.date = fresh.date
        options.symbol = fresh.symbol
        return options
    }

    public static func variants(for size: WidgetSize) -> [WidgetVariant] {
        [WidgetVariant("days", "Days"), WidgetVariant("clock", "Clock")]
    }

    public static func nextNewYear(after date: Date = .now, calendar: Calendar = .current) -> Date {
        let year = calendar.component(.year, from: date)
        return calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1)) ?? date
    }

    /// Whole days, hours and minutes to go, or since, if it's passed.
    struct Remaining: Equatable {
        var days: Int
        var hours: Int
        var minutes: Int
        var isPast: Bool

        init(to target: Date, from now: Date) {
            let seconds = Int(target.timeIntervalSince(now).rounded(.up))
            isPast = seconds <= 0
            let total = abs(seconds) / 60
            days = total / 1440
            hours = total % 1440 / 60
            minutes = total % 60
        }

        /// "12 days", "5 h 12 min", "Today", "3 days ago".
        var summary: String {
            if isPast { return days == 0 ? "Today" : days == 1 ? "1 day ago" : "\(days) days ago" }
            if days > 0 { return days == 1 ? "1 day" : "\(days) days" }
            return hours > 0 ? "\(hours) h \(minutes) min" : "\(max(1, minutes)) min"
        }
    }

    public static func makeView(options: Options, context: WidgetContext) -> some View {
        CountdownView(options: options, context: context)
    }
}

struct CountdownView: View {
    @Environment(\.isWidgetMonochrome) private var isMonochrome
    let options: CountdownWidget.Options
    let context: WidgetContext

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            let remaining = CountdownWidget.Remaining(to: options.date, from: timeline.date)
            if context.variant == "clock" {
                clock(remaining)
            } else {
                days(remaining)
            }
        }
    }

    private var color: Color { .accent(options.color.color, monochrome: isMonochrome) }

    private func days(_ remaining: CountdownWidget.Remaining) -> some View {
        let big = remaining.isPast || remaining.days == 0 ? remaining.summary : "\(remaining.days)"
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Image(systemName: options.symbol)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(color)
                Spacer()
                if context.size != .small {
                    Text(options.date.formatted(date: .abbreviated, time: .omitted))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            Text(big)
                .widgetFont(size: big.count > 4 ? 30 : 56, weight: .bold, design: .rounded)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            if !remaining.isPast, remaining.days > 0 {
                Text(remaining.days == 1 ? "day until" : "days until")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            Text(options.title)
                .font(.system(size: 16, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(16)
    }

    /// Days, hours and minutes side by side, like a departure board.
    private func clock(_ remaining: CountdownWidget.Remaining) -> some View {
        VStack(spacing: context.size == .small ? 10 : 12) {
            HStack(spacing: 6) {
                Image(systemName: options.symbol).foregroundStyle(color)
                Text(options.title).lineLimit(1).minimumScaleFactor(0.7)
            }
            .font(.system(size: context.size == .small ? 14 : 16, weight: .semibold))
            if remaining.isPast {
                Text(remaining.summary)
                    .widgetFont(size: 34, weight: .bold, design: .rounded)
            } else {
                HStack(spacing: context.size == .small ? 4 : 8) {
                    unit(remaining.days, "days")
                    unit(remaining.hours, "hours")
                    unit(remaining.minutes, "min")
                }
            }
            if context.size != .small {
                Text(options.date.formatted(date: .complete, time: .omitted))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
    }

    private func unit(_ value: Int, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value < 10 ? "0\(value)" : "\(value)")
                .widgetFont(size: context.size == .small ? 22 : 32, weight: .bold, design: .rounded)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(.primary.opacity(0.1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: Year Progress

public struct YearProgressWidget: SapphireWidget {
    public struct Options: Codable, Equatable, Sendable {
        public init() {}
    }

    public static let kind = "yearProgress"
    public static let displayName = "Year Progress"
    public static let symbol = "chart.bar.fill"
    public static let color = Color.green
    public static let sizes: [WidgetSize] = [.small, .medium]
    public static let defaultOptions = Options()
    public static let category = WidgetCategory.time

    public static func variants(for size: WidgetSize) -> [WidgetVariant] {
        size == .small
            ? [WidgetVariant("ring", "Ring"), WidgetVariant("bars", "Bars")]
            : [WidgetVariant("bars", "Bars"), WidgetVariant("dots", "Dots")]
    }

    enum Period: CaseIterable {
        case day, week, month, year

        var component: Calendar.Component {
            switch self {
            case .day: .day
            case .week: .weekOfYear
            case .month: .month
            case .year: .year
            }
        }

        var name: String {
            switch self {
            case .day: "Day"
            case .week: "Week"
            case .month: "Month"
            case .year: "Year"
            }
        }
    }

    /// How far through the period `date` is, from 0 to 1.
    static func progress(of period: Period, at date: Date, calendar: Calendar = .current) -> Double {
        guard let interval = calendar.dateInterval(of: period.component, for: date), interval.duration > 0 else { return 0 }
        return date.timeIntervalSince(interval.start) / interval.duration
    }

    /// Whole days left in the year after today.
    static func daysLeft(at date: Date, calendar: Calendar = .current) -> Int {
        guard let year = calendar.dateInterval(of: .year, for: date) else { return 0 }
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: year.end).day.map { $0 - 1 } ?? 0
    }

    public static func makeView(options: Options, context: WidgetContext) -> some View {
        YearProgressView(context: context)
    }
}

struct YearProgressView: View {
    @Environment(\.isWidgetMonochrome) private var isMonochrome
    let context: WidgetContext

    private typealias Period = YearProgressWidget.Period

    var body: some View {
        // Each percent of a day is about a quarter of an hour, so every few minutes is plenty.
        TimelineView(.periodic(from: .now, by: 300)) { timeline in
            switch context.variant {
            case "ring": ring(timeline.date)
            case "dots": dots(timeline.date)
            default: bars(timeline.date)
            }
        }
    }

    private func color(_ period: Period) -> Color {
        let color: Color = switch period {
        case .day: .orange
        case .week: .pink
        case .month: .purple
        case .year: .blue
        }
        return .accent(color, monochrome: isMonochrome)
    }

    private func ring(_ date: Date) -> some View {
        let year = YearProgressWidget.progress(of: .year, at: date)
        return VStack(spacing: 8) {
            ProgressRing(fraction: year, color: color(.year), lineWidth: 10) {
                VStack(spacing: 0) {
                    Text(StatFormat.percent(year))
                        .widgetFont(size: 26, weight: .bold, design: .rounded)
                    Text(date.formatted(.dateTime.year()))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 104, height: 104)
            Text("\(YearProgressWidget.daysLeft(at: date)) days left")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        .padding(14)
    }

    private func bars(_ date: Date) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(Period.allCases.enumerated()), id: \.offset) { index, period in
                if index > 0 { Spacer(minLength: 4) }
                let progress = YearProgressWidget.progress(of: period, at: date)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(period.name)
                        Spacer()
                        Text(StatFormat.percent(progress)).foregroundStyle(.secondary).monospacedDigit()
                    }
                    .font(.system(size: context.size == .small ? 11 : 13, weight: .semibold))
                    ProgressCapsule(fraction: progress, color: color(period), height: context.size == .small ? 6 : 8)
                }
            }
        }
        .padding(context.size == .small ? 14 : 18)
    }

    /// A dot for every day of the year, filled up to today.
    private func dots(_ date: Date) -> some View {
        let calendar = Calendar.current
        let total = calendar.range(of: .day, in: .year, for: date)?.count ?? 365
        let today = (calendar.ordinality(of: .day, in: .year, for: date) ?? 1) - 1
        let columns = 31
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(date.formatted(.dateTime.year())).font(.system(size: 15, weight: .bold))
                Spacer()
                Text("\(StatFormat.percent(YearProgressWidget.progress(of: .year, at: date))) · \(YearProgressWidget.daysLeft(at: date)) days left")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            Canvas { context, size in
                let rows = (total + columns - 1) / columns
                let step = min(size.width / CGFloat(columns), size.height / CGFloat(rows))
                let dot = step * 0.62
                for day in 0..<total {
                    let x = CGFloat(day % columns) * step + (step - dot) / 2
                    let y = CGFloat(day / columns) * step + (step - dot) / 2
                    let shading: GraphicsContext.Shading = day < today ? .color(.primary.opacity(0.85))
                        : day == today ? .color(color(.year)) : .color(.primary.opacity(0.18))
                    context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: dot, height: dot)), with: shading)
                }
            }
        }
        .padding(16)
    }
}
