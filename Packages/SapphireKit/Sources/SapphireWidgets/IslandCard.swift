import AppKit
import NowPlayingKit
import SapphireCore
import SwiftUI

/// The islands Sapphire can float at the top of the screen. One shows at a time, in one window.
public enum IslandKind: String, Sendable {
    case nowPlaying
    case note

    /// The one to show, given which have something to: the one picked last while both do, otherwise whichever does.
    public static func shown(nowPlaying: Bool, note: Bool, picked: IslandKind) -> IslandKind? {
        switch (nowPlaying, note) {
        case (true, true): picked
        case (true, false): .nowPlaying
        case (false, true): .note
        case (false, false): nil
        }
    }

    public var other: IslandKind {
        self == .nowPlaying ? .note : .nowPlaying
    }
}

/// What every island shares: its background in the island's theme, its rim, being dragged, and two small round buttons
/// over its top corners while the pointer is over it. The left one puts a moved island back; the blue one on the right
/// switches to the other island, while both have something to show. Its content gets the background as drawn, to pick
/// colours that show on it.
public struct IslandCard<Content: View>: View {
    @Environment(NowPlayingState.self) private var state
    @Environment(ThemeColors.self) private var colors
    @Environment(\.islandShowsCornerButtons) private var showsCornerButtons

    let theme: Theme
    /// Drawn to be scaled down, as in Settings: no blur behind it, and nothing to click.
    let isPreview: Bool
    /// Dragged away from its own place.
    let isMoved: Bool
    /// Whether a press can drag it. Not while a note on it is being written, so pressing and dragging in the text
    /// selects it.
    let isDraggable: Bool
    /// What a click anywhere but its buttons does, if anything. The pointer lightens the island only if it does.
    let onOpen: (() -> Void)?
    /// Moves the island's window, which follows the pointer.
    let onDrag: (IslandDrag) -> Void
    let onPutBack: () -> Void
    /// What the switch button shows instead, as a verb: "Show Note".
    let switchLabel: String
    /// Shows the other island; `nil` while there's only this one.
    let onSwitch: (() -> Void)?
    /// Whether the content shows an album cover, which a monochrome theme can leave in colour. As with widgets
    /// (`SapphireWidget.showsArtwork`), the content then isn't turned grey as a whole, so the rest must be black and
    /// white already.
    let showsArtwork: Bool
    let content: (WidgetBackground) -> Content

    @State private var isHovered = false
    @State private var press: IslandPress?

    public init(theme: Theme, isPreview: Bool = false, isMoved: Bool = false, isDraggable: Bool = true,
                onOpen: (() -> Void)? = nil, onDrag: @escaping (IslandDrag) -> Void = { _ in },
                onPutBack: @escaping () -> Void = {}, switchLabel: String = "", onSwitch: (() -> Void)? = nil,
                showsArtwork: Bool = false, @ViewBuilder content: @escaping (WidgetBackground) -> Content) {
        self.theme = theme
        self.isPreview = isPreview
        self.isMoved = isMoved
        self.isDraggable = isDraggable
        self.onOpen = onOpen
        self.onDrag = onDrag
        self.onPutBack = onPutBack
        self.switchLabel = switchLabel
        self.onSwitch = onSwitch
        self.showsArtwork = showsArtwork
        self.content = content
    }

    public var body: some View {
        let background = background
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let showsButtons = (isHovered || showsCornerButtons) && !isPreview
        // A gesture rather than a button around everything, so the buttons inside take their own clicks.
        ZStack {
            CardBackground(background: background, cornerRadius: cornerRadius, isPreview: isPreview)
                // A new song's colour fades in rather than flashing.
                .animation(.easeInOut(duration: 0.8), value: background.tint)
            if isHovered, onOpen != nil { shape.fill(.primary.opacity(0.07)) }
            content(background)
                .grayscale(theme.isMonochrome && !(showsArtwork && theme.keepsArtworkInColor) ? 1 : 0)
                .fontDesign(theme.font.design)
                // With no background, a shadow keeps the content readable over anything.
                .shadow(color: .black.opacity(background.style == .none ? 0.5 : 0), radius: 4, y: 1)
        }
        .clipShape(shape)
        .overlay { edge(of: shape, on: background) }
        .overlay(alignment: .topLeading) {
            ZStack {
                if isMoved, showsButtons { putBackButton.transition(.opacity) }
            }
            .animation(.easeOut(duration: 0.15), value: isMoved && showsButtons)
        }
        .overlay(alignment: .topTrailing) {
            ZStack {
                if onSwitch != nil, showsButtons { switchButton.transition(.opacity) }
            }
            .animation(.easeOut(duration: 0.15), value: onSwitch != nil && showsButtons)
        }
        .contentShape(shape)
        .gesture(pressGesture, including: isDraggable ? .all : .subviews)
        .allowsHitTesting(!isPreview)
        .accessibilityElement(children: .contain)
        .accessibilityActions {
            if isMoved { Button("Put Back", action: onPutBack) }
            if let onSwitch { Button(switchLabel, action: onSwitch) }
        }
        .foregroundStyle(Color.primary)
        .environment(\.colorScheme, background.prefersDarkContent ? .light : .dark)
        .environment(\.isWidgetPreview, isPreview)
        .modifier(TintSourceUse(source: background.hasColor ? theme.background.tintSource : nil))
        .onHover { isHovered = $0 && !isPreview }
    }

    /// A click does `onOpen`, and a drag moves the island. The pointer is followed on screen, since the view moves
    /// with its window: in the view's own coordinates, it hardly moves at all. Mouse drags and the trackpad's
    /// three-finger drag come as the same events.
    private var pressGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let mouse = NSEvent.mouseLocation
                guard let press, press.startInView == value.startLocation else {
                    press = IslandPress(start: mouse, startInView: value.startLocation)
                    return
                }
                let moved = CGSize(width: mouse.x - press.start.x, height: mouse.y - press.start.y)
                guard press.isDragging || hypot(moved.width, moved.height) >= IslandPress.dragDistance else { return }
                if !press.isDragging { self.press?.isDragging = true }
                onDrag(.moved(moved))
            }
            .onEnded { _ in
                let wasDragging = press?.isDragging == true
                press = nil
                if wasDragging { onDrag(.ended) } else { onOpen?() }
            }
    }

    /// Never rounder than a pill. Every island is as tall as Now Playing's.
    private var cornerRadius: CGFloat {
        min(theme.cornerRadius, NowPlayingIsland.size(showsLyrics: false).height / 2)
    }

    /// As drawn: neutral glass when monochrome, and a tint taken from the wallpaper or the cover.
    private var background: WidgetBackground {
        let drawn = theme.background.drawn(monochrome: theme.isMonochrome)
        switch drawn.tintSource {
        case .custom: return drawn
        case .wallpaper: return drawn.withTintColor(wallpaper: colors.wallpaper, artwork: nil)
        case .artwork: return drawn.withTintColor(wallpaper: colors.wallpaper, artwork: colors.color(ofArtwork: state.artwork))
        }
    }

    /// The same rim widgets have: soft and brightest at the top on neutral glass, faint on a blur or a colour.
    @ViewBuilder
    private func edge(of shape: RoundedRectangle, on background: WidgetBackground) -> some View {
        if background.isNeutralGlass {
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.14), .white.opacity(0.02)], startPoint: .top, endPoint: .bottom))
        } else if background.style == .frosted || background.style == .solid {
            shape.strokeBorder(.white.opacity(0.08))
        }
    }

    /// How far in from the island's edges the corner buttons' centres go: as near its corner as its rounding lets
    /// them, like the button that closes a notification.
    private var cornerButtonInset: CGFloat {
        let radius = IslandPress.cornerButtonSize / 2
        return max(radius + 3, cornerRadius - (cornerRadius - radius) / 2.squareRoot() + 1.5)
    }

    /// Over the top left corner of the artwork or the note's tile.
    private var putBackButton: some View {
        let shift = cornerButtonInset - IslandPress.cornerButtonSize / 2
        return Button(action: onPutBack) {
            Image(systemName: "arrow.uturn.backward")
                .font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(.primary)
                .frame(width: IslandPress.cornerButtonSize, height: IslandPress.cornerButtonSize)
                .background(Color(nsColor: .windowBackgroundColor), in: Circle())
                .overlay { Circle().strokeBorder(.primary.opacity(0.18)) }
                .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                .contentShape(Circle())
        }
        .buttonStyle(IslandControlStyle())
        .help("Put Back Under the Menu Bar")
        .accessibilityLabel("Put Back")
        .offset(x: shift, y: shift)
    }

    /// A blue circle with "<>" in it, mirroring the put-back button. Two chevrons rather than one symbol with both,
    /// which older versions of macOS don't have.
    private var switchButton: some View {
        let shift = cornerButtonInset - IslandPress.cornerButtonSize / 2
        return Button {
            onSwitch?()
        } label: {
            HStack(spacing: 0) {
                Image(systemName: "chevron.left")
                Image(systemName: "chevron.right")
            }
            .font(.system(size: 6.5, weight: .heavy))
            .foregroundStyle(.white)
            .frame(width: IslandPress.cornerButtonSize, height: IslandPress.cornerButtonSize)
            .background(Color.blue, in: Circle())
            .overlay { Circle().strokeBorder(.white.opacity(0.25)) }
            .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
            .contentShape(Circle())
        }
        .buttonStyle(IslandControlStyle())
        .help(switchLabel)
        .accessibilityLabel(switchLabel)
        .offset(x: -shift, y: shift)
    }
}

/// Where the pointer was pressed on an island, on screen, and whether it has gone far enough since to drag the island
/// rather than click it.
struct IslandPress: Equatable {
    var start: CGPoint
    /// Where the gesture began in the view, to tell a new press from one that was cancelled without ending.
    var startInView: CGPoint
    var isDragging = false

    /// How far the pointer goes before a press drags the island rather than clicking it, as far as in the editor.
    static let dragDistance: CGFloat = 3
    static let cornerButtonSize: CGFloat = 18
}

struct IslandControlStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(isEnabled ? (configuration.isPressed ? 0.5 : 1) : 0.3)
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

extension EnvironmentValues {
    /// Shows an island's corner buttons as if the pointer were over it, for pictures of it (debug builds' snapshots).
    @Entry public var islandShowsCornerButtons = false
}
