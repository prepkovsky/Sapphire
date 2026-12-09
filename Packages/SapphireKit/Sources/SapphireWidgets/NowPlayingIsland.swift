import AppKit
import NowPlayingKit
import SapphireCore
import SwiftUI

/// Now Playing as an island floating at the top of the screen: the artwork, the song and its artist, the line being
/// sung if lyrics are on, how far along it is, and a chart of its bass, with buttons to go back, play or pause, and
/// skip. Clicking anywhere else opens the app that's playing; dragging from there moves the island.
///
/// It's drawn in a theme of its own, as widgets are in their surface's: background and tint, corners, shadow, font
/// and monochrome (`IslandCard`). Text turns dark on a light tint.
public struct NowPlayingIsland: View {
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
    /// Shows the pinned note instead, from the blue button in the corner; `nil` while there's none.
    let onSwitch: (() -> Void)?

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

    public init(theme: Theme = NowPlayingIsland.standardTheme, showsBassChart: Bool, showsLyrics: Bool = false,
                offersLyrics: Bool = true, previewLyric: String? = nil, isPreview: Bool = false, isMoved: Bool = false,
                onOpen: @escaping () -> Void = {}, onLyrics: @escaping () -> Void = {},
                onDrag: @escaping (IslandDrag) -> Void = { _ in }, onPutBack: @escaping () -> Void = {},
                onSwitch: (() -> Void)? = nil) {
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
        self.onSwitch = onSwitch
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
        IslandCard(theme: theme, isPreview: isPreview, isMoved: isMoved, onOpen: onOpen, onDrag: onDrag,
                   onPutBack: onPutBack, switchLabel: Self.switchLabel, onSwitch: onSwitch, showsArtwork: true) { background in
            content(on: background)
        }
    }

    /// What the blue button in the corner says it does.
    public static let switchLabel = "Show Pinned Note"

    /// What the island shows inside its card, for a card shared with the other island (`IslandCard`).
    public func content(on background: WidgetBackground) -> some View {
        NowPlayingIslandContent(island: self, background: background)
    }

    var isShowingLyrics: Bool { showsLyrics && offersLyrics }
}

/// The artwork, the song, the controls and the bass chart, on the island's card.
struct NowPlayingIslandContent: View {
    @Environment(NowPlayingState.self) private var state
    @Environment(ThemeColors.self) private var colors

    let island: NowPlayingIsland
    /// The card's, as drawn, for the bass chart's colour.
    let background: WidgetBackground

    /// What's shown while the song changes, when there's briefly nothing playing, so the island doesn't blink.
    @State private var lastSnapshot: NowPlayingSnapshot?
    @State private var isUsingLyrics = false

    var body: some View {
        ZStack {
            if let snapshot = state.snapshot ?? lastSnapshot ?? (island.isPreview ? NowPlayingIsland.sample : nil) {
                content(snapshot)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: appName.map { "Open \($0)" } ?? "Open") { island.onOpen() }
        .accessibilityLabel(accessibilityLabel)
        // Its window fades it in and out (`IslandHost`), shadow and all.
        .onAppear { lastSnapshot = state.snapshot }
        .onChange(of: state.snapshot) { _, snapshot in
            if let snapshot { lastSnapshot = snapshot }
        }
        .onAppear { useLyrics(looksUpLyrics) }
        .onDisappear { useLyrics(false) }
        .onChange(of: looksUpLyrics) { _, looksUp in useLyrics(looksUp) }
    }

    private var isShowingLyrics: Bool { island.isShowingLyrics }

    private var looksUpLyrics: Bool { isShowingLyrics && island.previewLyric == nil && !island.isPreview }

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
                    .modifier(HuggingWidth(maximum: isShowingLyrics ? NowPlayingIsland.titleWidthBesideLyrics : .infinity))
                    .layoutPriority(1)
                    if isShowingLyrics {
                        // A preview shows lyrics the island already found, but never looks any up.
                        IslandLyric(lyrics: state.lyrics, snapshot: snapshot, preview: island.previewLyric)
                            .padding(.leading, NowPlayingIsland.lyricsGap)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Spacer(minLength: 0)
                    }
                    // Over the lyrics button, in its column.
                    if island.offersLyrics { bassChart(snapshot) }
                }
                HStack(spacing: 10) {
                    controls(snapshot)
                    IslandProgress(snapshot: snapshot)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if island.offersLyrics { lyricsButton }
                }
            }
            // Without the button under it, in the middle of the island's height rather than over an empty space.
            if !island.offersLyrics { bassChart(snapshot) }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func bassChart(_ snapshot: NowPlayingSnapshot) -> some View {
        BassChart(isPlaying: snapshot.isPlaying, listens: island.showsBassChart, color: chartColor, isPreview: island.isPreview)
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

    /// Apple Music's lyrics symbol, filled while they show. Small and in the times' colour, so it doesn't stand out,
    /// and as wide as the bass chart, so it sits under it.
    private var lyricsButton: some View {
        Button(action: island.onLyrics) {
            Image(systemName: island.showsLyrics ? "quote.bubble.fill" : "quote.bubble")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(island.showsLyrics ? .primary : .secondary)
                .frame(width: BassChart.size.width, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(IslandControlStyle())
        .help(island.showsLyrics ? "Hide Lyrics" : "Show Lyrics, from LRCLIB")
        .accessibilityLabel(island.showsLyrics ? "Hide Lyrics" : "Show Lyrics")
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
        guard !island.theme.isMonochrome, let tint = colors.color(ofArtwork: state.artwork) else { return text }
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
