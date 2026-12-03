import AppKit
import EventKit
import Foundation
import Observation
import SapphireCore
import SwiftUI

/// An event from the user's calendars, copied out of EventKit.
public struct CalendarEvent: Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    public var color: RGBAColor?

    public init(id: String, title: String, start: Date, end: Date, isAllDay: Bool = false, color: RGBAColor? = nil) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.color = color
    }

    /// "now", "in 12 min", "in 2 h 5 min", "tomorrow at 9:00".
    static func countdown(to event: CalendarEvent, from now: Date, calendar: Calendar = .current) -> String {
        if event.start <= now { return event.isAllDay ? "today" : "now" }
        let minutes = Int((event.start.timeIntervalSince(now) / 60).rounded(.up))
        if minutes < 60 { return "in \(minutes) min" }
        if minutes < 6 * 60 { return minutes % 60 == 0 ? "in \(minutes / 60) h" : "in \(minutes / 60) h \(minutes % 60) min" }
        let time = event.start.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(event.start, inSameDayAs: now) { return "at \(time)" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(event.start, inSameDayAs: tomorrow) {
            return event.isAllDay ? "tomorrow" : "tomorrow at \(time)"
        }
        return event.start.formatted(.dateTime.weekday(.wide)) + (event.isAllDay ? "" : " at \(time)")
    }

    /// Events still to come or under way at `now`, timed ones first among those happening now.
    static func upcoming(_ events: [CalendarEvent], at now: Date, includingAllDay: Bool) -> [CalendarEvent] {
        events
            .filter { $0.end > now && (includingAllDay || !$0.isAllDay) }
            .sorted { ($0.start, $0.isAllDay ? 1 : 0) < ($1.start, $1.isAllDay ? 1 : 0) }
    }
}

/// Whether Sapphire may read the user's events or reminders.
public enum EventKitAccess: Sendable {
    case notAsked, granted, denied

    static func current(for type: EKEntityType) -> EventKitAccess {
        switch EKEventStore.authorizationStatus(for: type) {
        case .fullAccess: .granted
        case .notDetermined: .notAsked
        default: .denied
        }
    }
}

/// The user's events from today to a week ahead, kept current while a widget shows them. Access to Calendars is
/// only ever asked for from the editor, never from a widget, which may be on the lock screen.
@MainActor
@Observable
public final class CalendarState {
    public private(set) var access: EventKitAccess
    public private(set) var events: [CalendarEvent] = []

    @ObservationIgnored private let isLive: Bool
    @ObservationIgnored private var store: EKEventStore?
    @ObservationIgnored private var users = 0
    @ObservationIgnored private var observer: NSObjectProtocol?
    @ObservationIgnored private var midnight: Task<Void, Never>?

    public init() {
        isLive = true
        access = .current(for: .event)
    }

    /// Fixed events, for tests.
    init(events: [CalendarEvent]) {
        isLive = false
        access = .granted
        self.events = events
    }

    public func beginUse() {
        users += 1
        if users == 1, isLive { start() }
    }

    public func endUse() {
        guard users > 0 else { return }
        users -= 1
        if users == 0 { stop() }
    }

    /// Asks for access to Calendars. Only call this from the editor.
    public func requestAccess() async {
        guard isLive else { return }
        let store = store ?? EKEventStore()
        self.store = store
        _ = try? await store.requestFullAccessToEvents()
        // Widgets already showing start over, so they also follow changes from now on.
        if users > 0 {
            stop()
            start()
        } else {
            access = .current(for: .event)
        }
    }

    private func start() {
        access = .current(for: .event)
        guard access == .granted else { return }
        if store == nil { store = EKEventStore() }
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        reload()
        // Today's window moves on at midnight.
        midnight = Task { [weak self] in
            while !Task.isCancelled {
                let next = Calendar.current.startOfDay(for: .now).addingTimeInterval(86400 + 1)
                try? await Task.sleep(for: .seconds(max(60, next.timeIntervalSinceNow)), tolerance: .seconds(30))
                self?.reload()
            }
        }
    }

    private func stop() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        midnight?.cancel()
        midnight = nil
    }

    private func reload() {
        guard let store, access == .granted else { return }
        let start = Calendar.current.startOfDay(for: .now)
        let end = start.addingTimeInterval(8 * 86400)
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        let loaded = store.events(matching: predicate).map { event in
            CalendarEvent(id: event.eventIdentifier ?? UUID().uuidString, title: event.title ?? "",
                          start: event.startDate, end: event.endDate, isAllDay: event.isAllDay,
                          color: event.calendar.cgColor.flatMap { NSColor(cgColor: $0) }.flatMap { RGBAColor(Color(nsColor: $0)) })
        }
        if loaded != events { events = loaded }
    }
}

public struct UpNextWidget: SapphireWidget {
    public struct Options: Codable, Equatable, Sendable {
        public var showsAllDay: Bool

        public init(showsAllDay: Bool = true) {
            self.showsAllDay = showsAllDay
        }

        private enum CodingKeys: String, CodingKey { case showsAllDay }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            showsAllDay = container.value(.showsAllDay, default: true)
        }
    }

    public static let kind = "upNext"
    public static let displayName = "Up Next"
    public static let symbol = "calendar.badge.clock"
    public static let color = Color.red
    public static let sizes: [WidgetSize] = [.medium, .small, .large]
    public static let defaultOptions = Options()
    public static let category = WidgetCategory.glance
    /// Event titles can say a lot, and anyone can see the lock screen.
    public static let defaultPrivacy = PrivacyLevel.redacted
    public static let redactedSummary: String? = "Times, without titles"

    enum Layout: String {
        case next, agenda
    }

    public static func variants(for size: WidgetSize) -> [WidgetVariant] {
        size == .small
            ? [WidgetVariant("next", "Next"), WidgetVariant("agenda", "Agenda")]
            : [WidgetVariant("agenda", "Agenda"), WidgetVariant("next", "Next")]
    }

    /// How many events fit in `height`, with a heading above each day's.
    static func agendaCount(_ events: [CalendarEvent], now: Date, height: CGFloat, row: CGFloat, heading: CGFloat,
                            calendar: Calendar = .current) -> Int {
        var used: CGFloat = 0
        var count = 0
        var lastDay: Date?
        for event in events {
            let day = calendar.startOfDay(for: max(event.start, now))
            let cost = row + (day == lastDay ? 0 : heading)
            guard used + cost <= height else { break }
            used += cost
            count += 1
            lastDay = day
        }
        return count
    }

    public static func makeView(options: Options, context: WidgetContext) -> some View {
        UpNextView(options: options, context: context)
    }
}

struct UpNextView: View {
    @Environment(CalendarState.self) private var calendar
    @Environment(\.isWidgetMonochrome) private var isMonochrome
    let options: UpNextWidget.Options
    let context: WidgetContext

    var body: some View {
        Group {
            switch calendar.access {
            case .granted:
                TimelineView(.everyMinute) { timeline in
                    content(CalendarEvent.upcoming(calendar.events, at: timeline.date, includingAllDay: options.showsAllDay),
                            now: timeline.date)
                }
            case .notAsked:
                WidgetPlaceholder(symbol: "calendar", text: "Allow access to Calendars in the editor")
            case .denied:
                WidgetPlaceholder(symbol: "calendar.badge.exclamationmark", text: "Turn on Calendars for Sapphire in System Settings")
            }
        }
        .onAppear { calendar.beginUse() }
        .onDisappear { calendar.endUse() }
    }

    @ViewBuilder
    private func content(_ events: [CalendarEvent], now: Date) -> some View {
        if events.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "checkmark.circle").font(.system(size: 28))
                Text("Nothing coming up").font(.system(size: 14, weight: .semibold))
                Text("for the next week").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            .foregroundStyle(.secondary)
        } else if context.variant == UpNextWidget.Layout.next.rawValue {
            next(events, now: now)
        } else {
            agenda(events, now: now)
        }
    }

    /// The next event large, with how long until it starts, and the ones after it.
    private func next(_ events: [CalendarEvent], now: Date) -> some View {
        let first = events[0]
        let later = Array(events.dropFirst().prefix(context.size == .large ? 5 : context.size == .medium ? 2 : 0))
        return VStack(alignment: .leading, spacing: 0) {
            Text(CalendarEvent.countdown(to: first, from: now).capitalizedFirst)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(color(first))
            Text(title(first))
                .font(.system(size: context.size == .small ? 18 : 22, weight: .semibold))
                .lineLimit(context.size == .small ? 3 : 2)
                .minimumScaleFactor(0.8)
                .padding(.top, 2)
            Text(timeRange(first))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.top, 2)
            Spacer(minLength: 8)
            if !later.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(later) { row($0, now: now, fontSize: 12) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(16)
    }

    /// Today's and the next days' events, under a heading for each day, as many as fit. A medium widget is wide
    /// enough to give each event one line.
    private func agenda(_ events: [CalendarEvent], now: Date) -> some View {
        let isCompact = context.size == .medium
        let fontSize: CGFloat = context.size == .small ? 12 : 13
        let spacing: CGFloat = 6
        let fitting = UpNextWidget.agendaCount(events, now: now, height: context.size.points.height - 32 + spacing,
                                               row: (isCompact ? 17 : fontSize * 2.5) + spacing, heading: 14 + spacing)
        let shown = Array(events.prefix(max(1, fitting)))
        let days = Dictionary(grouping: shown) { Calendar.current.startOfDay(for: max($0.start, now)) }.sorted { $0.key < $1.key }
        return VStack(alignment: .leading, spacing: spacing) {
            ForEach(days, id: \.key) { day, dayEvents in
                Text(dayName(day, now: now))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                ForEach(dayEvents) { event in
                    if isCompact {
                        compactRow(event, now: now)
                    } else {
                        row(event, now: now, fontSize: fontSize)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(16)
    }

    private func row(_ event: CalendarEvent, now: Date, fontSize: CGFloat) -> some View {
        HStack(spacing: 7) {
            Capsule()
                .fill(color(event))
                .frame(width: 3, height: fontSize * 2.3)
            VStack(alignment: .leading, spacing: 1) {
                Text(title(event))
                    .font(.system(size: fontSize, weight: .semibold))
                    .lineLimit(1)
                Text(event.start <= now && !event.isAllDay ? "Now · until \(event.end.formatted(date: .omitted, time: .shortened))" : timeRange(event))
                    .font(.system(size: fontSize - 1, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private func compactRow(_ event: CalendarEvent, now: Date) -> some View {
        HStack(spacing: 7) {
            Capsule()
                .fill(color(event))
                .frame(width: 3, height: 15)
            Text(event.isAllDay ? "All day" : event.start <= now ? "Now" : event.start.formatted(date: .omitted, time: .shortened))
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 62, alignment: .leading)
            Text(title(event))
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
        }
    }

    private func title(_ event: CalendarEvent) -> String {
        if context.privacy == .redacted { return "Event" }
        return event.title.isEmpty ? "Untitled" : event.title
    }

    private func timeRange(_ event: CalendarEvent) -> String {
        event.isAllDay ? "All day"
            : "\(event.start.formatted(date: .omitted, time: .shortened)) – \(event.end.formatted(date: .omitted, time: .shortened))"
    }

    private func dayName(_ day: Date, now: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDate(day, inSameDayAs: now) { return "Today" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(day, inSameDayAs: tomorrow) { return "Tomorrow" }
        return day.formatted(.dateTime.weekday(.wide).day().month())
    }

    private func color(_ event: CalendarEvent) -> Color {
        .accent(event.color.map { Color($0) } ?? .accentColor, monochrome: isMonochrome)
    }
}

extension String {
    var capitalizedFirst: String {
        prefix(1).uppercased() + dropFirst()
    }
}
