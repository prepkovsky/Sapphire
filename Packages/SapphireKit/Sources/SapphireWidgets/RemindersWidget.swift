import AppKit
import EventKit
import Foundation
import Observation
import OSLog
import SapphireCore
import SwiftUI

/// A reminder that isn't done yet, copied out of EventKit.
public struct ReminderItem: Identifiable, Equatable, Sendable {
    /// When a reminder is due, as the widget groups them.
    enum DueDay: Int, Comparable {
        case overdue, today, tomorrow, later, none

        static func < (lhs: DueDay, rhs: DueDay) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public var id: String
    public var title: String
    /// The start of the day for reminders due on a day rather than at a time.
    public var due: Date?
    public var hasTime: Bool
    /// EventKit's: 0 for none, 1–4 high, 5 medium, 6–9 low.
    public var priority: Int
    public var listID: String
    public var created: Date?

    public init(id: String, title: String, due: Date? = nil, hasTime: Bool = false, priority: Int = 0, listID: String = "",
                created: Date? = nil) {
        self.id = id
        self.title = title
        self.due = due
        self.hasTime = hasTime
        self.priority = priority
        self.listID = listID
        self.created = created
    }

    init(copying reminder: EKReminder) {
        var due: Date?
        var hasTime = false
        if let components = reminder.dueDateComponents {
            due = (components.calendar ?? .current).date(from: components)
            hasTime = components.hour != nil
        }
        self.init(id: reminder.calendarItemIdentifier, title: reminder.title ?? "", due: due, hasTime: hasTime,
                  priority: reminder.priority, listID: reminder.calendar?.calendarIdentifier ?? "", created: reminder.creationDate)
    }

    func dueDay(at now: Date, calendar: Calendar = .current) -> DueDay {
        guard let due else { return .none }
        let today = calendar.startOfDay(for: now)
        if hasTime ? due < now : due < today { return .overdue }
        if calendar.isDate(due, inSameDayAs: today) { return .today }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: today), calendar.isDate(due, inSameDayAs: tomorrow) {
            return .tomorrow
        }
        return .later
    }

    /// "Today", "Tomorrow at 9:00", "Friday", "5 Dec". `short` gives just the time for today's timed reminders and
    /// leaves the time off other days, for the end of a one-line row. Days past are dates, never weekdays, so
    /// last Tuesday can't be taken for next.
    func dueText(at now: Date, short: Bool, calendar: Calendar = .current) -> String? {
        guard let due else { return nil }
        let time = timeText(calendar: calendar)
        let today = calendar.startOfDay(for: now)
        let days = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: due)).day ?? 0
        if short, days == 0, let time { return time }
        let day: String
        switch days {
        case 0: day = "Today"
        case 1: day = "Tomorrow"
        case -1: day = "Yesterday"
        case 2...6:
            var style = Date.FormatStyle.dateTime.weekday(short ? .abbreviated : .wide)
            style.timeZone = calendar.timeZone
            day = due.formatted(style)
        default:
            var style = calendar.component(.year, from: due) == calendar.component(.year, from: now)
                ? Date.FormatStyle.dateTime.day().month() : Date.FormatStyle.dateTime.day().month().year()
            style.timeZone = calendar.timeZone
            day = due.formatted(style)
        }
        guard !short, let time else { return day }
        return "\(day) at \(time)"
    }

    /// The time it's due, for reminders due at one.
    func timeText(calendar: Calendar = .current) -> String? {
        guard let due, hasTime else { return nil }
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = calendar.timeZone
        return due.formatted(style)
    }

    /// Reminders' own marks: "!!!" for high, "!!" for medium, "!" for low.
    var priorityMarks: String? {
        switch priority {
        case 1...4: "!!!"
        case 5: "!!"
        case 6...9: "!"
        default: nil
        }
    }

    /// The order the widget lists them in: by when they're due, those with no date last (oldest first), then the
    /// most important first.
    static func precedes(_ lhs: ReminderItem, _ rhs: ReminderItem) -> Bool {
        switch (lhs.due, rhs.due) {
        case let (left?, right?) where left != right: return left < right
        case (.some, nil): return true
        case (nil, .some): return false
        default: break
        }
        let rank = { (priority: Int) in priority == 0 ? 10 : priority }
        if rank(lhs.priority) != rank(rhs.priority) { return rank(lhs.priority) < rank(rhs.priority) }
        if lhs.created != rhs.created { return (lhs.created ?? .distantFuture) < (rhs.created ?? .distantFuture) }
        return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
    }
}

/// One of the user's lists in Reminders.
public struct ReminderList: Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var color: RGBAColor?

    public init(id: String, title: String, color: RGBAColor? = nil) {
        self.id = id
        self.title = title
        self.color = color
    }
}

/// Which of the reminders a widget shows, like Reminders' own smart lists.
public enum ReminderScope: String, Codable, CaseIterable, Sendable {
    case today, scheduled, all

    public var displayName: String {
        switch self {
        case .today: "Today"
        case .scheduled: "Scheduled"
        case .all: "All"
        }
    }
}

/// The user's reminders that aren't done yet, kept current while a widget shows them. Access to Reminders is only
/// ever asked for from the editor, never from a widget, which may be on the lock screen.
@MainActor
@Observable
public final class RemindersState {
    public private(set) var access: EventKitAccess
    public private(set) var reminders: [ReminderItem] = []
    public private(set) var lists: [ReminderList] = []
    /// Ticked off on a widget and about to be completed. Ticking one again before then takes it back.
    public private(set) var completing: Set<ReminderItem.ID> = []

    @ObservationIgnored private let isLive: Bool
    @ObservationIgnored private var store: EKEventStore?
    @ObservationIgnored private var users = 0
    @ObservationIgnored private var observer: NSObjectProtocol?
    @ObservationIgnored private var fetches = 0
    @ObservationIgnored private var commits: [ReminderItem.ID: Task<Void, Never>] = [:]
    @ObservationIgnored private let log = Logger(subsystem: "dev.patrikrepkovsky.sapphire", category: "Reminders")

    /// How long a ticked reminder stays, so a slip can be taken back.
    static let undoWindow: Duration = .seconds(1.5)

    public init() {
        isLive = true
        access = .current(for: .reminder)
    }

    /// Fixed reminders, for tests.
    init(reminders: [ReminderItem], lists: [ReminderList], completing: Set<ReminderItem.ID> = []) {
        isLive = false
        access = .granted
        self.reminders = reminders
        self.lists = lists
        self.completing = completing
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

    /// Asks for access to Reminders. Only call this from the editor.
    public func requestAccess() async {
        guard isLive else { return }
        let store = store ?? EKEventStore()
        self.store = store
        _ = try? await store.requestFullAccessToReminders()
        // Widgets already showing start over, so they also follow changes from now on.
        if users > 0 {
            stop()
            start()
        } else {
            access = .current(for: .reminder)
        }
    }

    /// Ticks a reminder off, or takes the tick back. It's completed in Reminders once the undo window has passed.
    /// Only for the desktop: on the lock screen, anyone at the Mac could change the user's reminders.
    public func toggleCompletion(of id: ReminderItem.ID) {
        if completing.contains(id) {
            completing.remove(id)
            commits.removeValue(forKey: id)?.cancel()
            return
        }
        completing.insert(id)
        guard isLive else { return }
        commits[id] = Task { [weak self] in
            try? await Task.sleep(for: Self.undoWindow)
            guard !Task.isCancelled else { return }
            self?.complete(id)
        }
    }

    private func complete(_ id: ReminderItem.ID) {
        commits[id] = nil
        guard let store, let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else {
            completing.remove(id)
            return
        }
        reminder.isCompleted = true
        do {
            try store.save(reminder, commit: true)
        } catch {
            completing.remove(id)
            log.error("Couldn't complete a reminder: \(error, privacy: .public)")
        }
        // It stays in `completing` until the reload drops it, so it doesn't flash back unticked.
        reload()
    }

    private func start() {
        access = .current(for: .reminder)
        guard access == .granted else { return }
        if store == nil { store = EKEventStore() }
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        reload()
    }

    private func stop() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
    }

    private func reload() {
        guard let store, access == .granted else { return }
        let loadedLists = store.calendars(for: .reminder).map { list in
            ReminderList(id: list.calendarIdentifier, title: list.title,
                         color: list.cgColor.flatMap { NSColor(cgColor: $0) }.flatMap { RGBAColor(Color(nsColor: $0)) })
        }
        if loadedLists != lists { lists = loadedLists }
        fetches += 1
        let fetch = fetches
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        // EventKit calls back on a queue of its own, so the reminders are copied there and brought back.
        store.fetchReminders(matching: predicate) { @Sendable found in
            let items = (found ?? []).map(ReminderItem.init(copying:))
            Task { @MainActor in self.loaded(items, fetch: fetch) }
        }
    }

    private func loaded(_ items: [ReminderItem], fetch: Int) {
        // An older fetch that finished late.
        guard fetch == fetches else { return }
        if items != reminders { reminders = items }
        let open = Set(items.map(\.id))
        let finished = completing.filter { !open.contains($0) && commits[$0] == nil }
        if !finished.isEmpty { completing.subtract(finished) }
    }
}

public struct RemindersWidget: SapphireWidget {
    public struct Options: Codable, Equatable, Sendable {
        public var scope: ReminderScope
        /// One list's reminders, or every list's when `nil`.
        public var listID: String?

        public init(scope: ReminderScope = .all, listID: String? = nil) {
            self.scope = scope
            self.listID = listID
        }

        private enum CodingKeys: String, CodingKey { case scope, listID }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            scope = container.value(.scope, default: .all)
            listID = container.value(.listID, default: nil)
        }
    }

    public static let kind = "reminders"
    public static let displayName = "Reminders"
    public static let symbol = "checklist"
    public static let color = Color.orange
    public static let sizes: [WidgetSize] = [.medium, .small, .large]
    public static let defaultOptions = Options()
    public static let category = WidgetCategory.glance

    /// A list belongs to the person, and is theirs alone to name.
    public static func shared(_ options: Options) -> Options {
        var options = options
        options.listID = nil
        return options
    }
    /// Reminders can say a lot, and anyone can see the lock screen.
    public static let defaultPrivacy = PrivacyLevel.redacted
    public static let redactedSummary: String? = "Due dates, without titles"

    enum Layout: String {
        case list, count, byDate
    }

    public static func variants(for size: WidgetSize) -> [WidgetVariant] {
        switch size {
        case .small: [WidgetVariant("list", "List"), WidgetVariant("count", "Count")]
        case .medium, .wide: [WidgetVariant("list", "List"), WidgetVariant("count", "Count & List")]
        case .large: [WidgetVariant("list", "List"), WidgetVariant("byDate", "By Date")]
        }
    }

    /// The reminders a widget lists, in order.
    static func shown(_ reminders: [ReminderItem], scope: ReminderScope, listID: String?, at now: Date,
                      calendar: Calendar = .current) -> [ReminderItem] {
        reminders
            .filter { reminder in
                guard listID == nil || reminder.listID == listID else { return false }
                switch scope {
                case .all: return true
                case .scheduled: return reminder.due != nil
                case .today: return reminder.dueDay(at: now, calendar: calendar) <= .today
                }
            }
            .sorted(by: ReminderItem.precedes)
    }

    /// How many rows fit in `height`, each as tall as it says, with a heading above the first row of each section.
    static func fittingCount<Section: Equatable>(_ rows: [(height: CGFloat, section: Section)], in height: CGFloat,
                                                 heading: CGFloat, spacing: CGFloat) -> Int {
        var used = -spacing
        var count = 0
        var lastSection: Section?
        for row in rows {
            let startsSection = row.section != lastSection && heading > 0
            let cost = row.height + spacing + (startsSection ? heading + spacing : 0)
            guard used + cost <= height else { break }
            used += cost
            count += 1
            lastSection = row.section
        }
        return count
    }

    public static func makeView(options: Options, context: WidgetContext) -> some View {
        RemindersView(options: options, context: context)
    }
}

struct RemindersView: View {
    @Environment(RemindersState.self) private var state
    @Environment(\.isWidgetMonochrome) private var isMonochrome
    let options: RemindersWidget.Options
    let context: WidgetContext

    private let padding: CGFloat = 16
    private let headerHeight: CGFloat = 20
    private let compactHeight: CGFloat = 22
    private let spacing: CGFloat = 4

    var body: some View {
        Group {
            switch state.access {
            case .granted:
                TimelineView(.everyMinute) { timeline in
                    content(now: timeline.date)
                }
            case .notAsked:
                WidgetPlaceholder(symbol: "checklist", text: "Allow access to Reminders in the editor")
            case .denied:
                WidgetPlaceholder(symbol: "exclamationmark.circle", text: "Turn on Reminders for Sapphire in System Settings")
            }
        }
        .onAppear { state.beginUse() }
        .onDisappear { state.endUse() }
    }

    /// The chosen list, while it still exists. One that's gone shows every list's reminders.
    private var list: ReminderList? {
        options.listID.flatMap { id in state.lists.first { $0.id == id } }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        let reminders = RemindersWidget.shown(state.reminders, scope: options.scope, listID: list?.id, at: now)
        let inner = CGSize(width: context.size.points.width - 2 * padding, height: context.size.points.height - 2 * padding)
        Group {
            switch (context.size, RemindersWidget.Layout(rawValue: context.variant)) {
            case (.small, .count):
                countTile(reminders, showsNext: true)
            case (_, .count):
                HStack(alignment: .top, spacing: 16) {
                    countTile(reminders, showsNext: false)
                        .frame(width: 104)
                    rows(reminders, now: now, height: inner.height, full: false)
                }
            case (.large, .byDate):
                VStack(alignment: .leading, spacing: 10) {
                    header(count: reminders.count)
                    byDate(reminders, now: now, height: inner.height - headerHeight - 10)
                }
            default:
                VStack(alignment: .leading, spacing: 8) {
                    header(count: reminders.count)
                    rows(reminders, now: now, height: inner.height - headerHeight - 8, full: context.size == .large)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(padding)
    }

    // MARK: Layouts

    private func header(count: Int) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 15, weight: .bold))
                .lineLimit(1)
            Spacer(minLength: 6)
            Text("\(count)")
                .font(.system(size: 15, weight: .bold))
                .monospacedDigit()
        }
        .foregroundStyle(tint)
        .frame(height: headerHeight)
    }

    /// Like Reminders' own smart lists: a symbol and how many there are, then the list's name.
    private func countTile(_ reminders: [ReminderItem], showsNext: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                Image(systemName: symbol)
                    .resizable()
                    .frame(width: 34, height: 34)
                    .foregroundStyle(tint)
                Spacer(minLength: 4)
                Text("\(reminders.count)")
                    .font(.system(size: 34, weight: .bold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            Spacer(minLength: 6)
            Text(title)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if showsNext {
                Text(reminders.first.map { title($0) } ?? emptyText)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(2)
                    .padding(.top, 3)
            }
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func rows(_ reminders: [ReminderItem], now: Date, height: CGFloat, full: Bool) -> some View {
        if reminders.isEmpty {
            allDone
        } else {
            let heights = reminders.map { full && hasDetails($0, now: now) ? 36 : compactHeight }
            let fitting = RemindersWidget.fittingCount(heights.map { (height: $0, section: 0) }, in: height, heading: 0, spacing: spacing)
            VStack(alignment: .leading, spacing: spacing) {
                ForEach(reminders.prefix(max(1, fitting))) { reminder in
                    if full {
                        fullRow(reminder, now: now)
                    } else {
                        compactRow(reminder, now: now, due: context.size == .small ? nil : reminder.dueText(at: now, short: true))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    /// Under headings for overdue, today, tomorrow, later and no date.
    @ViewBuilder
    private func byDate(_ reminders: [ReminderItem], now: Date, height: CGFloat) -> some View {
        if reminders.isEmpty {
            allDone
        } else {
            let headingHeight: CGFloat = 14
            let days = reminders.map { $0.dueDay(at: now) }
            let fitting = RemindersWidget.fittingCount(days.map { (height: compactHeight, section: $0) }, in: height,
                                                       heading: headingHeight, spacing: spacing)
            let shown = Array(zip(reminders, days).prefix(max(1, fitting)))
            let sections = Dictionary(grouping: shown, by: \.1).sorted { $0.key < $1.key }
            VStack(alignment: .leading, spacing: spacing) {
                ForEach(sections, id: \.key) { day, entries in
                    Text(heading(day))
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(day == .overdue ? Color.accent(.red, monochrome: isMonochrome) : .secondary)
                        .textCase(.uppercase)
                        .frame(height: headingHeight)
                    // Under Today and Tomorrow, the day goes without saying.
                    ForEach(entries, id: \.0.id) { reminder, _ in
                        compactRow(reminder, now: now, due: day == .today || day == .tomorrow
                            ? reminder.timeText() : reminder.dueText(at: now, short: true))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    private var allDone: some View {
        VStack(spacing: 6) {
            Image(systemName: "checkmark.circle").font(.system(size: 26))
            Text("All done").font(.system(size: 14, weight: .semibold))
            Text(emptyText).font(.system(size: 12)).foregroundStyle(.secondary)
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Rows

    private func compactRow(_ reminder: ReminderItem, now: Date, due: String?) -> some View {
        HStack(spacing: 8) {
            checkCircle(reminder, diameter: 16)
            reminderTitle(reminder, size: 13)
            Spacer(minLength: 4)
            if let due {
                Text(due)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(dueColor(reminder, now: now))
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .frame(height: compactHeight)
    }

    /// With when it's due, how important it is and, when every list is shown, which list it's on.
    private func fullRow(_ reminder: ReminderItem, now: Date) -> some View {
        HStack(alignment: .top, spacing: 9) {
            checkCircle(reminder, diameter: 17)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                reminderTitle(reminder, size: 14)
                if hasDetails(reminder, now: now) {
                    let parts = details(reminder, now: now)
                    HStack(spacing: 4) {
                        ForEach(parts.indices, id: \.self) { index in
                            if index > 0 { Text("·").foregroundStyle(.secondary) }
                            Text(parts[index].text).foregroundStyle(parts[index].color)
                        }
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                }
            }
        }
        .frame(height: hasDetails(reminder, now: now) ? 36 : compactHeight, alignment: .top)
    }

    private func reminderTitle(_ reminder: ReminderItem, size: CGFloat) -> some View {
        let isDone = state.completing.contains(reminder.id)
        return Text(title(reminder))
            .font(.system(size: size, weight: .medium))
            .strikethrough(isDone)
            .foregroundStyle(isDone ? .secondary : .primary)
            .lineLimit(1)
    }

    /// A button on the desktop. On the lock screen, where anyone at the Mac could press it, only a circle.
    @ViewBuilder
    private func checkCircle(_ reminder: ReminderItem, diameter: CGFloat) -> some View {
        let isDone = state.completing.contains(reminder.id)
        let circle = Group {
            if isDone {
                // The tick is cut out of the circle, so it reads on any background.
                Image(systemName: "checkmark.circle.fill")
                    .resizable()
                    .foregroundStyle(color(of: reminder))
            } else {
                Circle()
                    .strokeBorder(color(of: reminder).opacity(0.9), lineWidth: 1.5)
            }
        }
        .frame(width: diameter, height: diameter)
        if context.surface == .desktop {
            Button {
                withAnimation(.snappy(duration: 0.2)) { state.toggleCompletion(of: reminder.id) }
            } label: {
                circle.contentShape(Circle().inset(by: -4))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isDone ? "Undo completing \(title(reminder))" : "Complete \(title(reminder))")
        } else {
            circle.accessibilityHidden(true)
        }
    }

    // MARK: Text and colour

    private var isRedacted: Bool { context.privacy == .redacted }

    /// The chosen list's name, or the smart list's. A list's name can say a lot too, so redacted widgets leave it out.
    private var title: String {
        if let list, !isRedacted { return list.title }
        return options.scope == .all ? "Reminders" : options.scope.displayName
    }

    private var symbol: String {
        if list != nil { return "list.bullet.circle.fill" }
        switch options.scope {
        case .today: return "calendar.circle.fill"
        case .scheduled: return "clock.circle.fill"
        case .all: return "tray.circle.fill"
        }
    }

    /// As in Reminders: the list's colour, or blue for Today, red for Scheduled and plain for All.
    private var tint: Color {
        let color: Color = if let list {
            list.color.map { Color($0) } ?? .gray
        } else {
            switch options.scope {
            case .today: .blue
            case .scheduled: .red
            case .all: .primary
            }
        }
        return .accent(color, monochrome: isMonochrome)
    }

    private var emptyText: String {
        switch options.scope {
        case .today: "Nothing due today"
        case .scheduled: "Nothing scheduled"
        case .all: "No reminders"
        }
    }

    private func title(_ reminder: ReminderItem) -> String {
        if isRedacted { return "Reminder" }
        return reminder.title.isEmpty ? "New Reminder" : reminder.title
    }

    private func listName(of reminder: ReminderItem) -> String? {
        guard list == nil, !isRedacted, state.lists.count > 1 else { return nil }
        return state.lists.first { $0.id == reminder.listID }?.title
    }

    private func details(_ reminder: ReminderItem, now: Date) -> [(text: String, color: Color)] {
        var parts: [(text: String, color: Color)] = []
        if let marks = reminder.priorityMarks { parts.append((marks, .accent(.orange, monochrome: isMonochrome))) }
        if let due = reminder.dueText(at: now, short: false) { parts.append((due, dueColor(reminder, now: now))) }
        if let listName = listName(of: reminder) { parts.append((listName, .secondary)) }
        return parts
    }

    private func hasDetails(_ reminder: ReminderItem, now: Date) -> Bool {
        reminder.due != nil || reminder.priorityMarks != nil || listName(of: reminder) != nil
    }

    private func heading(_ day: ReminderItem.DueDay) -> String {
        switch day {
        case .overdue: "Overdue"
        case .today: "Today"
        case .tomorrow: "Tomorrow"
        case .later: "Later"
        case .none: "No Date"
        }
    }

    private func color(of reminder: ReminderItem) -> Color {
        let listColor = state.lists.first { $0.id == reminder.listID }?.color
        return .accent(listColor.map { Color($0) } ?? .gray, monochrome: isMonochrome)
    }

    private func dueColor(_ reminder: ReminderItem, now: Date) -> Color {
        reminder.dueDay(at: now) == .overdue ? .accent(.red, monochrome: isMonochrome) : .secondary
    }
}
