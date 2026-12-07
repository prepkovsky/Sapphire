import AppKit
import NowPlayingKit
import SapphireCore
import SwiftUI

/// Now Playing as an island floating at the top of the screen: the artwork, the song and its artist, the line being
/// sung if lyrics are on, how far along it is, and a chart of its bass, with buttons to go back, play or pause, and
/// skip. Clicking anywhere else opens the app that's playing; dragging from there moves the island.
///
/// It's drawn in a theme of its own, as widgets are in their surface's: background and tint, corners, shadow, font
/// and monochrome. Text turns dark on a light tint.
public struct NowPlayingIsland: View {
    @Environment(NowPlayingState.self) private var state
    @Environment(ThemeColors.self) private var colors

    let theme: Theme
    /// Real bass levels rather than decorative bars, once Settings has asked macOS.
    let showsBassChart: Bool
    /// The line being sung, looked up on LRCLIB, beside the title, while `offersLyrics`. The island is wider for it
    /// (`size(showsLyrics:)`).
    let showsLyrics: Bool
    /// Whether what's playing is music (`NowPlayingSnapshot.isMusic`). Otherwise there's no lyrics button, and no
    /// lyrics even if they're on.
    let offersLyrics: Bool
    /// Shown in place of looked-up lyrics, which aren't looked up then, for drawing the island without asking LRCLIB.
    let previewLyric: String?
    /// Drawn to be scaled down, as in Settings: no blur behind it, still bars, and nothing to click.
    let isPreview: Bool
    /// Dragged away from its own place, which a button in its corner, shown while the pointer is over it, puts it
    /// back in.
    let isMoved: Bool
    let onOpen: () -> Void
    /// Turns the lyrics on or off, from the button under the bass chart.
    let onLyrics: () -> Void
    /// Moves the island's window, which follows the pointer.
    let onDrag: (IslandDrag) -> Void
    let onPutBack: () -> Void

    /// What's shown while the song changes, when there's briefly nothing playing, so the island doesn't blink.
    @State private var lastSnapshot: NowPlayingSnapshot?
    @State private var isHovered = false
    @State private var isUsingLyrics = false
    @State private var press: Press?

    /// Where the pointer was pressed, on screen, and whether it has gone far enough since to drag the island rather
    /// than click it.
    private struct Press: Equatable {
        var start: CGPoint
        /// Where the gesture began in the view, to tell a new press from one that was cancelled without ending.
        var startInView: CGPoint
        var isDragging = false
    }

    /// Solid black with a shadow, like an iPhone's Dynamic Island: the island's own look until another is picked.
    public static let standardTheme = Theme(background: WidgetBackground(style: .solid, tint: RGBAColor(red: 0, green: 0, blue: 0)),
                                            cornerRadius: 22, hasShadow: true)
    /// What a preview shows while nothing is playing.
    static let sample = NowPlayingSnapshot(title: "Song Title", artist: "Artist", duration: 200, elapsed: 72, playbackRate: 1,
                                           supportedCommands: [.play, .pause, .nextTrack, .previousTrack])
    /// The widest the title and artist get beside the lyrics; the lyrics take the rest.
    static let titleWidthBesideLyrics: CGFloat = 260
    /// Between the title and the lyrics, on top of the row's spacing.
    static let lyricsGap: CGFloat = 8
    /// How far the pointer goes before a press drags the island rather than clicking it, as far as in the editor.
    static let dragDistance: CGFloat = 3
    static let putBackSize: CGFloat = 18

    public init(theme: Theme = NowPlayingIsland.standardTheme, showsBassChart: Bool, showsLyrics: Bool = false,
                offersLyrics: Bool = true, previewLyric: String? = nil, isPreview: Bool = false, isMoved: Bool = false,
                onOpen: @escaping () -> Void = {}, onLyrics: @escaping () -> Void = {},
                onDrag: @escaping (IslandDrag) -> Void = { _ in }, onPutBack: @escaping () -> Void = {}) {
        self.theme = theme
        self.showsBassChart = showsBassChart
        self.showsLyrics = showsLyrics
        self.offersLyrics = offersLyrics
        self.previewLyric = previewLyric
        self.isPreview = isPreview
        self.isMoved = isMoved
        self.onOpen = onOpen
        self.onLyrics = onLyrics
        self.onDrag = onDrag
        self.onPutBack = onPutBack
    }

    /// Much wider with lyrics, so the title keeps its room and most lines fit on two lines of 40 characters or more.
    public static func size(showsLyrics: Bool) -> CGSize {
        CGSize(width: showsLyrics ? 640 : 460, height: 76)
    }

    /// Whether the island's window should cast a shadow, which the island can't draw itself without the window's
    /// edge cutting it off.
    public static func castsShadow(_ theme: Theme) -> Bool {
        let background = theme.background.drawn(monochrome: theme.isMonochrome)
        return background.style != .none && (theme.hasShadow || background.isNeutralGlass)
    }

    public var body: some View {
        let background = background
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        // A gesture rather than a button around everything, so the playback buttons inside take their own clicks.
        ZStack {
            CardBackground(background: background, cornerRadius: cornerRadius, isPreview: isPreview)
                // A new song's colour fades in rather than flashing.
                .animation(.easeInOut(duration: 0.8), value: background.tint)
            if isHovered { shape.fill(.primary.opacity(0.07)) }
            if let snapshot = state.snapshot ?? lastSnapshot ?? (isPreview ? Self.sample : nil) {
                content(snapshot)
                    .grayscale(theme.isMonochrome ? 1 : 0)
                    .fontDesign(theme.font.design)
                    // With no background, a shadow keeps the content readable over anything.
                    .shadow(color: .black.opacity(background.style == .none ? 0.5 : 0), radius: 4, y: 1)
            }
        }
        .clipShape(shape)
        .overlay { edge(of: shape, on: background) }
        .overlay(alignment: .topLeading) {
            ZStack {
                if isMoved, isHovered, !isPreview {
                    putBackButton.transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.15), value: isMoved && isHovered)
        }
        .contentShape(shape)
        .gesture(pressGesture)
        .allowsHitTesting(!isPreview)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: appName.map { "Open \($0)" } ?? "Open") { onOpen() }
        .accessibilityActions {
            if isMoved { Button("Put Back", action: onPutBack) }
        }
        .foregroundStyle(Color.primary)
        .environment(\.colorScheme, background.prefersDarkContent ? .light : .dark)
        .environment(\.isWidgetPreview, isPreview)
        .modifier(TintSourceUse(source: background.hasColor ? theme.background.tintSource : nil))
        .onHover { isHovered = $0 && !isPreview }
        // Its window fades it in and out (`IslandHost`), shadow and all.
        .onAppear { lastSnapshot = state.snapshot }
        .onChange(of: state.snapshot) { _, snapshot in
            if let snapshot { lastSnapshot = snapshot }
        }
        .onAppear { useLyrics(looksUpLyrics) }
        .onDisappear { useLyrics(false) }
        .onChange(of: looksUpLyrics) { _, looksUp in useLyrics(looksUp) }
        .accessibilityLabel(accessibilityLabel)
    }

    /// A click opens the playing app, and a drag moves the island. The pointer is followed on screen, since the view
    /// moves with its window: in the view's own coordinates, it hardly moves at all. Mouse drags and the trackpad's
    /// three-finger drag come as the same events.
    private var pressGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let mouse = NSEvent.mouseLocation
                guard let press, press.startInView == value.startLocation else {
                    press = Press(start: mouse, startInView: value.startLocation)
                    return
                }
                let moved = CGSize(width: mouse.x - press.start.x, height: mouse.y - press.start.y)
                guard press.isDragging || hypot(moved.width, moved.height) >= Self.dragDistance else { return }
                if !press.isDragging { self.press?.isDragging = true }
                onDrag(.moved(moved))
            }
            .onEnded { _ in
                let wasDragging = press?.isDragging == true
                press = nil
                if wasDragging { onDrag(.ended) } else { onOpen() }
            }
    }

    /// Never rounder than a pill.
    private var cornerRadius: CGFloat {
        min(theme.cornerRadius, Self.size(showsLyrics: isShowingLyrics).height / 2)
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

    private var isShowingLyrics: Bool { showsLyrics && offersLyrics }

    private var looksUpLyrics: Bool { isShowingLyrics && previewLyric == nil && !isPreview }

    /// Lyrics are looked up only while an island or widget shows them, since each lookup tells LRCLIB what's playing.
    private func useLyrics(_ uses: Bool) {
        guard uses != isUsingLyrics else { return }
        isUsingLyrics = uses
        if uses { state.beginLyrics() } else { state.endLyrics() }
    }

    private func content(_ snapshot: NowPlayingSnapshot) -> some View {
        HStack(spacing: 12) {
            artwork
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(snapshot.title)
                            .font(.system(size: 13.5, weight: .semibold))
                        if let artist = snapshot.artist, !artist.isEmpty {
                            Text(artist)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1)
                    // Beside lyrics, the title takes the room it needs first, up to a limit, and the lyrics follow
                    // straight after it.
                    .modifier(HuggingWidth(maximum: isShowingLyrics ? Self.titleWidthBesideLyrics : .infinity))
                    .layoutPriority(1)
                    if isShowingLyrics {
                        // A preview shows lyrics the island already found, but never looks any up.
                        IslandLyric(lyrics: state.lyrics, snapshot: snapshot, preview: previewLyric)
                            .padding(.leading, Self.lyricsGap)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Spacer(minLength: 0)
                    }
                    // Over the lyrics button, in its column.
                    if offersLyrics { bassChart(snapshot) }
                }
                HStack(spacing: 10) {
                    controls(snapshot)
                    IslandProgress(snapshot: snapshot)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if offersLyrics { lyricsButton }
                }
            }
            // Without the button under it, in the middle of the island's height rather than over an empty space.
            if !offersLyrics { bassChart(snapshot) }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func bassChart(_ snapshot: NowPlayingSnapshot) -> some View {
        BassChart(isPlaying: snapshot.isPlaying, listens: showsBassChart, color: chartColor, isPreview: isPreview)
    }

    private var artwork: some View {
        Group {
            if let image = state.artwork {
                Image(nsImage: image).resizable().scaledToFill()
            } else if let icon = state.appIcon {
                AppIconArtwork(icon: icon, fillsWidget: false)
            } else {
                ZStack {
                    Color.primary.opacity(0.12)
                    Image(systemName: "music.note").font(.system(size: 22)).foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: 56, height: 56)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    /// Back, play or pause, and skip. A button the player doesn't take stays, dimmed, so the bar doesn't shift.
    private func controls(_ snapshot: NowPlayingSnapshot) -> some View {
        let commands = snapshot.supportedCommands
        let wanted: PlaybackCommand = snapshot.isPlaying ? .pause : .play
        let playPause = commands.contains(wanted) ? wanted : (commands.contains(.togglePlayPause) ? .togglePlayPause : nil)
        return HStack(spacing: 0) {
            control("backward.fill", "Previous", commands.contains(.previousTrack) ? .previousTrack : nil, size: 10)
            control(snapshot.isPlaying ? "pause.fill" : "play.fill", snapshot.isPlaying ? "Pause" : "Play", playPause, size: 13)
            control("forward.fill", "Next", commands.contains(.nextTrack) ? .nextTrack : nil, size: 10)
        }
        // The back symbol, rather than its wider tap area, lines up with the title.
        .padding(.leading, -5)
    }

    /// Over the corner of the artwork, as near the island's corner as its rounding lets it go, like the button that
    /// closes a notification.
    private var putBackButton: some View {
        let radius = Self.putBackSize / 2
        let inset = max(radius + 3, cornerRadius - (cornerRadius - radius) / 2.squareRoot() + 1.5)
        return Button(action: onPutBack) {
            Image(systemName: "arrow.uturn.backward")
                .font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(.primary)
                .frame(width: Self.putBackSize, height: Self.putBackSize)
                .background(Color(nsColor: .windowBackgroundColor), in: Circle())
                .overlay { Circle().strokeBorder(.primary.opacity(0.18)) }
                .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                .contentShape(Circle())
        }
        .buttonStyle(IslandControlStyle())
        .help("Put Back Under the Menu Bar")
        .accessibilityLabel("Put Back")
        .offset(x: inset - radius, y: inset - radius)
    }

    /// Apple Music's lyrics symbol, filled while they show. Small and in the times' colour, so it doesn't stand out,
    /// and as wide as the bass chart, so it sits under it.
    private var lyricsButton: some View {
        Button(action: onLyrics) {
            Image(systemName: showsLyrics ? "quote.bubble.fill" : "quote.bubble")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(showsLyrics ? .primary : .secondary)
                .frame(width: BassChart.size.width, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(IslandControlStyle())
        .help(showsLyrics ? "Hide Lyrics" : "Show Lyrics, from LRCLIB")
        .accessibilityLabel(showsLyrics ? "Hide Lyrics" : "Show Lyrics")
    }

    private func control(_ symbol: String, _ label: String, _ command: PlaybackCommand?, size: CGFloat) -> some View {
        Button {
            guard let command else { return }
            Task { await state.send(command) }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: size))
                .frame(width: 22, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(IslandControlStyle())
        .disabled(command == nil)
        .accessibilityLabel(label)
    }

    /// The cover's colour: bright enough to glow on a dark island, as on an iPhone, or deep enough to show on a light
    /// one. The text's colour for grey covers, without one, and when monochrome.
    private var chartColor: NSColor {
        let isLight = background.prefersDarkContent
        let text: NSColor = isLight ? .black : .white
        guard !theme.isMonochrome, let tint = colors.color(ofArtwork: state.artwork) else { return text }
        let hsb = tint.hsb
        guard hsb.saturation > 0.08 else { return text }
        return NSColor(isLight
            ? RGBAColor(hue: hsb.hue, saturation: max(hsb.saturation, 0.5), brightness: 0.5)
            : RGBAColor(hue: hsb.hue, saturation: min(hsb.saturation, 0.7), brightness: 1))
    }

    private var appName: String? {
        guard let id = (state.snapshot ?? lastSnapshot)?.sourceBundleID,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
        else { return nil }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    private var accessibilityLabel: String {
        guard let snapshot = state.snapshot ?? lastSnapshot else { return "Now Playing" }
        return [snapshot.title, snapshot.artist].compactMap { $0 }.joined(separator: ", ")
    }
}

/// As wide as the content needs, but no wider than `maximum`, where `frame(maxWidth:)` would grow to whatever it's
/// offered up to `maximum`. Text past it is cut off as its line limit says.
private struct HuggingWidth: ViewModifier {
    let maximum: CGFloat

    func body(content: Content) -> some View {
        HuggingWidthLayout(maximum: maximum) { content }
    }
}

private struct HuggingWidthLayout: Layout {
    let maximum: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = min(proposal.width ?? .infinity, maximum)
        return subviews.first?.sizeThatFits(ProposedViewSize(width: width, height: proposal.height)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}

private struct IslandControlStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(isEnabled ? (configuration.isPressed ? 0.5 : 1) : 0.3)
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// The line being sung, on up to two lines, in the artist's colour. It redraws only when a line starts. Nothing shows
/// before the first line, in instrumental parts, or while there are no lyrics.
struct IslandLyric: View {
    let lyrics: SyncedLyrics?
    let snapshot: NowPlayingSnapshot
    let preview: String?

    var body: some View {
        if let preview {
            line(preview)
        } else if let lyrics {
            TimelineView(.explicit(lyrics.lineStarts(for: snapshot))) { context in
                let index = lyrics.currentIndex(for: snapshot, at: context.date)
                // Animated from outside the line, so the old one fades out as the new one fades in.
                ZStack(alignment: .leading) {
                    line(index.flatMap { lyrics.lines.indices.contains($0) ? lyrics.lines[$0].text : nil } ?? "")
                        .id(index)
                        .transition(.opacity)
                }
                .animation(.easeInOut(duration: 0.25), value: index)
            }
        } else {
            // Empty, but still taking the room, so the bass chart stays at the end while lyrics load or there are none.
            line("")
        }
    }

    private func line(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .lineLimit(2)
            .truncationMode(.tail)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The time gone, a bar, and the song's length, on one line. Redraws once a second only while playing.
struct IslandProgress: View {
    let snapshot: NowPlayingSnapshot

    var body: some View {
        if let duration = snapshot.duration, duration > 0, snapshot.elapsed != nil {
            TimelineView(PlaybackSchedule(isRunning: snapshot.isPlaying)) { context in
                let elapsed = snapshot.elapsed(at: context.date) ?? 0
                HStack(spacing: 8) {
                    Text(Self.time(elapsed))
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.primary.opacity(0.2))
                            Capsule().fill(.primary).frame(width: proxy.size.width * min(max(elapsed / duration, 0), 1))
                        }
                        .frame(height: 4)
                        .frame(maxHeight: .infinity)
                    }
                    Text(Self.time(duration))
                }
                .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(height: 13)
            }
        } else {
            // A live stream has no length to show progress through.
            Text(snapshot.isPlaying ? "Live" : "Paused")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(height: 13)
        }
    }

    private static func time(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}

/// Bars for the bands of bass (`WaveformBars`), which follow the sound while `listens` and music plays. Otherwise, or
/// while macOS lets Sapphire hear only silence, they bounce on their own like the Now Playing widget's, and turn to
/// dots when paused.
///
/// Core Animation moves them, so following the sound doesn't redraw the island 30 times a second.
struct BassChart: View {
    let isPlaying: Bool
    let listens: Bool
    /// A colour of its own rather than `.primary`, which Core Animation can't resolve for the island's background.
    let color: NSColor
    /// Still bars drawn by SwiftUI, which scale with a preview, as an AppKit view doesn't.
    var isPreview = false

    @Environment(BassMeter.self) private var meter
    @State private var isUsing = false

    /// Six bars 3 pt wide, as small as the Now Playing widget's.
    static let size = CGSize(width: 28, height: 16)

    /// Listening while it's on and playing, even while it hears only silence, so it notices once macOS allows it.
    private var wantsMeter: Bool { listens && isPlaying && meter.hasAsked && BassMeter.isSupported }

    var body: some View {
        Group {
            if isPreview {
                StillWaveform(count: BassAnalyzer.bandCount, isPlaying: isPlaying, color: color)
            } else {
                WaveformBars(mode: wantsMeter && meter.hearsSound != false ? .meter(meter) : (isPlaying ? .bouncing : .resting),
                             color: color, count: BassAnalyzer.bandCount)
            }
        }
            .frame(width: Self.size.width, height: Self.size.height)
            .onAppear { use(wantsMeter && !isPreview) }
            .onDisappear { use(false) }
            .onChange(of: wantsMeter) { _, wants in use(wants && !isPreview) }
            .accessibilityHidden(true)
    }

    private func use(_ uses: Bool) {
        guard uses != isUsing else { return }
        isUsing = uses
        if uses { meter.beginUse() } else { meter.endUse() }
    }
}
