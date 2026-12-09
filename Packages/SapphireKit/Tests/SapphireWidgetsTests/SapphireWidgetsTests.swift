import Foundation
import IOKit.ps
import SapphireCore
import SwiftUI
import Testing
@testable import SapphireWidgets

struct WidgetCatalogTests {
    @Test func kindsAreUniqueAndComplete() {
        let ids = WidgetCatalog.all.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(ids.sorted() == ["battery", "clock", "countdown", "date", "deviceBatteries", "focusTimer", "habits", "lyrics", "note",
                                 "nowPlaying", "photos", "quote", "reminders", "shortcuts", "sunMoon", "system", "topApps", "upNext", "weather",
                                 "worldClocks", "yearProgress"])
        for kind in WidgetCatalog.all {
            #expect(!kind.sizes.isEmpty)
            #expect(kind.defaultSize == kind.sizes[0])
        }
    }

    @Test func findsKindsByID() {
        #expect(WidgetCatalog.kind("clock")?.displayName == "Clock")
        #expect(WidgetCatalog.kind("weather")?.displayName == "Weather")
        #expect(WidgetCatalog.kind("fromTheFuture") == nil)
    }

    /// Only these grey the rest themselves when their cover keeps its colour; any other widget is greyed whole.
    @Test func onlyMusicWidgetsShowArtwork() {
        #expect(WidgetCatalog.all.filter(\.showsArtwork).map(\.id).sorted() == ["lyrics", "nowPlaying"])
    }

    @Test func storesDefaultOptions() {
        #expect(WidgetCatalog.kind("clock")?.defaultOptions == .object(["showsSeconds": .bool(false)]))
    }

    @Test func nowPlayingOptionsLoadWhenOlderOrNewer() throws {
        #expect(try JSONValue.emptyObject.decode(NowPlayingWidget.Options.self) == .init(showsLyrics: false))
        #expect(try JSONValue.object(["showsLyrics": .bool(true), "fromTheFuture": .number(1)])
            .decode(NowPlayingWidget.Options.self) == .init(showsLyrics: true))
        #expect(try JSONValue(encoding: NowPlayingWidget.Options(showsLyrics: true, hidesWhenEmpty: true, showsPlayingBars: false))
            == .object(["showsLyrics": .bool(true), "hidesWhenEmpty": .bool(true), "showsPlayingBars": .bool(false)]))
        // Widgets saved before the bars existed get them.
        #expect(try JSONValue.emptyObject.decode(NowPlayingWidget.Options.self).showsPlayingBars)
        #expect(try JSONValue.object(["hidesWhenEmpty": .bool(true)]).decode(NowPlayingWidget.Options.self)
            == .init(showsLyrics: false, hidesWhenEmpty: true))
    }

    @Test func hidesOnlyOnTheLockScreen() throws {
        let kind = try #require(WidgetCatalog.kind("nowPlaying"))
        var widget = WidgetInstance(kind: "nowPlaying", size: .medium, center: RelativePoint(x: 0.5, y: 0.5))
        #expect(kind.privacy(for: widget, on: .lockScreen) == .full)
        widget.privacy = .redacted
        #expect(kind.privacy(for: widget, on: .lockScreen) == .redacted)
        #expect(kind.privacy(for: widget, on: .desktop) == .full)
    }
}

struct WidgetVariantTests {
    @Test func everySizeOffersDistinctLayouts() {
        for kind in WidgetCatalog.all {
            for size in kind.sizes {
                let ids = kind.variants(for: size).map(\.id)
                #expect(Set(ids).count == ids.count, "\(kind.id) \(size)")
                #expect(ids.count >= 2, "\(kind.id) \(size) should offer a choice")
            }
        }
    }

    @Test func drawsThePickedLayoutOrTheFirst() throws {
        let kind = try #require(WidgetCatalog.kind("nowPlaying"))
        var widget = WidgetInstance(kind: "nowPlaying", size: .small, center: RelativePoint(x: 0.5, y: 0.5))
        #expect(kind.variant(of: widget) == "classic")
        widget.variants[.small] = "artwork"
        #expect(kind.variant(of: widget) == "artwork")
        // A medium widget doesn't offer the small one's layout, nor one a newer version added.
        widget.size = .medium
        widget.variants[.medium] = "artwork"
        #expect(kind.variant(of: widget) == "classic")
        widget.variants[.medium] = "fromTheFuture"
        #expect(kind.variant(of: widget) == "classic")
    }

    @Test func lyricsNeedRoom() {
        #expect(NowPlayingWidget.hasRoomForLyrics(size: .medium, variant: "classic"))
        #expect(NowPlayingWidget.hasRoomForLyrics(size: .large, variant: "cover"))
        #expect(!NowPlayingWidget.hasRoomForLyrics(size: .medium, variant: "minimal"))
        #expect(!NowPlayingWidget.hasRoomForLyrics(size: .small, variant: "classic"))
    }
}

struct ProgressBarTests {
    @Test func turnsWhereItsDraggedIntoAPosition() {
        #expect(ProgressBar.fraction(of: 50, in: 200) == 0.25)
        #expect(ProgressBar.fraction(of: -10, in: 200) == 0)
        #expect(ProgressBar.fraction(of: 260, in: 200) == 1)
        #expect(ProgressBar.fraction(of: 10, in: 0) == 0)
    }

    @Test func redrawsOnlyWhilePlaying() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        #expect(Array(PlaybackSchedule(isRunning: true).entries(from: start, mode: .normal).prefix(3))
            == [start, start.addingTimeInterval(1), start.addingTimeInterval(2)])
        #expect(Array(PlaybackSchedule(isRunning: false).entries(from: start, mode: .normal).prefix(3)) == [start])
    }
}

struct CalendarDaysTests {
    private func calendar(firstWeekday: Int) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Bratislava")!
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    @Test func laysOutAMonthFromTheFirstWeekday() throws {
        // 1 December 2026 is a Tuesday.
        let monday = calendar(firstWeekday: 2)
        let date = try #require(monday.date(from: DateComponents(year: 2026, month: 12, day: 15)))
        let weeks = CalendarDays.weeks(of: date, calendar: monday)
        #expect(weeks.count == 5)
        #expect(weeks.allSatisfy { $0.count == 7 })
        #expect(weeks[0] == [nil, 1, 2, 3, 4, 5, 6])
        #expect(weeks[4] == [28, 29, 30, 31, nil, nil, nil])
        let sunday = calendar(firstWeekday: 1)
        #expect(CalendarDays.weeks(of: date, calendar: sunday)[0] == [nil, nil, 1, 2, 3, 4, 5])
    }

    @Test func findsTheWeekAndItsLetters() throws {
        let monday = calendar(firstWeekday: 2)
        let date = try #require(monday.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 10)))
        let days = CalendarDays.week(of: date, calendar: monday).map { monday.component(.day, from: $0) }
        #expect(days == [30, 1, 2, 3, 4, 5, 6])
        #expect(CalendarDays.weekdaySymbols(monday).count == 7)
        #expect(CalendarDays.weekdaySymbols(monday).first == monday.veryShortStandaloneWeekdaySymbols[1])
    }
}

struct BatteryReadingTests {
    private func description(current: Int = 50, charging: Bool = false, state: String = kIOPSBatteryPowerValue,
                             toEmpty: Int = 200, toFull: Int = -1) -> [String: Any] {
        [kIOPSTypeKey: kIOPSInternalBatteryType, kIOPSCurrentCapacityKey: current, kIOPSMaxCapacityKey: 100,
         kIOPSIsChargingKey: charging, kIOPSPowerSourceStateKey: state,
         kIOPSTimeToEmptyKey: toEmpty, kIOPSTimeToFullChargeKey: toFull]
    }

    @Test func readsTheInternalBattery() {
        #expect(BatteryReading.reading(from: description()) ==
            BatteryReading(percent: 50, isCharging: false, isOnPower: false, minutesRemaining: 200))
    }

    @Test func countsDownToFullWhileCharging() {
        let reading = BatteryReading.reading(from: description(charging: true, state: kIOPSACPowerValue, toEmpty: -1, toFull: 45))
        #expect(reading == BatteryReading(percent: 50, isCharging: true, isOnPower: true, minutesRemaining: 45))
    }

    @Test func leavesTheEstimateOutWhileMacOSIsCalculating() {
        #expect(BatteryReading.reading(from: description(toEmpty: -1))?.minutesRemaining == nil)
    }

    @Test func ignoresOtherPowerSources() {
        var ups = description()
        ups[kIOPSTypeKey] = kIOPSUPSType
        #expect(BatteryReading.reading(from: ups) == nil)
    }

    @Test func keepsThePercentInRange() {
        #expect(BatteryReading.reading(from: description(current: 104))?.percent == 100)
    }
}

struct MidnightScheduleTests {
    @Test func startsNowThenStepsToEachMidnight() throws {
        let calendar = Calendar.current
        let start = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 15, minute: 30)))
        let entries = Array(MidnightSchedule().entries(from: start, mode: .normal).prefix(3))
        #expect(entries[0] == start)
        #expect(entries[1] == calendar.date(from: DateComponents(year: 2026, month: 12, day: 2)))
        #expect(entries[2] == calendar.date(from: DateComponents(year: 2026, month: 12, day: 3)))
    }
}

struct WidgetCatalogColorTests {
    /// Each category's widgets have colours of their own, so they're told apart at a glance in the library.
    @Test func widgetsInACategoryHaveDifferentColours() {
        for category in WidgetCategory.allCases {
            let kinds = WidgetCatalog.all.filter { $0.category == category }
            #expect(Set(kinds.map(\.color)).count == kinds.count, "\(category)")
            #expect(Set(kinds.map(\.symbol)).count == kinds.count, "\(category)")
        }
    }
}
