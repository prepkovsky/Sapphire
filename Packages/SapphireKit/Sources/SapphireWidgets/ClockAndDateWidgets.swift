import Foundation
import SapphireCore
import SwiftUI

public struct ClockWidget: SapphireWidget {
    public struct Options: Codable, Equatable, Sendable {
        public var showsSeconds: Bool

        public init(showsSeconds: Bool = false) {
            self.showsSeconds = showsSeconds
        }
    }

    public static let kind = "clock"
    public static let displayName = "Clock"
    public static let symbol = "clock"
    public static let color = Color.orange
    public static let sizes: [WidgetSize] = [.small, .medium]
    public static let defaultOptions = Options()
    public static let category = WidgetCategory.time

    public static func variants(for size: WidgetSize) -> [WidgetVariant] {
        [WidgetVariant("digital", "Digital"), WidgetVariant("analog", "Analog")]
    }

    public static func makeView(options: Options, context: WidgetContext) -> some View {
        ClockView(options: options, size: context.size, isAnalog: context.variant == "analog")
    }
}

struct ClockView: View {
    let options: ClockWidget.Options
    let size: WidgetSize
    let isAnalog: Bool

    var body: some View {
        // Redraws once a minute, on the minute, unless seconds are shown.
        if options.showsSeconds {
            TimelineView(.periodic(from: .now, by: 1)) { content(at: $0.date) }
        } else {
            TimelineView(.everyMinute) { content(at: $0.date) }
        }
    }

    @ViewBuilder
    private func content(at date: Date) -> some View {
        switch (isAnalog, size) {
        case (true, .small):
            AnalogDial(date: date, showsSeconds: options.showsSeconds)
                .padding(14)
        case (true, _):
            HStack(spacing: 20) {
                AnalogDial(date: date, showsSeconds: options.showsSeconds)
                VStack(alignment: .leading, spacing: 4) {
                    Text(date, format: timeFormat)
                        .widgetFont(size: 34, weight: .semibold, design: .rounded)
                        .monospacedDigit()
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                    Text(date, format: .dateTime.weekday(.wide).day().month(.wide))
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
        default:
            VStack(spacing: 2) {
                Text(date, format: timeFormat)
                    .widgetFont(size: size == .small ? 40 : 60, weight: .semibold, design: .rounded)
                    .monospacedDigit()
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                Text(date, format: size == .small ? .dateTime.weekday(.wide) : .dateTime.weekday(.wide).day().month(.wide))
                    .font(.system(size: size == .small ? 15 : 17, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(16)
        }
    }

    private var timeFormat: Date.FormatStyle {
        options.showsSeconds ? .dateTime.hour().minute().second() : .dateTime.hour().minute()
    }
}

/// A clock face with hour marks and hands, as large as fits.
struct AnalogDial: View {
    let date: Date
    let showsSeconds: Bool
    /// Where the time is told, for world clocks.
    var timeZone: TimeZone = .current
    @Environment(\.isWidgetMonochrome) private var isMonochrome

    private var calendar: Calendar {
        var calendar = Calendar.current
        calendar.timeZone = timeZone
        return calendar
    }

    var body: some View {
        let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
        let seconds = Double(parts.second ?? 0)
        let minutes = Double(parts.minute ?? 0) + (showsSeconds ? seconds / 60 : 0)
        let hours = Double((parts.hour ?? 0) % 12) + minutes / 60
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                Circle().fill(.primary.opacity(0.08))
                ForEach(0..<12, id: \.self) { mark in
                    let isQuarter = mark % 3 == 0
                    Capsule()
                        .fill(.primary.opacity(isQuarter ? 0.9 : 0.4))
                        .frame(width: isQuarter ? 3 : 2, height: side * (isQuarter ? 0.09 : 0.05))
                        .offset(y: -side * (isQuarter ? 0.4 : 0.42))
                        .rotationEffect(.degrees(Double(mark) * 30))
                }
                hand(width: 5, length: side * 0.25, degrees: hours * 30)
                hand(width: 3.5, length: side * 0.37, degrees: minutes * 6)
                if showsSeconds {
                    hand(width: 1.5, length: side * 0.4, degrees: seconds * 6, color: .accent(.orange, monochrome: isMonochrome))
                }
                Circle().fill(showsSeconds ? .accent(.orange, monochrome: isMonochrome) : Color.primary).frame(width: 8, height: 8)
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    /// A hand from the centre outwards, turned clockwise from twelve o'clock.
    private func hand(width: CGFloat, length: CGFloat, degrees: Double, color: Color = .primary) -> some View {
        Capsule()
            .fill(color)
            .frame(width: width, height: length)
            .offset(y: -length / 2)
            .rotationEffect(.degrees(degrees))
    }
}

public struct DateWidget: SapphireWidget {
    public struct Options: Codable, Equatable, Sendable {
        public init() {}
    }

    public static let kind = "date"
    public static let displayName = "Date"
    public static let symbol = "calendar"
    public static let color = Color.red
    public static let sizes: [WidgetSize] = [.small, .medium]
    public static let defaultOptions = Options()
    public static let category = WidgetCategory.time

    public static func variants(for size: WidgetSize) -> [WidgetVariant] {
        size == .small
            ? [WidgetVariant("day", "Day"), WidgetVariant("month", "Month")]
            : [WidgetVariant("day", "Day"), WidgetVariant("week", "Week")]
    }

    public static func makeView(options: Options, context: WidgetContext) -> some View {
        DateView(size: context.size, variant: context.variant)
    }
}

struct DateView: View {
    let size: WidgetSize
    let variant: String
    @Environment(\.isWidgetMonochrome) private var isMonochrome
    @Environment(\.colorScheme) private var colorScheme

    private var red: Color { .accent(.red, monochrome: isMonochrome) }

    var body: some View {
        // Nothing changes until midnight.
        TimelineView(MidnightSchedule()) { context in
            let date = context.date
            switch (variant, size) {
            case ("month", _): month(date)
            case ("week", _): week(date)
            case (_, .small): smallDay(date)
            default: mediumDay(date)
            }
        }
    }

    private func smallDay(_ date: Date) -> some View {
        VStack(spacing: 0) {
            Text(date, format: .dateTime.weekday(.wide))
                .textCase(.uppercase)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(red)
            Text(date, format: .dateTime.day())
                .widgetFont(size: 64, weight: .semibold, design: .rounded)
            Text(date, format: .dateTime.month(.wide))
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .padding(16)
    }

    private func mediumDay(_ date: Date) -> some View {
        HStack(spacing: 18) {
            Text(date, format: .dateTime.day())
                .widgetFont(size: 76, weight: .semibold, design: .rounded)
            VStack(alignment: .leading, spacing: 2) {
                Text(date, format: .dateTime.weekday(.wide))
                    .textCase(.uppercase)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(red)
                Text(date, format: .dateTime.month(.wide).year())
                    .font(.system(size: 20, weight: .semibold))
            }
        }
        .padding(16)
    }

    /// The whole month, with today marked.
    private func month(_ date: Date) -> some View {
        let calendar = Calendar.current
        let today = calendar.component(.day, from: date)
        return VStack(alignment: .leading, spacing: 5) {
            Text(date, format: .dateTime.month(.wide))
                .textCase(.uppercase)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(red)
            Grid(horizontalSpacing: 0, verticalSpacing: 2) {
                GridRow {
                    ForEach(Array(CalendarDays.weekdaySymbols(calendar).enumerated()), id: \.offset) { _, symbol in
                        Text(symbol)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                    }
                }
                ForEach(Array(CalendarDays.weeks(of: date, calendar: calendar).enumerated()), id: \.offset) { _, week in
                    GridRow {
                        ForEach(Array(week.enumerated()), id: \.offset) { _, day in
                            dayNumber(day, isToday: day == today, fontSize: 11, circle: 18)
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
        }
        .padding(12)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// This week, with today marked.
    private func week(_ date: Date) -> some View {
        let calendar = Calendar.current
        let days = CalendarDays.week(of: date, calendar: calendar)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(date, format: .dateTime.month(.wide).year())
                    .font(.system(size: 18, weight: .semibold))
                Spacer(minLength: 0)
                Text(date, format: .dateTime.weekday(.wide))
                    .textCase(.uppercase)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(red)
            }
            HStack(spacing: 0) {
                ForEach(days, id: \.self) { day in
                    VStack(spacing: 8) {
                        Text(day, format: .dateTime.weekday(.narrow))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                        dayNumber(calendar.component(.day, from: day), isToday: calendar.isDate(day, inSameDayAs: date),
                                  fontSize: 19, circle: 36)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(18)
    }

    @ViewBuilder
    private func dayNumber(_ day: Int?, isToday: Bool, fontSize: CGFloat, circle: CGFloat) -> some View {
        if let day {
            Text("\(day)")
                .widgetFont(size: fontSize, weight: isToday ? .bold : .medium, design: .rounded)
                .monospacedDigit()
                // On the red circle; in black and white the circle takes the text's colour, so the number flips.
                .foregroundStyle(isToday ? (isMonochrome ? (colorScheme == .dark ? Color.black : Color.white) : Color.white) : Color.primary)
                .frame(width: circle, height: circle)
                .background { if isToday { Circle().fill(red) } }
        } else {
            Color.clear.frame(width: circle, height: circle)
        }
    }
}

/// Calendar maths for the month and week layouts, following the user's first day of the week.
enum CalendarDays {
    /// The month as rows of seven, with `nil` before the first day and after the last.
    static func weeks(of date: Date, calendar: Calendar) -> [[Int?]] {
        guard let month = calendar.dateInterval(of: .month, for: date),
              let days = calendar.range(of: .day, in: .month, for: date)
        else { return [] }
        let leading = (calendar.component(.weekday, from: month.start) - calendar.firstWeekday + 7) % 7
        var cells: [Int?] = Array(repeating: nil, count: leading) + days.map { $0 }
        cells += Array(repeating: nil, count: (7 - cells.count % 7) % 7)
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
    }

    /// The seven days of the week `date` is in.
    static func week(of date: Date, calendar: Calendar) -> [Date] {
        guard let start = calendar.dateInterval(of: .weekOfYear, for: date)?.start else { return [date] }
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    /// One letter per weekday, starting from the user's first day of the week.
    static func weekdaySymbols(_ calendar: Calendar) -> [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        return (0..<7).map { symbols[(calendar.firstWeekday - 1 + $0) % 7] }
    }
}

/// An entry now, then one at every midnight.
struct MidnightSchedule: TimelineSchedule, Sendable {
    func entries(from startDate: Date, mode: TimelineScheduleMode) -> UnfoldFirstSequence<Date> {
        sequence(first: startDate) { date in
            Calendar.current.nextDate(after: date, matching: DateComponents(hour: 0, minute: 0, second: 0),
                                      matchingPolicy: .nextTime)
        }
    }
}
