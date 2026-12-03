import Foundation
import SapphireCore
import Testing
@testable import SapphireWidgets

private let utc = TimeZone(identifier: "UTC")!

private func utcCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = utc
    return calendar
}

private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, in timeZone: TimeZone = utc) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

struct CatalogRulesTests {
    @Test func everyKindHasACategory() {
        for category in WidgetCategory.allCases {
            #expect(!WidgetCatalog.all.filter { $0.category == category }.isEmpty, "\(category)")
        }
    }

    @Test func shortcutsStayOffTheLockScreen() throws {
        let shortcuts = try #require(WidgetCatalog.kind("shortcuts"))
        #expect(!shortcuts.allows(.lockScreen))
        #expect(shortcuts.allows(.desktop))
        #expect(try #require(WidgetCatalog.kind("clock")).allows(.lockScreen))
    }

    @Test func personalWidgetsStartPrivateOnTheLockScreen() throws {
        let upNext = try #require(WidgetCatalog.kind("upNext"))
        let photos = try #require(WidgetCatalog.kind("photos"))
        let widget = WidgetInstance(kind: "upNext", size: .medium, center: RelativePoint(x: 0.5, y: 0.5))
        #expect(upNext.privacy(for: widget, on: .lockScreen) == .redacted)
        #expect(upNext.privacy(for: widget, on: .desktop) == .full)
        #expect(photos.privacy(for: widget, on: .lockScreen) == .hidden)
        #expect(try #require(WidgetCatalog.kind("reminders")).privacy(for: widget, on: .lockScreen) == .redacted)
    }

    @Test func optionsLoadFromNothing() throws {
        #expect(try JSONValue.emptyObject.decode(WeatherWidget.Options.self) == WeatherWidget.Options())
        #expect(try JSONValue.emptyObject.decode(WorldClocksWidget.Options.self) == WorldClocksWidget.Options())
        #expect(try JSONValue.emptyObject.decode(FocusTimerWidget.Options.self) == FocusTimerWidget.Options())
        #expect(try JSONValue.emptyObject.decode(UpNextWidget.Options.self) == UpNextWidget.Options())
        #expect(try JSONValue.emptyObject.decode(RemindersWidget.Options.self) == RemindersWidget.Options())
        #expect(try JSONValue.emptyObject.decode(HabitsWidget.Options.self) == HabitsWidget.Options())
        #expect(try JSONValue.emptyObject.decode(ShortcutsWidget.Options.self) == ShortcutsWidget.Options())
        #expect(try JSONValue.emptyObject.decode(PhotoFrameWidget.Options.self) == PhotoFrameWidget.Options())
        #expect(try JSONValue.emptyObject.decode(TopAppsWidget.Options.self) == TopAppsWidget.Options())
        #expect(try JSONValue.emptyObject.decode(DeviceBatteriesWidget.Options.self) == DeviceBatteriesWidget.Options())
        #expect(try JSONValue.emptyObject.decode(SunMoonWidget.Options.self) == SunMoonWidget.Options())
        // A value of the wrong type falls back too, rather than losing the rest.
        let note = try JSONValue.object(["text": .string("Milk"), "color": .string("fromTheFuture")]).decode(NoteWidget.Options.self)
        #expect(note == NoteWidget.Options(text: "Milk", color: .yellow))
    }

    @Test func optionsSurviveSaving() throws {
        let countdown = CountdownWidget.Options(title: "Trip", date: date(2027, 3, 1), symbol: "airplane", color: .blue)
        #expect(try JSONValue(encoding: countdown).decode(CountdownWidget.Options.self) == countdown)
        let weather = WeatherWidget.Options(location: GeoLocation(name: "Oslo", latitude: 59.9, longitude: 10.7, timeZone: "Europe/Oslo"),
                                            unit: .celsius)
        #expect(try JSONValue(encoding: weather).decode(WeatherWidget.Options.self) == weather)
    }
}

struct WeatherTests {
    static let forecast = """
    {"timezone":"Europe/Bratislava","utc_offset_seconds":3600,
     "current":{"temperature_2m":3.4,"apparent_temperature":0.9,"relative_humidity_2m":81,"weather_code":3,"is_day":1,"wind_speed_10m":12.5},
     "hourly":{"time":[1764658800,1764662400,1764666000],"temperature_2m":[3.1,3.6,null],"weather_code":[3,61,61],"is_day":[1,1,0],
               "precipitation_probability":[10,60,70]},
     "daily":{"time":[1764630000,1764716400],"weather_code":[61,0],"temperature_2m_max":[5.2,7.0],"temperature_2m_min":[-1.0,0.5],
              "sunrise":[1764656700,1764743160],"sunset":[1764687300,1764773640],"uv_index_max":[0.9,1.2],"precipitation_probability_max":[70,5]}}
    """

    @Test func readsOpenMeteo() throws {
        let forecast = try Forecast.decode(Data(Self.forecast.utf8), fetchedAt: Date(timeIntervalSince1970: 1764660000))
        #expect(forecast.temperature == 3.4)
        #expect(forecast.feelsLike == 0.9)
        #expect(forecast.humidity == 81)
        #expect(forecast.timeZone.identifier == "Europe/Bratislava")
        // The hour with no temperature is left out.
        #expect(forecast.hours.count == 2)
        #expect(forecast.hours[1].precipitationChance == 60)
        #expect(forecast.days.map(\.high) == [5.2, 7.0])
        #expect(forecast.days[0].sunrise == Date(timeIntervalSince1970: 1764656700))
        #expect(forecast.hours(from: Date(timeIntervalSince1970: 1764663000)).map(\.code) == [61])
    }

    @Test func namesConditions() {
        #expect(WeatherCondition.name(0) == "Clear")
        #expect(WeatherCondition.symbol(0, isDay: false) == "moon.stars.fill")
        #expect(WeatherCondition.symbol(95) == "cloud.bolt.rain.fill")
        #expect(!WeatherCondition.name(12345).isEmpty)
    }

    @Test func readsPlaces() throws {
        let json = """
        {"results":[{"name":"Bratislava","latitude":48.14,"longitude":17.1,"country":"Slovakia","admin1":"Bratislava Region",
                     "timezone":"Europe/Bratislava"},
                    {"name":"Monaco","latitude":43.73,"longitude":7.42,"country":"Monaco"}]}
        """
        let places = try PlaceSearch.decode(Data(json.utf8))
        #expect(places.map(\.name) == ["Bratislava", "Monaco"])
        #expect(places[0].region == "Bratislava Region, Slovakia")
        // A country isn't repeated as its own region.
        #expect(places[1].region == nil)
        #expect(try PlaceSearch.decode(Data("{}".utf8)).isEmpty)
    }

    @Test func findsTheTimeZonesCity() {
        #expect(PlaceSearch.timeZoneCity(TimeZone(identifier: "America/Los_Angeles")!) == "Los Angeles")
        #expect(PlaceSearch.timeZoneCity(utc) == nil)
    }
}

struct TimeWidgetTests {
    @Test func worldClocksCompareWithHere() {
        let winter = date(2026, 1, 15, 20)
        let london = TimeZone(identifier: "Europe/London")!
        #expect(WorldClocksWidget.offset(of: TimeZone(identifier: "Asia/Tokyo")!, from: london, at: winter) == "+9 h")
        #expect(WorldClocksWidget.offset(of: TimeZone(identifier: "Asia/Kolkata")!, from: london, at: winter) == "+5 h 30 min")
        #expect(WorldClocksWidget.offset(of: TimeZone(identifier: "America/New_York")!, from: london, at: winter) == "−5 h")
        #expect(WorldClocksWidget.offset(of: london, from: london, at: winter) == "Same time")
        #expect(WorldClocksWidget.day(in: TimeZone(identifier: "Asia/Tokyo")!, local: london, at: winter) == "Tomorrow")
        #expect(WorldClocksWidget.day(in: TimeZone(identifier: "Pacific/Honolulu")!, local: TimeZone(identifier: "Asia/Tokyo")!,
                                      at: date(2026, 1, 15, 20)) == "Yesterday")
        #expect(WorldClocksWidget.cityName("America/New_York") == "New York")
    }

    @Test func countsDownInDaysThenHours() {
        let now = date(2026, 12, 2, 10)
        let soon = CountdownWidget.Remaining(to: now.addingTimeInterval(2 * 86400 + 3 * 3600 + 4 * 60), from: now)
        #expect([soon.days, soon.hours, soon.minutes] == [2, 3, 4] && !soon.isPast)
        #expect(soon.summary == "2 days")
        #expect(CountdownWidget.Remaining(to: now.addingTimeInterval(5 * 3600 + 12 * 60), from: now).summary == "5 h 12 min")
        #expect(CountdownWidget.Remaining(to: now.addingTimeInterval(30), from: now).summary == "1 min")
        #expect(CountdownWidget.Remaining(to: now.addingTimeInterval(-3 * 86400 - 60), from: now).summary == "3 days ago")
        #expect(CountdownWidget.Remaining(to: now, from: now).summary == "Today")
    }

    @Test func nextNewYear() {
        #expect(CountdownWidget.nextNewYear(after: date(2026, 12, 2), calendar: utcCalendar()) == date(2027, 1, 1))
    }

    @Test func yearProgress() {
        let calendar = utcCalendar()
        // 2024 has 366 days; 2 July starts the 184th.
        #expect(abs(YearProgressWidget.progress(of: .year, at: date(2024, 7, 2), calendar: calendar) - 0.5) < 0.0001)
        #expect(abs(YearProgressWidget.progress(of: .day, at: date(2024, 7, 2, 6), calendar: calendar) - 0.25) < 0.0001)
        #expect(YearProgressWidget.daysLeft(at: date(2026, 12, 30, 15), calendar: calendar) == 1)
        #expect(YearProgressWidget.daysLeft(at: date(2026, 12, 31, 23), calendar: calendar) == 0)
    }

    @Test func focusTimerRunsPausesAndMovesOn() {
        let start = date(2026, 12, 2, 9)
        var session = FocusSession()
        #expect(session.isIdle)
        session.start(focus: 1500, rest: 300, at: start)
        #expect(session.remaining(at: start.addingTimeInterval(100)) == 1400)
        session.pause(at: start.addingTimeInterval(100))
        #expect(!session.isRunning && !session.isIdle)
        #expect(session.remaining(at: start.addingTimeInterval(1000)) == 1400)
        // Lengths picked while paused don't change the one under way.
        let resumed = start.addingTimeInterval(2000)
        session.start(focus: 600, rest: 60, at: resumed)
        #expect(session.endsAt == resumed.addingTimeInterval(1400))

        session.finishPhase(at: resumed.addingTimeInterval(1400), today: "2026-12-02")
        #expect(session.phase == .rest)
        #expect(session.completedToday == 1)
        #expect(session.remaining(at: resumed.addingTimeInterval(1400)) == 300)
        session.finishPhase(at: resumed.addingTimeInterval(1700), today: "2026-12-02")
        #expect(session.phase == .focus)
        #expect(session.isIdle)
        // A new day starts counting again.
        session.start(focus: 1500, rest: 300, at: date(2026, 12, 3, 9))
        session.finishPhase(at: date(2026, 12, 3, 10), today: "2026-12-03")
        #expect(session.completedToday == 1)
    }

    @Test func focusClock() {
        #expect(FocusTimerView.clock(1500) == "25:00")
        #expect(FocusTimerView.clock(59.2) == "01:00")
        #expect(FocusTimerView.clock(3905) == "1:05:05")
    }

    @Test func dayKeys() {
        #expect(DayKey.string(for: date(2026, 2, 3, 23, 59), calendar: utcCalendar()) == "2026-02-03")
    }
}

struct UpNextTests {
    @Test func saysWhenEventsStart() {
        let now = date(2026, 12, 2, 9)
        let calendar = utcCalendar()
        let event = { (start: Date) in CalendarEvent(id: "a", title: "Standup", start: start, end: start.addingTimeInterval(1800)) }
        #expect(CalendarEvent.countdown(to: event(now.addingTimeInterval(-60)), from: now, calendar: calendar) == "now")
        #expect(CalendarEvent.countdown(to: event(now.addingTimeInterval(12 * 60)), from: now, calendar: calendar) == "in 12 min")
        #expect(CalendarEvent.countdown(to: event(now.addingTimeInterval(125 * 60)), from: now, calendar: calendar) == "in 2 h 5 min")
        #expect(CalendarEvent.countdown(to: event(now.addingTimeInterval(3 * 3600)), from: now, calendar: calendar) == "in 3 h")
    }

    @Test func listsWhatsStillToCome() {
        let now = date(2026, 12, 2, 12)
        let over = CalendarEvent(id: "over", title: "", start: date(2026, 12, 2, 9), end: date(2026, 12, 2, 10))
        let allDay = CalendarEvent(id: "allDay", title: "", start: date(2026, 12, 2), end: date(2026, 12, 3), isAllDay: true)
        let now1 = CalendarEvent(id: "now", title: "", start: date(2026, 12, 2, 11), end: date(2026, 12, 2, 13))
        let later = CalendarEvent(id: "later", title: "", start: date(2026, 12, 2, 15), end: date(2026, 12, 2, 16))
        #expect(CalendarEvent.upcoming([later, over, allDay, now1], at: now, includingAllDay: true).map(\.id) == ["allDay", "now", "later"])
        #expect(CalendarEvent.upcoming([later, over, allDay, now1], at: now, includingAllDay: false).map(\.id) == ["now", "later"])
    }
}

extension UpNextTests {
    @Test func agendaTakesWhatFits() {
        let now = date(2026, 12, 2, 8)
        let calendar = utcCalendar()
        let event = { (day: Int, hour: Int) in
            CalendarEvent(id: "\(day)-\(hour)", title: "", start: date(2026, 12, day, hour), end: date(2026, 12, day, hour + 1))
        }
        let events = [event(2, 9), event(2, 11), event(3, 9), event(4, 9)]
        // Today's heading and two rows, then tomorrow's heading and a row.
        #expect(UpNextWidget.agendaCount(events, now: now, height: 100, row: 20, heading: 10, calendar: calendar) == 3)
        #expect(UpNextWidget.agendaCount(events, now: now, height: 1000, row: 20, heading: 10, calendar: calendar) == 4)
        #expect(UpNextWidget.agendaCount(events, now: now, height: 25, row: 20, heading: 10, calendar: calendar) == 0)
    }
}

struct RemindersTests {
    private let now = date(2026, 12, 2, 12)

    private func reminder(_ id: String, due: Date? = nil, hasTime: Bool = false, priority: Int = 0, list: String = "home",
                          created: Date? = nil) -> ReminderItem {
        ReminderItem(id: id, title: id, due: due, hasTime: hasTime, priority: priority, listID: list, created: created)
    }

    @Test func tellsWhenRemindersAreDue() {
        let calendar = utcCalendar()
        #expect(reminder("a", due: date(2026, 12, 2, 9), hasTime: true).dueDay(at: now, calendar: calendar) == .overdue)
        #expect(reminder("b", due: date(2026, 12, 2, 15), hasTime: true).dueDay(at: now, calendar: calendar) == .today)
        // Due on a day, not at a time: not overdue until the day is over.
        #expect(reminder("c", due: date(2026, 12, 2)).dueDay(at: date(2026, 12, 2, 23), calendar: calendar) == .today)
        #expect(reminder("d", due: date(2026, 12, 1)).dueDay(at: now, calendar: calendar) == .overdue)
        #expect(reminder("e", due: date(2026, 12, 3, 9), hasTime: true).dueDay(at: now, calendar: calendar) == .tomorrow)
        #expect(reminder("f", due: date(2026, 12, 9)).dueDay(at: now, calendar: calendar) == .later)
        #expect(reminder("g").dueDay(at: now, calendar: calendar) == .none)
    }

    @Test func saysWhenRemindersAreDue() throws {
        let calendar = utcCalendar()
        #expect(reminder("a", due: date(2026, 12, 2)).dueText(at: now, short: false, calendar: calendar) == "Today")
        #expect(reminder("b", due: date(2026, 12, 3)).dueText(at: now, short: true, calendar: calendar) == "Tomorrow")
        #expect(reminder("c", due: date(2026, 12, 1)).dueText(at: now, short: false, calendar: calendar) == "Yesterday")
        #expect(reminder("d").dueText(at: now, short: false, calendar: calendar) == nil)
        // Further back, a date rather than a weekday, which could be next week's.
        let lastWeek = try #require(reminder("h", due: date(2026, 11, 28)).dueText(at: now, short: true, calendar: calendar))
        #expect(lastWeek.contains("28"))
        // A time today is just the time in a short row; other days leave it off there and add it in full.
        let todayAt = try #require(reminder("e", due: date(2026, 12, 2, 15), hasTime: true).dueText(at: now, short: true, calendar: calendar))
        #expect(!todayAt.contains("Today"))
        #expect(reminder("f", due: date(2026, 12, 3, 9), hasTime: true).dueText(at: now, short: true, calendar: calendar) == "Tomorrow")
        let tomorrowAt = try #require(reminder("g", due: date(2026, 12, 3, 9), hasTime: true).dueText(at: now, short: false, calendar: calendar))
        #expect(tomorrowAt.hasPrefix("Tomorrow at "))
    }

    @Test func marksPriorityAsRemindersDoes() {
        #expect(reminder("a", priority: 1).priorityMarks == "!!!")
        #expect(reminder("b", priority: 5).priorityMarks == "!!")
        #expect(reminder("c", priority: 9).priorityMarks == "!")
        #expect(reminder("d").priorityMarks == nil)
    }

    @Test func listsTheMostPressingFirst() {
        let calendar = utcCalendar()
        let reminders = [
            reminder("someday", created: date(2026, 11, 2)),
            reminder("nextWeek", due: date(2026, 12, 9)),
            reminder("lateToday", due: date(2026, 12, 2, 18), hasTime: true),
            reminder("overdue", due: date(2026, 11, 30)),
            reminder("important", due: date(2026, 12, 2, 18), hasTime: true, priority: 1),
            reminder("older", created: date(2026, 11, 1)),
            reminder("work", due: date(2026, 12, 2), list: "work"),
        ]
        let all = RemindersWidget.shown(reminders, scope: .all, listID: nil, at: now, calendar: calendar).map(\.id)
        #expect(all == ["overdue", "work", "important", "lateToday", "nextWeek", "older", "someday"])
        let today = RemindersWidget.shown(reminders, scope: .today, listID: nil, at: now, calendar: calendar).map(\.id)
        #expect(today == ["overdue", "work", "important", "lateToday"])
        let scheduled = RemindersWidget.shown(reminders, scope: .scheduled, listID: "home", at: now, calendar: calendar).map(\.id)
        #expect(scheduled == ["overdue", "important", "lateToday", "nextWeek"])
    }

    @Test func fitsWhatTheWidgetHasRoomFor() {
        let rows: [(height: CGFloat, section: Int)] = [(20, 0), (20, 0), (20, 1), (20, 2)]
        // Without headings: three rows and two gaps.
        #expect(RemindersWidget.fittingCount(rows, in: 68, heading: 0, spacing: 4) == 3)
        #expect(RemindersWidget.fittingCount(rows, in: 67, heading: 0, spacing: 4) == 2)
        // With them: a heading, two rows, a heading and a row.
        #expect(RemindersWidget.fittingCount(rows, in: 100, heading: 10, spacing: 4) == 3)
        #expect(RemindersWidget.fittingCount(rows, in: 1000, heading: 10, spacing: 4) == 4)
        #expect(RemindersWidget.fittingCount(rows, in: 10, heading: 10, spacing: 4) == 0)
    }

    @MainActor @Test func tickingAgainTakesItBack() {
        let state = RemindersState(reminders: [reminder("milk")], lists: [])
        state.toggleCompletion(of: "milk")
        #expect(state.completing == ["milk"])
        state.toggleCompletion(of: "milk")
        #expect(state.completing.isEmpty)
    }
}

struct AstronomyTests {
    private func expectClose(_ actual: Date?, _ expected: Date, within minutes: Double = 4, _ comment: Comment? = nil) {
        guard let actual else {
            Issue.record("No time")
            return
        }
        #expect(abs(actual.timeIntervalSince(expected)) < minutes * 60, comment)
    }

    @Test func sunriseAndSunsetInLondon() {
        let london = TimeZone(identifier: "Europe/London")!
        let summer = Astronomy.sunTimes(on: date(2024, 6, 21, 12, in: london), latitude: 51.5074, longitude: -0.1278, timeZone: london)
        expectClose(summer.sunrise, date(2024, 6, 21, 4, 43, in: london))
        expectClose(summer.sunset, date(2024, 6, 21, 21, 21, in: london))
        let winter = Astronomy.sunTimes(on: date(2024, 12, 21, 12, in: london), latitude: 51.5074, longitude: -0.1278, timeZone: london)
        expectClose(winter.sunrise, date(2024, 12, 21, 8, 4, in: london))
        expectClose(winter.sunset, date(2024, 12, 21, 15, 53, in: london))
    }

    @Test func polarDayAndNight() {
        let summer = Astronomy.sunTimes(on: date(2024, 6, 21, 12), latitude: 69.65, longitude: 18.96)
        #expect(summer.sunrise == nil && summer.isPolarDay)
        let winter = Astronomy.sunTimes(on: date(2024, 12, 21, 12), latitude: 69.65, longitude: 18.96)
        #expect(winter.sunrise == nil && !winter.isPolarDay)
    }

    @Test func moonPhases() {
        // Full moon on 25 January 2024 at 17:54 UTC; new moon on 1 December 2024 at 06:21 UTC.
        let full = Astronomy.moonPhase(at: date(2024, 1, 25, 17, 54))
        #expect(abs(full - 0.5) < 0.02)
        #expect(Astronomy.phaseName(full) == "Full Moon")
        #expect(Astronomy.illumination(phase: full) > 0.99)
        let new = Astronomy.moonPhase(at: date(2024, 12, 1, 6, 21))
        #expect(min(new, 1 - new) < 0.02)
        #expect(Astronomy.phaseSymbol(new) == "moonphase.new.moon")
        // The next full moon after that new one is about two weeks later (15 December 2024, 09:02 UTC).
        let nextFull = Astronomy.next(0.5, after: date(2024, 12, 1, 6, 21))
        #expect(abs(nextFull.timeIntervalSince(date(2024, 12, 15, 9, 2))) < 86400)
    }
}

struct PersonalWidgetTests {
    @Test func quoteChangesDaily() {
        let calendar = utcCalendar()
        let today = QuoteWidget.quote(on: date(2026, 12, 2, 8), calendar: calendar)
        #expect(QuoteWidget.quote(on: date(2026, 12, 2, 22), calendar: calendar) == today)
        #expect(QuoteWidget.quote(on: date(2026, 12, 3, 8), calendar: calendar) != today)
        #expect(Set(QuoteWidget.quotes).count == QuoteWidget.quotes.count)
    }

    @Test func habitStreaks() {
        let calendar = utcCalendar()
        let now = date(2026, 12, 2, 18)
        let key = { (day: Int) in DayKey.string(for: date(2026, 12, day), calendar: calendar) }
        #expect(HabitStore.streak(days: [key(2), key(1)], at: now, calendar: calendar) == 2)
        // Not done yet today: yesterday's streak still counts.
        #expect(HabitStore.streak(days: [key(1)], at: now, calendar: calendar) == 1)
        // A missed day ends it.
        #expect(HabitStore.streak(days: [key(2), DayKey.string(for: date(2026, 11, 30), calendar: calendar)], at: now, calendar: calendar) == 1)
        #expect(HabitStore.streak(days: [], at: now, calendar: calendar) == 0)
    }

    @Test @MainActor func habitsToggle() {
        let habit = UUID()
        let store = HabitStore(done: [:])
        let now = Date.now
        store.toggle(habit, on: now)
        #expect(store.isDone(habit, on: now))
        #expect(store.streak(habit, at: now) == 1)
        store.toggle(habit, on: now)
        #expect(!store.isDone(habit, on: now))
    }

    @Test func photosChangeEveryInterval() {
        let start = Date(timeIntervalSince1970: 3000)
        #expect(PhotoFrameWidget.index(at: start, count: 4, interval: 300, shuffles: false) == 2)
        #expect(PhotoFrameWidget.index(at: start.addingTimeInterval(299), count: 4, interval: 300, shuffles: false) == 2)
        #expect(PhotoFrameWidget.index(at: start.addingTimeInterval(300), count: 4, interval: 300, shuffles: false) == 3)
        #expect(PhotoFrameWidget.index(at: start, count: 0, interval: 300, shuffles: true) == 0)
        let shuffled = (0..<50).map { PhotoFrameWidget.index(at: start.addingTimeInterval(Double($0) * 300), count: 7, interval: 300, shuffles: true) }
        #expect(shuffled.allSatisfy { (0..<7).contains($0) })
        #expect(Set(shuffled).count > 3)
    }

    @Test func shortcutsFit() {
        #expect(ShortcutsWidget.grid(size: .small, variant: "grid") == (4, 2))
        #expect(ShortcutsWidget.grid(size: .medium, variant: "list") == (6, 2))
        #expect(ShortcutsWidget.grid(size: .large, variant: "grid") == (16, 4))
    }

    @Test func lyricsWindowFollowsTheLine() {
        #expect(LyricsWidget.window(around: nil, count: 4, lines: 10) == 0..<4)
        #expect(LyricsWidget.window(around: 5, count: 4, lines: 10) == 4..<8)
        #expect(LyricsWidget.window(around: 9, count: 4, lines: 10) == 6..<10)
        #expect(LyricsWidget.window(around: 1, count: 4, lines: 2) == 0..<2)
        #expect(LyricsWidget.window(around: nil, count: 4, lines: 0).isEmpty)
    }
}

struct MacWidgetTests {
    static let bluetooth = """
    {"SPBluetoothDataType":[{"controller_properties":{"controller_state":"attrib_on"},
      "device_connected":[
        {"AirPods Pro":{"device_address":"AA:BB:CC:DD:EE:01","device_batteryLevelCase":"40%","device_batteryLevelLeft":"80%",
                        "device_batteryLevelRight":"75%","device_minorType":"Headphones"}},
        {"Magic Keyboard":{"device_address":"AA:BB:CC:DD:EE:02","device_batteryLevelMain":"55%","device_minorType":"Keyboard"}},
        {"Speaker":{"device_address":"AA:BB:CC:DD:EE:03","device_minorType":"Speaker"}}],
      "device_not_connected":[{"Old Mouse":{"device_address":"AA:BB:CC:DD:EE:04","device_batteryLevelMain":"10%"}}]}]}
    """

    @Test func readsConnectedBluetoothBatteries() {
        let devices = DeviceBatteryReader.bluetoothDevices(from: Data(Self.bluetooth.utf8))
        #expect(devices.map(\.name) == ["AirPods Pro", "Magic Keyboard"])
        let airPods = devices[0]
        #expect(airPods.kind == .headphones)
        // The lower bud, whatever the case has.
        #expect(airPods.percent == 75)
        #expect(airPods.parts.map(\.name) == ["Left", "Right", "Case"])
        #expect(devices[1].kind == .keyboard)
        #expect(devices[1].percent == 55)
        #expect(devices[1].parts.isEmpty)
        #expect(DeviceBatteryReader.bluetoothDevices(from: Data("[]".utf8)).isEmpty)
    }

    @Test func listsEachDeviceOnce() {
        let bluetooth = DeviceBatteryReader.bluetoothDevices(from: Data(Self.bluetooth.utf8))
        let keyboard = DeviceBattery(id: DeviceBatteryReader.normalizedAddress("aa-bb-cc-dd-ee-02"), name: "Magic Keyboard",
                                     kind: .keyboard, percent: 56, isCharging: true)
        let merged = DeviceBatteryReader.merge(accessories: [keyboard], bluetooth: bluetooth)
        #expect(merged.map(\.id) == ["aa:bb:cc:dd:ee:02", "aa:bb:cc:dd:ee:01"])
        #expect(merged[0].isCharging)
    }

    @Test func readsPercentages() {
        #expect(DeviceBatteryReader.percent("85%") == 85)
        #expect(DeviceBatteryReader.percent("100 %") == 100)
        #expect(DeviceBatteryReader.percent("n/a") == nil)
    }

    @Test func groupsHelpersWithTheirApp() {
        #expect(ProcessSampler.appPath(forExecutable: "/Applications/Safari.app/Contents/MacOS/Safari") == "/Applications/Safari.app")
        #expect(ProcessSampler.appPath(forExecutable:
            "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Helpers/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper")
            == "/Applications/Google Chrome.app")
        #expect(ProcessSampler.appPath(forExecutable: "/usr/libexec/trustd") == nil)
    }

    @Test func topAppsSortByWhatsPicked() {
        let apps = [AppUsage(id: "/a.app", name: "A", cpu: 0.9, memory: 100), AppUsage(id: "/b.app", name: "B", cpu: 0.1, memory: 900)]
        #expect(TopAppsWidget.top(apps, byMemory: false, count: 1).map(\.name) == ["A"])
        #expect(TopAppsWidget.top(apps, byMemory: true, count: 2).map(\.name) == ["B", "A"])
    }

    @Test func readsThisMacsApps() {
        var sampler = ProcessSampler()
        // The first sample has nothing to compare CPU time with.
        #expect(sampler.sample().allSatisfy { $0.cpu == 0 })
        #expect(sampler.sample().allSatisfy { $0.cpu >= 0 && $0.id.hasSuffix(".app") })
    }
}
