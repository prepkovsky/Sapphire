import CoreGraphics
import Foundation
import SapphireCore
import SwiftUI

/// A setup Sapphire comes with, to start from, as listed in the editor.
public struct BuiltInSetup: Identifiable, Sendable {
    public let setup: Setup
    public let summary: String
    public let symbol: String
    public let color: Color

    public var id: String { setup.name }
}

extension BuiltInSetup {
    /// Laid out on a 14-inch MacBook's screen, like `DefaultLayouts`: other screens scale where widgets go, not
    /// their size. Each uses a built-in theme, in a font of its own, and nothing of anyone's.
    public static let all: [BuiltInSetup] = [
        BuiltInSetup(
            setup: Setup(name: "Everyday", layouts: [
                .lockScreen: SurfaceLayout(widgets: [
                    place(NowPlayingWidget.self, .large, Lock.left, Lock.top),
                    place(UpNextWidget.self, .medium, Lock.right, Lock.top),
                    place(WeatherWidget.self, .small, Lock.right, Lock.bottom),
                    place(BatteryWidget.self, .small, Lock.rightInner, Lock.bottom),
                ], theme: theme("Wallpaper")),
                .desktop: SurfaceLayout(widgets: [
                    place(ClockWidget.self, .medium, Desk.column(0), Desk.row(0)),
                    place(DateWidget.self, .small, Desk.column(2), Desk.row(0)),
                    place(NowPlayingWidget.self, .medium, Desk.column(0), Desk.row(1)),
                    place(WeatherWidget.self, .small, Desk.column(2), Desk.row(1)),
                    place(UpNextWidget.self, .large, Desk.fromRight(1), Desk.row(0)),
                    place(RemindersWidget.self, .medium, Desk.fromRight(1), Desk.row(2)),
                ], theme: theme("Wallpaper")),
            ]),
            summary: "What's playing, what's next and the weather, tinted by your wallpaper.",
            symbol: "sun.horizon.fill", color: .orange),

        BuiltInSetup(
            setup: Setup(name: "Listening", layouts: [
                .lockScreen: SurfaceLayout(widgets: [
                    place(NowPlayingWidget.self, .large, Lock.left, Lock.top, variant: "cover"),
                    place(LyricsWidget.self, .large, Lock.right, Lock.top),
                ], theme: theme("Album", font: .rounded)),
                .desktop: SurfaceLayout(widgets: [
                    place(NowPlayingWidget.self, .large, Desk.column(0), Desk.row(0), variant: "centered"),
                    place(LyricsWidget.self, .large, Desk.column(2), Desk.row(0)),
                    place(ClockWidget.self, .small, Desk.column(0), Desk.row(2)),
                    place(DateWidget.self, .small, Desk.column(1), Desk.row(2)),
                ], theme: theme("Album", font: .rounded)),
            ]),
            summary: "Music first: the song and its words, on glass coloured by the cover.",
            symbol: "music.note", color: .pink),

        BuiltInSetup(
            setup: Setup(name: "Focus", layouts: [
                .lockScreen: SurfaceLayout(widgets: [
                    place(UpNextWidget.self, .medium, Lock.left, Lock.top),
                    place(FocusTimerWidget.self, .small, Lock.left, Lock.bottom),
                    place(BatteryWidget.self, .small, Lock.leftInner, Lock.bottom),
                    place(RemindersWidget.self, .medium, Lock.right, Lock.top),
                ], theme: theme("Midnight")),
                .desktop: SurfaceLayout(widgets: [
                    place(FocusTimerWidget.self, .medium, Desk.column(0), Desk.row(0)),
                    place(UpNextWidget.self, .large, Desk.column(0), Desk.row(1)),
                    place(RemindersWidget.self, .large, Desk.fromRight(1), Desk.row(0)),
                    place(SystemStatsWidget.self, .medium, Desk.fromRight(1), Desk.row(2)),
                ], theme: theme("Midnight")),
            ]),
            summary: "A calm, dark desk for work: your next event, a timer and your to-dos.",
            symbol: "scope", color: .indigo),

        BuiltInSetup(
            setup: Setup(name: "Quiet", layouts: [
                .lockScreen: SurfaceLayout(widgets: [
                    place(NowPlayingWidget.self, .medium, Lock.left, Lock.middle, variant: "minimal"),
                ], theme: theme("Clear", font: .serif)),
                .desktop: SurfaceLayout(widgets: [
                    place(ClockWidget.self, .small, Desk.column(0), Desk.row(0), variant: "analog"),
                    place(DateWidget.self, .small, Desk.column(1), Desk.row(0)),
                    place(NowPlayingWidget.self, .medium, Desk.column(0), Desk.row(1), variant: "minimal"),
                ], theme: theme("Clear", font: .serif)),
            ]),
            summary: "Only the time and what's playing, on clear glass.",
            symbol: "moon.stars.fill", color: .teal),

        BuiltInSetup(
            setup: Setup(name: "Your Mac", layouts: [
                .lockScreen: SurfaceLayout(widgets: [
                    place(BatteryWidget.self, .medium, Lock.left, Lock.top),
                    place(DeviceBatteriesWidget.self, .medium, Lock.left, Lock.bottom),
                    place(SystemStatsWidget.self, .medium, Lock.right, Lock.top),
                ], theme: theme("Ink", font: .monospaced)),
                .desktop: SurfaceLayout(widgets: [
                    place(SystemStatsWidget.self, .large, Desk.column(0), Desk.row(0)),
                    place(TopAppsWidget.self, .large, Desk.column(2), Desk.row(0)),
                    place(BatteryWidget.self, .small, Desk.column(0), Desk.row(2)),
                    place(DeviceBatteriesWidget.self, .medium, Desk.column(1), Desk.row(2)),
                ], theme: theme("Ink", font: .monospaced)),
            ]),
            summary: "How your Mac is doing: battery, accessories, memory, network and the busiest apps.",
            symbol: "laptopcomputer", color: .blue),

        BuiltInSetup(
            setup: Setup(name: "Journal", layouts: [
                .lockScreen: SurfaceLayout(widgets: [
                    place(QuoteWidget.self, .medium, Lock.left, Lock.top),
                    place(YearProgressWidget.self, .small, Lock.left, Lock.bottom),
                    place(CountdownWidget.self, .small, Lock.leftInner, Lock.bottom),
                    place(HabitsWidget.self, .medium, Lock.right, Lock.top),
                ], theme: theme("Paper", font: .serif)),
                .desktop: SurfaceLayout(widgets: [
                    place(QuoteWidget.self, .large, Desk.column(0), Desk.row(0)),
                    place(NoteWidget.self, .medium, Desk.column(2), Desk.row(0)),
                    place(HabitsWidget.self, .medium, Desk.column(2), Desk.row(1)),
                    place(YearProgressWidget.self, .small, Desk.fromRight(1), Desk.row(0)),
                    place(CountdownWidget.self, .small, Desk.fromRight(0), Desk.row(0)),
                    place(PhotoFrameWidget.self, .medium, Desk.fromRight(1), Desk.row(1)),
                ], theme: theme("Paper", font: .serif)),
            ]),
            summary: "A paper desk: a quote, a note, your habits, a photo and a countdown.",
            symbol: "book.closed.fill", color: .brown),

        BuiltInSetup(
            setup: Setup(name: "Around the World", layouts: [
                .lockScreen: SurfaceLayout(widgets: [
                    place(WorldClocksWidget.self, .medium, Lock.left, Lock.top),
                    place(WeatherWidget.self, .medium, Lock.left, Lock.bottom),
                    place(SunMoonWidget.self, .small, Lock.right, Lock.top),
                    place(BatteryWidget.self, .small, Lock.rightInner, Lock.top),
                ], theme: theme("Glass", font: .rounded)),
                .desktop: SurfaceLayout(widgets: [
                    place(WorldClocksWidget.self, .large, Desk.column(0), Desk.row(0)),
                    place(WeatherWidget.self, .large, Desk.column(2), Desk.row(0)),
                    place(DateWidget.self, .medium, Desk.column(0), Desk.row(2)),
                    place(SunMoonWidget.self, .small, Desk.column(2), Desk.row(2)),
                    place(CountdownWidget.self, .small, Desk.column(3), Desk.row(2)),
                ], theme: theme("Glass", font: .rounded)),
            ]),
            summary: "Time zones, weather and the sun, for keeping up across places.",
            symbol: "globe.europe.africa.fill", color: .cyan),

        BuiltInSetup(
            setup: Setup(name: "Black & White", layouts: [
                .lockScreen: SurfaceLayout(widgets: [
                    place(NowPlayingWidget.self, .medium, Lock.left, Lock.top),
                    place(WeatherWidget.self, .small, Lock.left, Lock.bottom),
                    place(BatteryWidget.self, .small, Lock.leftInner, Lock.bottom),
                    place(UpNextWidget.self, .medium, Lock.right, Lock.top),
                ], theme: theme("Monochrome")),
                .desktop: SurfaceLayout(widgets: [
                    place(ClockWidget.self, .medium, Desk.column(0), Desk.row(0), variant: "analog"),
                    place(DateWidget.self, .small, Desk.column(2), Desk.row(0)),
                    place(WeatherWidget.self, .medium, Desk.column(0), Desk.row(1)),
                    place(BatteryWidget.self, .small, Desk.column(2), Desk.row(1)),
                    place(QuoteWidget.self, .medium, Desk.fromRight(1), Desk.row(0)),
                ], theme: theme("Monochrome")),
            ]),
            summary: "Everything in black and white, so your wallpaper has all the colour.",
            symbol: "circle.lefthalf.filled", color: .gray),
    ]

    /// The 14-inch MacBook screen the setups are laid out on, in points.
    static let screen = CGSize(width: 1470, height: 956)

    /// Where widgets go on the lock screen: a block on each side, clear of the clock and the login, two units wide
    /// and two high. Left edges and top edges, in points.
    private enum Lock {
        static let left: CGFloat = 140
        static let leftInner: CGFloat = 332
        static let right: CGFloat = 962
        static let rightInner: CGFloat = 1154
        static let top: CGFloat = 294
        static let middle: CGFloat = 390
        static let bottom: CGFloat = 486
    }

    /// Where widgets go on the desktop: a grid from the top left, below the menu bar, and from the right.
    private enum Desk {
        static func column(_ index: Int) -> CGFloat { 48 + CGFloat(index) * step }
        /// The left edge of a widget whose right edge is `index` columns in from the right.
        static func fromRight(_ index: Int) -> CGFloat { screen.width - 48 - SurfaceMetrics.unit - CGFloat(index) * step }
        static func row(_ index: Int) -> CGFloat { 72 + CGFloat(index) * step }
        private static let step = SurfaceMetrics.unit + SurfaceMetrics.spacing
    }

    private static func place<Widget: SapphireWidget>(_ widget: Widget.Type, _ size: WidgetSize, _ left: CGFloat, _ top: CGFloat,
                                                      variant: String? = nil) -> WidgetInstance {
        let points = size.points
        return WidgetInstance(kind: Widget.kind, size: size,
                              center: RelativePoint(x: (left + points.width / 2) / screen.width, y: (top + points.height / 2) / screen.height),
                              options: (try? JSONValue(encoding: Widget.defaultOptions)) ?? .emptyObject,
                              variants: variant.map { [size: $0] } ?? [:])
    }

    private static func theme(_ name: String, font: WidgetFont = .standard) -> Theme {
        (NamedTheme.builtIn.first { $0.name == name }?.theme ?? .standard).withFont(font)
    }
}
