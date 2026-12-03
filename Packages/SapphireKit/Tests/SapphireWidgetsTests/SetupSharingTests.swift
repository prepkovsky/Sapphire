import Foundation
import Testing
@testable import SapphireCore
@testable import SapphireWidgets

struct SetupSharingTests {
    private let place = GeoLocation(name: "Bratislava", latitude: 48.15, longitude: 17.11)

    private func widget<Widget: SapphireWidget>(_ type: Widget.Type, _ options: Widget.Options, x: Double = 0.5,
                                                privacy: PrivacyLevel? = nil) throws -> WidgetInstance {
        WidgetInstance(kind: Widget.kind, size: Widget.sizes[0], center: RelativePoint(x: x, y: 0.5),
                       options: try JSONValue(encoding: options), privacy: privacy)
    }

    private func options<Widget: SapphireWidget>(of type: Widget.Type, in layout: SurfaceLayout) throws -> Widget.Options {
        let widget = try #require(layout.widgets.first { $0.kind == Widget.kind })
        return try widget.options.decode(Widget.Options.self)
    }

    @Test func leavesWhatsPersonalAtHome() throws {
        let birthday = Date(timeIntervalSince1970: 1_900_000_000)
        let layout = SurfaceLayout(widgets: [
            try widget(WeatherWidget.self, .init(location: place, unit: .celsius)),
            try widget(SunMoonWidget.self, .init(location: place)),
            try widget(RemindersWidget.self, .init(scope: .today, listID: "list-1")),
            try widget(PhotoFrameWidget.self, .init(album: UUID(), interval: 60, shuffles: true)),
            try widget(NoteWidget.self, .init(text: "Call Mum", color: .blue)),
            try widget(HabitsWidget.self, .init(habits: [Habit(name: "Run", symbol: "figure.run", color: .orange)])),
            try widget(ShortcutsWidget.self, .init(items: [ShortcutItem(name: "Text Mum")])),
            try widget(CountdownWidget.self, .init(title: "Mum's birthday", date: birthday, symbol: "gift.fill", color: .blue)),
        ])
        let shared = SetupSharing.shared(layout, on: .desktop)
        #expect(shared.leftOut == 0)

        let weather = try options(of: WeatherWidget.self, in: shared.layout)
        #expect(weather.location == nil)
        #expect(weather.unit == .celsius)
        #expect(try options(of: SunMoonWidget.self, in: shared.layout).location == nil)
        let reminders = try options(of: RemindersWidget.self, in: shared.layout)
        #expect(reminders.listID == nil)
        #expect(reminders.scope == .today)
        let photos = try options(of: PhotoFrameWidget.self, in: shared.layout)
        #expect(photos.album == nil)
        #expect(photos.interval == 60)
        let note = try options(of: NoteWidget.self, in: shared.layout)
        #expect(note.text == NoteWidget.Options().text)
        #expect(note.color == .blue)
        #expect(try options(of: HabitsWidget.self, in: shared.layout).habits.map(\.name) == HabitsWidget.starterHabits.map(\.name))
        #expect(try options(of: ShortcutsWidget.self, in: shared.layout).items.isEmpty)
        let countdown = try options(of: CountdownWidget.self, in: shared.layout)
        #expect(countdown.title == CountdownWidget.Options().title)
        #expect(countdown.date != birthday)
        #expect(countdown.color == .blue)
    }

    @Test func givesBackPrivacyAndNewIDs() throws {
        let clock = try widget(ClockWidget.self, .init(), privacy: .full)
        let shared = SetupSharing.shared(SurfaceLayout(widgets: [clock], theme: Theme(cornerRadius: 30)), on: .lockScreen).layout
        let copy = try #require(shared.widgets.first)
        #expect(copy.privacy == nil)
        #expect(copy.id != clock.id)
        #expect(copy.center == clock.center)
        #expect(shared.theme.cornerRadius == 30)
    }

    @Test func leavesOutWhatThisVersionCantPutThere() throws {
        let layout = SurfaceLayout(widgets: [
            WidgetInstance(kind: "somethingNew", size: .small, center: RelativePoint(x: 0.2, y: 0.5)),
            try widget(ShortcutsWidget.self, .init(), x: 0.4),
            try widget(ClockWidget.self, .init(), x: 0.6),
        ])
        let onLockScreen = SetupSharing.shared(layout, on: .lockScreen)
        #expect(onLockScreen.leftOut == 2)
        #expect(onLockScreen.layout.widgets.map(\.kind) == [ClockWidget.kind])
        #expect(SetupSharing.shared(layout, on: .desktop).leftOut == 1)
    }

    @Test func namesWhatWouldGoOnline() throws {
        let quiet = Setup(name: "Quiet", layouts: [.lockScreen: SurfaceLayout(widgets: [
            try widget(NowPlayingWidget.self, .init(showsLyrics: false)),
        ])])
        #expect(SetupSharing.onlineServices(in: quiet).isEmpty)

        let busy = Setup(name: "Busy", layouts: [
            .lockScreen: SurfaceLayout(widgets: [try widget(WeatherWidget.self, .init())]),
            .desktop: SurfaceLayout(widgets: [try widget(NowPlayingWidget.self, .init(showsLyrics: true))]),
        ])
        #expect(SetupSharing.onlineServices(in: busy) == [.lyrics, .forecasts])
    }

    @Test func turnsOffWhatIsntAllowed() throws {
        let setup = Setup(name: "Busy", layouts: [.desktop: SurfaceLayout(widgets: [
            try widget(NowPlayingWidget.self, .init(showsLyrics: true), x: 0.2),
            try widget(LyricsWidget.self, .init(), x: 0.4),
            try widget(WeatherWidget.self, .init(), x: 0.6),
            try widget(ClockWidget.self, .init(), x: 0.8),
        ])])

        let offline = try #require(SetupSharing.limited(setup, to: []).layouts[.desktop])
        #expect(offline.widgets.map(\.kind) == [NowPlayingWidget.kind, ClockWidget.kind])
        #expect(try options(of: NowPlayingWidget.self, in: offline).showsLyrics == false)

        let lyricsOnly = try #require(SetupSharing.limited(setup, to: [.lyrics]).layouts[.desktop])
        #expect(lyricsOnly.widgets.map(\.kind) == [NowPlayingWidget.kind, LyricsWidget.kind, ClockWidget.kind])
        #expect(try options(of: NowPlayingWidget.self, in: lyricsOnly).showsLyrics)
        #expect(SetupSharing.onlineServices(in: SetupSharing.limited(setup, to: [])).isEmpty)
    }

    @Test func sharingTwiceChangesNothingMore() {
        for kind in WidgetCatalog.all {
            let once = kind.sharedOptions(kind.defaultOptions)
            #expect(kind.sharedOptions(once) == once, "\(kind.id)")
        }
    }

    @Test func onlyLyricsAndWeatherGoOnlineAsTheyCome() {
        let online = WidgetCatalog.all.filter { $0.onlineService(for: $0.defaultOptions) != nil }.map(\.id)
        #expect(Set(online) == [LyricsWidget.kind, WeatherWidget.kind])
    }

    @Test func comesBackFromAFileTheSame() throws {
        var document = LayoutDocument(lockScreen: SurfaceLayout(), desktop: SurfaceLayout())
        document.desktop = SurfaceLayout(widgets: [try widget(NoteWidget.self, .init(text: "Private", color: .blue))], theme: Theme(font: .serif))
        let setup = SetupSharing.setup(named: "Desk", from: document)
        let read = SetupSharing.received(try SetupFile.decode(SetupFile.encode(setup)))
        #expect(read.leftOut == 0)
        #expect(read.setup.layouts[.desktop]?.theme.font == .serif)
        #expect(read.setup.layouts[.desktop]?.widgets.map(\.kind) == [NoteWidget.kind])
        #expect(!String(decoding: try SetupFile.encode(setup), as: UTF8.self).contains("Private"))
    }
}
