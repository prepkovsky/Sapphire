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
        #expect(ids.sorted() == ["battery", "clock", "date", "nowPlaying"])
        for kind in WidgetCatalog.all {
            #expect(!kind.sizes.isEmpty)
            #expect(kind.defaultSize == kind.sizes[0])
        }
    }

    @Test func findsKindsByID() {
        #expect(WidgetCatalog.kind("clock")?.displayName == "Clock")
        #expect(WidgetCatalog.kind("weather") == nil)
    }

    @Test func storesDefaultOptions() {
        #expect(WidgetCatalog.kind("clock")?.defaultOptions == .object(["showsSeconds": .bool(false)]))
    }

    @Test func nowPlayingOptionsLoadWhenOlderOrNewer() throws {
        #expect(try JSONValue.emptyObject.decode(NowPlayingWidget.Options.self) == .init(showsLyrics: false))
        #expect(try JSONValue.object(["showsLyrics": .bool(true), "fromTheFuture": .number(1)])
            .decode(NowPlayingWidget.Options.self) == .init(showsLyrics: true))
        #expect(try JSONValue(encoding: NowPlayingWidget.Options(showsLyrics: true, hidesWhenEmpty: true))
            == .object(["showsLyrics": .bool(true), "hidesWhenEmpty": .bool(true)]))
        #expect(try JSONValue.object(["hidesWhenEmpty": .bool(true)]).decode(NowPlayingWidget.Options.self)
            == .init(showsLyrics: false, hidesWhenEmpty: true))
    }

    @Test func hidesOnlyOnTheLockScreen() throws {
        let kind = try #require(WidgetCatalog.kind("nowPlaying"))
        var widget = WidgetInstance(kind: "nowPlaying", size: .medium, position: GridPosition(column: 0, row: 0))
        #expect(kind.privacy(for: widget, on: .lockScreen) == .full)
        widget.privacy = .redacted
        #expect(kind.privacy(for: widget, on: .lockScreen) == .redacted)
        #expect(kind.privacy(for: widget, on: .desktop) == .full)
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
