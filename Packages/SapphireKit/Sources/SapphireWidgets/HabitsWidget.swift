import Foundation
import Observation
import OSLog
import SapphireCore
import SwiftUI

public struct Habit: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var symbol: String
    public var color: WidgetColor

    public init(id: UUID = UUID(), name: String, symbol: String, color: WidgetColor) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.color = color
    }
}

/// Which days each habit was done, kept in `habits.json`. Check-offs belong to the habit, not the widget, so the
/// same habit shows the same on the desktop and the lock screen.
@MainActor
@Observable
public final class HabitStore {
    /// Days as `DayKey` strings, by habit.
    private(set) var done: [UUID: Set<String>]
    @ObservationIgnored private let file: URL?
    private let log = Logger(subsystem: "dev.patrikrepkovsky.sapphire", category: "Habits")

    /// Kept for a little over a year, which the largest widget never shows all of.
    static let keptDays = 400

    public init() {
        let file = SapphireFolders.support.appending(path: "habits.json")
        self.file = file
        done = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([UUID: Set<String>].self, from: $0) } ?? [:]
    }

    /// Never saved, for tests.
    init(done: [UUID: Set<String>]) {
        file = nil
        self.done = done
    }

    func isDone(_ habit: UUID, on date: Date) -> Bool {
        done[habit, default: []].contains(DayKey.string(for: date))
    }

    func toggle(_ habit: UUID, on date: Date) {
        let day = DayKey.string(for: date)
        if done[habit, default: []].remove(day) == nil {
            done[habit, default: []].insert(day)
        }
        save()
    }

    func streak(_ habit: UUID, at date: Date) -> Int {
        Self.streak(days: done[habit, default: []], at: date)
    }

    /// Days in a row up to today, or up to yesterday while today isn't done yet, so a streak isn't lost in the
    /// morning.
    nonisolated static func streak(days: Set<String>, at date: Date, calendar: Calendar = .current) -> Int {
        var day = calendar.startOfDay(for: date)
        if !days.contains(DayKey.string(for: day, calendar: calendar)) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day) else { return 0 }
            day = yesterday
        }
        var count = 0
        while days.contains(DayKey.string(for: day, calendar: calendar)), let previous = calendar.date(byAdding: .day, value: -1, to: day) {
            count += 1
            day = previous
        }
        return count
    }

    private func save() {
        guard let file else { return }
        let oldest = DayKey.string(for: Date.now.addingTimeInterval(-Double(Self.keptDays) * 86400))
        let trimmed = done.mapValues { $0.filter { $0 >= oldest } }.filter { !$0.value.isEmpty }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(trimmed).write(to: file, options: .atomic)
        } catch {
            log.error("Couldn't save habits: \(String(describing: error), privacy: .public)")
        }
    }
}

public struct HabitsWidget: SapphireWidget {
    public struct Options: Codable, Equatable, Sendable {
        public var habits: [Habit]

        public init(habits: [Habit] = HabitsWidget.starterHabits) {
            self.habits = habits
        }

        private enum CodingKeys: String, CodingKey { case habits }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            habits = container.value(.habits, default: HabitsWidget.starterHabits)
        }
    }

    /// The same habits in every new widget, so two widgets started from them share their check-offs.
    public static let starterHabits = [
        Habit(id: UUID(uuidString: "6F1C6A0E-2E1B-4C51-9D0A-8C1B5E3A7D01")!, name: "Water", symbol: "drop.fill", color: .blue),
        Habit(id: UUID(uuidString: "6F1C6A0E-2E1B-4C51-9D0A-8C1B5E3A7D02")!, name: "Move", symbol: "figure.walk", color: .green),
        Habit(id: UUID(uuidString: "6F1C6A0E-2E1B-4C51-9D0A-8C1B5E3A7D03")!, name: "Read", symbol: "book.fill", color: .orange),
    ]

    public static let kind = "habits"
    public static let displayName = "Habits"
    public static let symbol = "checkmark.circle"
    public static let color = Color.green
    public static let sizes: [WidgetSize] = [.medium, .small, .large]
    public static let defaultOptions = Options()
    public static let category = WidgetCategory.personal

    /// Habits, and the days they were kept, are the person's.
    public static func shared(_ options: Options) -> Options {
        var options = options
        options.habits = starterHabits
        return options
    }

    public static func variants(for size: WidgetSize) -> [WidgetVariant] {
        switch size {
        case .small: [WidgetVariant("buttons", "Buttons"), WidgetVariant("list", "List")]
        case .medium, .wide: [WidgetVariant("week", "Week"), WidgetVariant("buttons", "Buttons")]
        case .large: [WidgetVariant("week", "Week"), WidgetVariant("month", "Month")]
        }
    }

    public static func makeView(options: Options, context: WidgetContext) -> some View {
        HabitsView(options: options, context: context)
    }
}

struct HabitsView: View {
    @Environment(HabitStore.self) private var store
    @Environment(\.isWidgetMonochrome) private var isMonochrome
    let options: HabitsWidget.Options
    let context: WidgetContext

    var body: some View {
        if options.habits.isEmpty {
            WidgetPlaceholder(symbol: "checkmark.circle", text: "Add habits in the editor")
        } else {
            TimelineView(MidnightSchedule()) { timeline in
                switch (context.size, context.variant) {
                case (.small, "list"): list(at: timeline.date, limit: 3)
                case (.small, _): buttons(at: timeline.date, limit: 4, columns: 2)
                case (_, "buttons"): buttons(at: timeline.date, limit: 4, columns: 4)
                case (.large, "month"): month(at: timeline.date)
                case (.large, _): week(at: timeline.date, limit: 6, large: true)
                default: week(at: timeline.date, limit: 3, large: false)
                }
            }
        }
    }

    private func color(_ habit: Habit) -> Color { .accent(habit.color.color, monochrome: isMonochrome) }

    /// Big round buttons that fill in when done today.
    private func buttons(at date: Date, limit: Int, columns: Int) -> some View {
        let habits = Array(options.habits.prefix(limit))
        let rows = stride(from: 0, to: habits.count, by: columns).map { Array(habits[$0..<min($0 + columns, habits.count)]) }
        let diameter: CGFloat = columns == 2 ? (habits.count > 2 ? 50 : 64) : 62
        return VStack(spacing: 10) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 10) {
                    ForEach(row) { habit in
                        VStack(spacing: 4) {
                            checkButton(habit, at: date, diameter: diameter)
                            Text(habit.name)
                                .font(.system(size: 11, weight: .semibold))
                                .lineLimit(1)
                            if columns > 2 {
                                streakLabel(habit, at: date)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .padding(14)
    }

    private func list(at date: Date, limit: Int) -> some View {
        VStack(spacing: 8) {
            ForEach(options.habits.prefix(limit)) { habit in
                HStack(spacing: 8) {
                    Image(systemName: habit.symbol)
                        .foregroundStyle(color(habit))
                        .frame(width: 18)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(habit.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        streakLabel(habit, at: date)
                    }
                    Spacer(minLength: 4)
                    checkButton(habit, at: date, diameter: 28)
                }
            }
        }
        .padding(14)
    }

    /// Each habit with the last seven days; today's can be ticked.
    private func week(at date: Date, limit: Int, large: Bool) -> some View {
        let days = (0..<7).reversed().compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: date) }
        let column: CGFloat = large ? 30 : 22
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                Spacer()
                ForEach(days, id: \.self) { day in
                    Text(day.formatted(.dateTime.weekday(.narrow)))
                        .font(.system(size: large ? 12 : 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: column)
                }
            }
            ForEach(Array(options.habits.prefix(limit).enumerated()), id: \.offset) { index, habit in
                Spacer(minLength: 4)
                HStack(spacing: 0) {
                    Image(systemName: habit.symbol)
                        .font(.system(size: large ? 17 : 13))
                        .foregroundStyle(color(habit))
                        .frame(width: large ? 24 : 20)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(habit.name).font(.system(size: large ? 15 : 13, weight: .semibold)).lineLimit(1)
                        streakLabel(habit, at: date)
                    }
                    .padding(.leading, 6)
                    Spacer(minLength: 4)
                    ForEach(days, id: \.self) { day in
                        if Calendar.current.isDate(day, inSameDayAs: date) {
                            checkButton(habit, at: day, diameter: large ? 27 : 20)
                                .frame(width: column)
                        } else {
                            Circle()
                                .fill(store.isDone(habit.id, on: day) ? color(habit) : Color.primary.opacity(0.15))
                                .frame(width: large ? 16 : 12, height: large ? 16 : 12)
                                .frame(width: column)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
    }

    /// The last five weeks or so for each habit, a square a day, in two rows.
    private func month(at date: Date) -> some View {
        let days = (0..<36).reversed().compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: date) }
        return VStack(alignment: .leading, spacing: 12) {
            ForEach(options.habits.prefix(4)) { habit in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: habit.symbol).foregroundStyle(color(habit))
                        Text(habit.name).font(.system(size: 13, weight: .semibold))
                        streakLabel(habit, at: date)
                        Spacer()
                        checkButton(habit, at: date, diameter: 22)
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 18), spacing: 3) {
                        ForEach(days, id: \.self) { day in
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(store.isDone(habit.id, on: day) ? color(habit) : Color.primary.opacity(0.12))
                                .aspectRatio(1, contentMode: .fit)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
    }

    private func checkButton(_ habit: Habit, at date: Date, diameter: CGFloat) -> some View {
        let isDone = store.isDone(habit.id, on: date)
        return Button {
            withAnimation(.snappy(duration: 0.25)) { store.toggle(habit.id, on: date) }
        } label: {
            ZStack {
                Circle().fill(isDone ? color(habit) : Color.primary.opacity(0.12))
                Circle().strokeBorder(color(habit).opacity(isDone ? 0 : 0.8), lineWidth: diameter > 30 ? 3 : 2)
                Image(systemName: isDone ? "checkmark" : habit.symbol)
                    .font(.system(size: diameter * 0.4, weight: .bold))
                    .foregroundStyle(isDone ? Color.white : color(habit))
            }
            .frame(width: diameter, height: diameter)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isDone ? "\(habit.name), done today" : "\(habit.name), not done today")
    }

    private func streakLabel(_ habit: Habit, at date: Date) -> some View {
        let streak = store.streak(habit.id, at: date)
        return Text(streak > 0 ? "\(streak) day\(streak == 1 ? "" : "s")" : "No streak")
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }
}
