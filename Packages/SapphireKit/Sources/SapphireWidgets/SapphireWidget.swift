import SapphireCore
import SwiftUI

/// What a widget knows about where it's shown.
public struct WidgetContext: Hashable, Sendable {
    public var size: WidgetSize
    public var surface: Surface
    /// Already settled: on the lock screen, the user's choice or the widget's default; on the desktop, always `.full`.
    public var privacy: PrivacyLevel

    public init(size: WidgetSize, surface: Surface, privacy: PrivacyLevel) {
        self.size = size
        self.surface = surface
        self.privacy = privacy
    }
}

/// Every widget, built in or added later, describes itself this way.
public protocol SapphireWidget {
    /// The widget's own settings, stored with each placed widget. Keep it small: it's written into layout files.
    associatedtype Options: Codable & Equatable & Sendable
    associatedtype Content: View

    /// Stored in layout files, so it never changes once a widget ships.
    static var kind: String { get }
    static var displayName: String { get }
    /// An SF Symbol for lists of widgets.
    static var symbol: String { get }
    /// The first one is the default.
    static var sizes: [WidgetSize] { get }
    static var defaultOptions: Options { get }
    /// What the widget reveals on the lock screen unless the user changes it.
    static var defaultPrivacy: PrivacyLevel { get }

    @MainActor static func makeView(options: Options, context: WidgetContext) -> Content
}

extension SapphireWidget {
    public static var defaultPrivacy: PrivacyLevel { .full }
}

/// A widget type with its generic parts hidden, so different widgets can sit in one list.
public struct WidgetKind: Identifiable, Sendable {
    public let id: String
    public let displayName: String
    public let symbol: String
    public let sizes: [WidgetSize]
    public let defaultPrivacy: PrivacyLevel
    public let defaultOptions: JSONValue
    private let render: @MainActor @Sendable (JSONValue, WidgetContext) -> AnyView

    init<Widget: SapphireWidget>(_ widget: Widget.Type) {
        id = Widget.kind
        displayName = Widget.displayName
        symbol = Widget.symbol
        sizes = Widget.sizes
        defaultPrivacy = Widget.defaultPrivacy
        defaultOptions = (try? JSONValue(encoding: Widget.defaultOptions)) ?? .emptyObject
        render = { options, context in
            // Options another version of Sapphire wrote, which no longer decode, fall back to the defaults.
            let decoded = (try? options.decode(Widget.Options.self)) ?? Widget.defaultOptions
            return AnyView(Widget.makeView(options: decoded, context: context))
        }
    }

    public var defaultSize: WidgetSize { sizes.first ?? .small }

    /// How much this widget reveals on a surface. Only the lock screen hides anything.
    public func privacy(for widget: WidgetInstance, on surface: Surface) -> PrivacyLevel {
        surface == .lockScreen ? widget.privacy ?? defaultPrivacy : .full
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
        WidgetKind(ClockWidget.self),
        WidgetKind(DateWidget.self),
        WidgetKind(BatteryWidget.self),
    ]

    public static func kind(_ id: String) -> WidgetKind? {
        all.first { $0.id == id }
    }
}
