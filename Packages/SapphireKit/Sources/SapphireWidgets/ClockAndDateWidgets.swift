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
    public static let sizes: [WidgetSize] = [.small, .medium]
    public static let defaultOptions = Options()

    public static func makeView(options: Options, context: WidgetContext) -> some View {
        ClockView(options: options, size: context.size)
    }
}

struct ClockView: View {
    let options: ClockWidget.Options
    let size: WidgetSize

    var body: some View {
        // Redraws once a minute, on the minute, unless seconds are shown.
        if options.showsSeconds {
            TimelineView(.periodic(from: .now, by: 1)) { content(at: $0.date) }
        } else {
            TimelineView(.everyMinute) { content(at: $0.date) }
        }
    }

    private func content(at date: Date) -> some View {
        let time = options.showsSeconds ? Date.FormatStyle.dateTime.hour().minute().second() : .dateTime.hour().minute()
        return VStack(spacing: 2) {
            Text(date, format: time)
                .font(.system(size: size == .small ? 40 : 60, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            Text(date, format: size == .small ? .dateTime.weekday(.wide) : .dateTime.weekday(.wide).day().month(.wide))
                .font(.system(size: size == .small ? 15 : 17, weight: .medium))
                .foregroundStyle(.white.opacity(0.7))
        }
        .padding(16)
    }
}

public struct DateWidget: SapphireWidget {
    public struct Options: Codable, Equatable, Sendable {
        public init() {}
    }

    public static let kind = "date"
    public static let displayName = "Date"
    public static let symbol = "calendar"
    public static let sizes: [WidgetSize] = [.small, .medium]
    public static let defaultOptions = Options()

    public static func makeView(options: Options, context: WidgetContext) -> some View {
        DateView(size: context.size)
    }
}

struct DateView: View {
    let size: WidgetSize

    var body: some View {
        // Nothing changes until midnight.
        TimelineView(MidnightSchedule()) { context in
            let date = context.date
            if size == .small {
                VStack(spacing: 0) {
                    Text(date, format: .dateTime.weekday(.wide))
                        .textCase(.uppercase)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.red)
                    Text(date, format: .dateTime.day())
                        .font(.system(size: 64, weight: .semibold, design: .rounded))
                    Text(date, format: .dateTime.month(.wide))
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.white.opacity(0.7))
                }
            } else {
                HStack(spacing: 18) {
                    Text(date, format: .dateTime.day())
                        .font(.system(size: 76, weight: .semibold, design: .rounded))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(date, format: .dateTime.weekday(.wide))
                            .textCase(.uppercase)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.red)
                        Text(date, format: .dateTime.month(.wide).year())
                            .font(.system(size: 20, weight: .semibold))
                    }
                }
            }
        }
        .padding(16)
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
