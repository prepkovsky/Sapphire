import SapphireCore
import SwiftUI

/// What a widget knows about where it's shown.
public struct WidgetContext: Hashable, Sendable {
    public var size: WidgetSize
    /// Which of the widget's layouts for `size` to draw, always one it offers. Empty for widgets with only one.
    public var variant: String
    public var surface: Surface
    /// Already settled: on the lock screen, the user's choice or the widget's default; on the desktop, always `.full`.
    public var privacy: PrivacyLevel

    public init(size: WidgetSize, variant: String = "", surface: Surface, privacy: PrivacyLevel) {
        self.size = size
        self.variant = variant
        self.surface = surface
        self.privacy = privacy
    }
}

/// One way a widget can lay itself out at a size, such as Now Playing's "Artwork" for small widgets.
public struct WidgetVariant: Hashable, Identifiable, Sendable {
    /// Stored in layout files, so it never changes once a widget ships.
    public let id: String
    public let displayName: String

    public init(_ id: String, _ displayName: String) {
        self.id = id
        self.displayName = displayName
    }
}

/// Where a widget is listed in the editor's library.
public enum WidgetCategory: String, CaseIterable, Sendable {
    case music, time, glance, mac, personal

    public var displayName: String {
        switch self {
        case .music: "Music"
        case .time: "Time"
        case .glance: "At a Glance"
        case .mac: "Your Mac"
        case .personal: "Personal"
        }
    }
}

/// Every widget, built in or added later, describes itself this way. Only through static members, so a widget's type
/// can be used from any thread (`SendableMetatype`), as `WidgetKind` does.
public protocol SapphireWidget: SendableMetatype {
    /// The widget's own settings, stored with each placed widget. Keep it small: it's written into layout files.
    associatedtype Options: Codable & Equatable & Sendable
    associatedtype Content: View

    /// Stored in layout files, so it never changes once a widget ships.
    static var kind: String { get }
    static var displayName: String { get }
    /// An SF Symbol for lists of widgets.
    static var symbol: String { get }
    /// The colour the symbol is shown on, so the widget is quick to spot in a list. Different from the others in
    /// its category.
    static var color: Color { get }
    /// The first one is the default.
    static var sizes: [WidgetSize] { get }
    static var defaultOptions: Options { get }
    /// What the widget reveals on the lock screen unless the user changes it.
    static var defaultPrivacy: PrivacyLevel { get }
    /// What the widget shows on the lock screen at `.redacted`, for the editor. `nil` for widgets that can only
    /// show everything or nothing.
    static var redactedSummary: String? { get }
    static var category: WidgetCategory { get }
    /// Where the widget may go. Some only make sense, or are only safe, on the desktop.
    static var surfaces: [Surface] { get }
    /// Whether the widget shows an album cover, which can stay in colour while the widget is monochrome
    /// (`WidgetAppearance.keepsArtworkInColor`). Then it isn't turned grey as a whole, so anything else in colour,
    /// such as a backdrop blurred from the cover, has to go grey on its own.
    static var showsArtwork: Bool { get }

    /// The layouts the widget offers at `size`, the default first. Widgets with a single layout leave this out.
    static func variants(for size: WidgetSize) -> [WidgetVariant]

    /// The options as a setup passes them on: without anything about the person, such as a place, a note or the
    /// names of their lists. Widgets with nothing like that leave this out.
    static func shared(_ options: Options) -> Options

    /// What the widget would send off the Mac with these options, if anything. A setup from someone else asks
    /// before using it. Widgets that never do leave this out.
    static func onlineService(for options: Options) -> OnlineService?

    /// The options with the online part off, or `nil` when the widget is nothing without it.
    static func offline(_ options: Options) -> Options?

    @MainActor static func makeView(options: Options, context: WidgetContext) -> Content
}

extension SapphireWidget {
    public static var defaultPrivacy: PrivacyLevel { .full }

    public static var redactedSummary: String? { nil }

    public static var surfaces: [Surface] { Surface.allCases }

    public static var showsArtwork: Bool { false }

    public static func variants(for size: WidgetSize) -> [WidgetVariant] { [] }

    public static func shared(_ options: Options) -> Options { options }

    public static func onlineService(for options: Options) -> OnlineService? { nil }

    public static func offline(_ options: Options) -> Options? { nil }
}

/// A service on the internet that widgets use, named before a setup from someone else turns it on.
public enum OnlineService: String, CaseIterable, Identifiable, Sendable {
    case lyrics
    case forecasts

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .lyrics: "Lyrics from LRCLIB"
        case .forecasts: "Weather from Open-Meteo"
        }
    }

    /// What it receives, the way the editor says it where the widget is set up.
    public var explanation: String {
        switch self {
        case .lyrics: "LRCLIB (lrclib.net) receives each new song's title, artist, album and length."
        case .forecasts: "Open-Meteo (open-meteo.com) receives the place to forecast: your time zone's city until you pick one."
        }
    }
}

/// A widget type with its generic parts hidden, so different widgets can sit in one list.
public struct WidgetKind: Identifiable, Sendable {
    public let id: String
    public let displayName: String
    public let symbol: String
    public let color: Color
    public let sizes: [WidgetSize]
    public let defaultPrivacy: PrivacyLevel
    public let redactedSummary: String?
    public let category: WidgetCategory
    public let surfaces: [Surface]
    public let showsArtwork: Bool
    public let defaultOptions: JSONValue
    private let variantsBySize: [WidgetSize: [WidgetVariant]]
    private let render: @MainActor @Sendable (JSONValue, WidgetContext) -> AnyView
    private let share: @Sendable (JSONValue) -> JSONValue
    private let online: @Sendable (JSONValue) -> OnlineService?
    private let takeOffline: @Sendable (JSONValue) -> JSONValue?

    init<Widget: SapphireWidget>(_ widget: Widget.Type) {
        id = Widget.kind
        displayName = Widget.displayName
        symbol = Widget.symbol
        color = Widget.color
        sizes = Widget.sizes
        defaultPrivacy = Widget.defaultPrivacy
        redactedSummary = Widget.redactedSummary
        category = Widget.category
        surfaces = Widget.surfaces
        showsArtwork = Widget.showsArtwork
        defaultOptions = (try? JSONValue(encoding: Widget.defaultOptions)) ?? .emptyObject
        variantsBySize = Dictionary(uniqueKeysWithValues: WidgetSize.allCases.map { ($0, Widget.variants(for: $0)) })
        render = { options, context in
            // Options another version of Sapphire wrote, which no longer decode, fall back to the defaults.
            let decoded = (try? options.decode(Widget.Options.self)) ?? Widget.defaultOptions
            return AnyView(Widget.makeView(options: decoded, context: context))
        }
        share = { options in
            let decoded = (try? options.decode(Widget.Options.self)) ?? Widget.defaultOptions
            return (try? JSONValue(encoding: Widget.shared(decoded))) ?? .emptyObject
        }
        online = { options in
            Widget.onlineService(for: (try? options.decode(Widget.Options.self)) ?? Widget.defaultOptions)
        }
        takeOffline = { options in
            let decoded = (try? options.decode(Widget.Options.self)) ?? Widget.defaultOptions
            return Widget.offline(decoded).flatMap { try? JSONValue(encoding: $0) }
        }
    }

    /// A placed widget's options as a setup passes them on (see `SapphireWidget.shared(_:)`).
    public func sharedOptions(_ options: JSONValue) -> JSONValue {
        share(options)
    }

    public func onlineService(for options: JSONValue) -> OnlineService? {
        online(options)
    }

    /// The options with the online part off, or `nil` when the widget is nothing without it.
    public func offlineOptions(_ options: JSONValue) -> JSONValue? {
        takeOffline(options)
    }

    public var defaultSize: WidgetSize { sizes.first ?? .small }

    public func allows(_ surface: Surface) -> Bool {
        surfaces.contains(surface)
    }

    /// How much this widget reveals on a surface. Only the lock screen hides anything.
    public func privacy(for widget: WidgetInstance, on surface: Surface) -> PrivacyLevel {
        surface == .lockScreen ? widget.privacy ?? defaultPrivacy : .full
    }

    public func variants(for size: WidgetSize) -> [WidgetVariant] {
        variantsBySize[size] ?? []
    }

    /// The layout a placed widget draws at its size: the one picked, if this version still has it, or the first.
    public func variant(of widget: WidgetInstance) -> String {
        let offered = variants(for: widget.size)
        if let picked = widget.variants[widget.size], offered.contains(where: { $0.id == picked }) { return picked }
        return offered.first?.id ?? ""
    }

    @MainActor
    public func makeView(options: JSONValue, context: WidgetContext) -> AnyView {
        render(options, context)
    }
}

/// Every widget Sapphire knows.
public enum WidgetCatalog {
    public static let all: [WidgetKind] = [
        WidgetKind(NowPlayingWidget.self),
        WidgetKind(LyricsWidget.self),
        WidgetKind(ClockWidget.self),
        WidgetKind(DateWidget.self),
        WidgetKind(WorldClocksWidget.self),
        WidgetKind(CountdownWidget.self),
        WidgetKind(YearProgressWidget.self),
        WidgetKind(FocusTimerWidget.self),
        WidgetKind(WeatherWidget.self),
        WidgetKind(UpNextWidget.self),
        WidgetKind(RemindersWidget.self),
        WidgetKind(SunMoonWidget.self),
        WidgetKind(BatteryWidget.self),
        WidgetKind(DeviceBatteriesWidget.self),
        WidgetKind(SystemStatsWidget.self),
        WidgetKind(TopAppsWidget.self),
        WidgetKind(NoteWidget.self),
        WidgetKind(QuoteWidget.self),
        WidgetKind(PhotoFrameWidget.self),
        WidgetKind(HabitsWidget.self),
        WidgetKind(ShortcutsWidget.self),
    ]

    public static func kind(_ id: String) -> WidgetKind? {
        all.first { $0.id == id }
    }
}
