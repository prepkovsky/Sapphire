import NowPlayingKit
import SapphireCore
import SwiftUI

public struct NowPlayingWidget: SapphireWidget {
    public struct Options: Codable, Equatable, Sendable {
        /// Shows the line being sung on medium and large widgets. Off unless turned on: looking lyrics up sends each
        /// song's title, artist, album and length to LRCLIB.
        public var showsLyrics: Bool
        /// Disappears while no app has a song or video loaded. A paused one keeps it, so it can be played again.
        public var hidesWhenEmpty: Bool
        /// Little bars in a corner that bounce while something plays.
        public var showsPlayingBars: Bool

        public init(showsLyrics: Bool = false, hidesWhenEmpty: Bool = false, showsPlayingBars: Bool = true) {
            self.showsLyrics = showsLyrics
            self.hidesWhenEmpty = hidesWhenEmpty
            self.showsPlayingBars = showsPlayingBars
        }

        private enum CodingKeys: String, CodingKey {
            case showsLyrics, hidesWhenEmpty, showsPlayingBars
        }

        /// Missing keys take their defaults, so options saved before a setting existed still load.
        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            showsLyrics = try container.decodeIfPresent(Bool.self, forKey: .showsLyrics) ?? false
            hidesWhenEmpty = try container.decodeIfPresent(Bool.self, forKey: .hidesWhenEmpty) ?? false
            showsPlayingBars = try container.decodeIfPresent(Bool.self, forKey: .showsPlayingBars) ?? true
        }
    }

    /// How long a widget that hides when nothing is loaded waits after the last song goes, so it doesn't blink out
    /// in a gap between songs. When nothing was loaded as the widget appeared, it's hidden from the start.
    public static let emptyDelay: TimeInterval = 3

    public static let kind = "nowPlaying"
    public static let displayName = "Now Playing"
    public static let symbol = "music.note"
    public static let color = Color.pink
    public static let sizes: [WidgetSize] = [.medium, .large, .small]
    public static let defaultOptions = Options()
    public static let category = WidgetCategory.music
    public static let showsArtwork = true

    public static func onlineService(for options: Options) -> OnlineService? {
        options.showsLyrics ? .lyrics : nil
    }

    public static func offline(_ options: Options) -> Options? {
        var options = options
        options.showsLyrics = false
        return options
    }
    public static let redactedSummary: String? = "Just “Playing”"

    /// The ways the widget can be laid out. The names are stored in layout files, so they never change.
    enum Layout: String {
        case classic, artwork, controls, glow, minimal, cover, centered

        static func offered(at size: WidgetSize) -> [Layout] {
            switch size {
            case .small: [.classic, .artwork, .controls]
            case .medium, .wide: [.classic, .glow, .minimal]
            case .large: [.classic, .cover, .centered]
            }
        }

        var variant: WidgetVariant {
            switch self {
            case .classic: WidgetVariant(rawValue, "Classic")
            case .artwork: WidgetVariant(rawValue, "Artwork")
            case .controls: WidgetVariant(rawValue, "Controls")
            case .glow: WidgetVariant(rawValue, "Glow")
            case .minimal: WidgetVariant(rawValue, "Minimal")
            case .cover: WidgetVariant(rawValue, "Cover")
            case .centered: WidgetVariant(rawValue, "Centered")
            }
        }
    }

    public static func variants(for size: WidgetSize) -> [WidgetVariant] {
        Layout.offered(at: size).map(\.variant)
    }

    /// Whether a layout has room for the line being sung. Small widgets and the minimal layout don't.
    public static func hasRoomForLyrics(size: WidgetSize, variant: String) -> Bool {
        size != .small && Layout(rawValue: variant) != .minimal
    }

    public static func makeView(options: Options, context: WidgetContext) -> some View {
        NowPlayingView(options: options, context: context)
    }
}

struct NowPlayingView: View {
    @Environment(NowPlayingState.self) private var state
    @Environment(\.isWidgetMonochrome) private var isMonochrome
    let options: NowPlayingWidget.Options
    let context: WidgetContext

    private typealias Layout = NowPlayingWidget.Layout

    var body: some View {
        Group {
            if let snapshot = state.snapshot {
                content(snapshot)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: state.isAvailable ? "music.note" : "exclamationmark.triangle")
                        .font(.system(size: 30))
                    Text(state.isAvailable ? "Nothing playing" : "Now Playing isn't available")
                        .font(.system(size: 14, weight: .medium))
                        .multilineTextAlignment(.center)
                }
                .foregroundStyle(.secondary)
                .padding(14)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            state.beginUse()
            if showsLyrics { state.beginLyrics() }
        }
        .onDisappear {
            state.endUse()
            if showsLyrics { state.endLyrics() }
        }
        .onChange(of: showsLyrics) { _, shows in
            if shows { state.beginLyrics() } else { state.endLyrics() }
        }
        .background {
            if options.hidesWhenEmpty {
                HideReporter(hideAt: state.emptySince?.addingTimeInterval(NowPlayingWidget.emptyDelay))
            }
        }
    }

    private var layout: Layout {
        Layout(rawValue: context.variant) ?? .classic
    }

    @ViewBuilder
    private func content(_ snapshot: NowPlayingSnapshot) -> some View {
        switch (context.size, layout) {
        case (.small, .artwork): smallArtwork(snapshot)
        case (.small, .controls): smallControls(snapshot).padding(14)
        case (.small, _): small(snapshot).padding(14)
        case (.large, .cover): largeCover(snapshot)
        case (.large, .centered): onGlow(largeCentered(snapshot).padding(18))
        case (.large, _): large(snapshot).padding(14)
        case (_, .glow): onGlow(medium(snapshot).padding(14))
        case (_, .minimal): mediumMinimal(snapshot)
        default: medium(snapshot).padding(14)
        }
    }

    private var isRedacted: Bool { context.privacy != .full }

    /// The artwork, unless the lock screen hides what's playing.
    private var visibleArtwork: NSImage? { isRedacted ? nil : state.artwork }

    /// The playing app's icon, in place of artwork it didn't send. Hidden with the rest, as it tells which app it is.
    private var visibleAppIcon: NSImage? { isRedacted ? nil : state.appIcon }

    /// Only where the layout has room, and never when the lock screen hides what's playing.
    private var showsLyrics: Bool {
        options.showsLyrics && !isRedacted && NowPlayingWidget.hasRoomForLyrics(size: context.size, variant: context.variant)
    }

    // MARK: Small

    private func small(_ snapshot: NowPlayingSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                artwork(size: 64)
                Spacer(minLength: 0)
                playPause(snapshot, size: 22)
            }
            Spacer(minLength: 0)
            // The play button has the top corner here, so the bars sit beside the titles.
            HStack(alignment: .bottom, spacing: 6) {
                titles(snapshot, titleSize: 14, artistSize: 12)
                Spacer(minLength: 0)
                playingBars(snapshot, height: 12)
                    .padding(.bottom, 3)
            }
        }
    }

    /// The artwork fills the widget, with play and pause in a corner.
    private func smallArtwork(_ snapshot: NowPlayingSnapshot) -> some View {
        fullBleedArtwork
            .overlay(alignment: .bottomTrailing) {
                playPause(snapshot, size: 15)
                    .frame(width: 38, height: 38)
                    .background(.black.opacity(0.45), in: Circle())
                    .padding(10)
            }
            .overlay(alignment: .topTrailing) {
                playingBars(snapshot, height: 12, onPill: true)
                    .padding(10)
            }
            .environment(\.colorScheme, .dark)
    }

    /// No artwork: the song and every button.
    private func smallControls(_ snapshot: NowPlayingSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 6) {
                titles(snapshot, titleSize: 15, artistSize: 13, titleLines: 2)
                Spacer(minLength: 0)
                playingBars(snapshot, height: 12)
                    .padding(.top, 3)
            }
            Spacer(minLength: 6)
            ProgressBar(snapshot: snapshot, showsTimes: false, onSeek: seek(snapshot))
                .padding(.bottom, 2)
            controls(snapshot, size: 18)
        }
    }

    // MARK: Medium

    /// The progress bar sits just above the buttons, leaving the room above it for the titles and lyrics.
    private func medium(_ snapshot: NowPlayingSnapshot) -> some View {
        HStack(spacing: 14) {
            artwork(size: nil)
                .shadow(color: .black.opacity(layout == .glow ? 0.3 : 0), radius: 10, y: 4)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 8) {
                    titles(snapshot, titleSize: 16, artistSize: 14)
                    Spacer(minLength: 0)
                    playingBars(snapshot, height: 14)
                        .padding(.top, 3)
                }
                if showsLyrics {
                    Spacer(minLength: 4)
                    CurrentLyricView(lyrics: state.lyrics, snapshot: snapshot, fontSize: 14, showsNextLine: false)
                }
                Spacer(minLength: 6)
                ProgressBar(snapshot: snapshot, showsTimes: false, onSeek: seek(snapshot))
                    .padding(.bottom, 4)
                controls(snapshot, size: 20)
            }
        }
    }

    /// One row: a small cover, the song and the main buttons, with the progress along the bottom.
    private func mediumMinimal(_ snapshot: NowPlayingSnapshot) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            HStack(spacing: 14) {
                artwork(size: 64)
                titles(snapshot, titleSize: 17, artistSize: 14)
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    playPause(snapshot, size: 22)
                    if snapshot.supportedCommands.contains(.nextTrack) {
                        button("forward.fill", .nextTrack, size: 18)
                    }
                }
            }
            Spacer(minLength: 0)
            ProgressBar(snapshot: snapshot, showsTimes: false, onSeek: seek(snapshot))
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .overlay(alignment: .topTrailing) {
            playingBars(snapshot, height: 14)
                .padding(.top, 14)
                .padding(.trailing, 18)
        }
    }

    // MARK: Large

    private func large(_ snapshot: NowPlayingSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                artwork(size: showsLyrics ? 112 : 132)
                Spacer(minLength: 0)
                playingBars(snapshot, height: 16)
            }
            Spacer(minLength: 10)
            titles(snapshot, titleSize: 18, artistSize: 15)
            if showsLyrics {
                Spacer(minLength: 8)
                CurrentLyricView(lyrics: state.lyrics, snapshot: snapshot, fontSize: 16, showsNextLine: true)
            }
            Spacer(minLength: 10)
            ProgressBar(snapshot: snapshot, showsTimes: true, onSeek: seek(snapshot))
                .padding(.bottom, 6)
            controls(snapshot, size: 26)
        }
    }

    /// The artwork fills the widget, with the song and buttons over a shade at the bottom.
    private func largeCover(_ snapshot: NowPlayingSnapshot) -> some View {
        fullBleedArtwork
            .overlay {
                LinearGradient(stops: [.init(color: .clear, location: 0.3), .init(color: .black.opacity(0.8), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 0) {
                    titles(snapshot, titleSize: 19, artistSize: 15)
                    if showsLyrics {
                        CurrentLyricView(lyrics: state.lyrics, snapshot: snapshot, fontSize: 15, showsNextLine: false)
                            .padding(.top, 8)
                    }
                    ProgressBar(snapshot: snapshot, showsTimes: false, onSeek: seek(snapshot))
                        .padding(.top, 10)
                        .padding(.bottom, 2)
                    controls(snapshot, size: 24)
                }
                .padding(16)
            }
            .overlay(alignment: .topTrailing) {
                playingBars(snapshot, height: 16, onPill: true)
                    .padding(14)
            }
            .environment(\.colorScheme, .dark)
    }

    /// Everything centred under the artwork, like the player on an iPhone.
    private func largeCentered(_ snapshot: NowPlayingSnapshot) -> some View {
        VStack(spacing: 0) {
            artwork(size: showsLyrics ? 116 : 150)
                .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
            titles(snapshot, titleSize: 18, artistSize: 15, alignment: .center)
                .padding(.top, 14)
            if showsLyrics {
                CurrentLyricView(lyrics: state.lyrics, snapshot: snapshot, fontSize: 15, showsNextLine: false, alignment: .center)
                    .padding(.top, 8)
            }
            Spacer(minLength: 8)
            ProgressBar(snapshot: snapshot, showsTimes: true, onSeek: seek(snapshot))
                .padding(.bottom, 4)
            controls(snapshot, size: 26)
        }
        .frame(maxWidth: .infinity)
        .overlay(alignment: .topTrailing) {
            playingBars(snapshot, height: 16)
        }
    }

    // MARK: Parts

    /// Puts a layout on the artwork's colours, blurred until nothing else is left of it. Without artwork, it stays
    /// on the widget's own background.
    @ViewBuilder
    private func onGlow(_ content: some View) -> some View {
        if let image = visibleArtwork ?? visibleAppIcon {
            content
                .background {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                        // An icon's own margin would darken the edges.
                        .scaleEffect(visibleArtwork == nil ? AppIconArtwork.bleed : 1)
                        .blur(radius: 50, opaque: true)
                        .saturation(1.4)
                        // Grey even when the cover keeps its colour: it's the widget's backdrop, not the cover.
                        .grayscale(isMonochrome ? 1 : 0)
                        .overlay(Color.black.opacity(0.3))
                        .allowsHitTesting(false)
                }
                .environment(\.colorScheme, .dark)
        } else {
            content
        }
    }

    /// The bouncing bars, if they're turned on. `onPill` sits them on a dark pill, for layouts that put them over
    /// the artwork, which may be light.
    @ViewBuilder
    private func playingBars(_ snapshot: NowPlayingSnapshot, height: CGFloat, onPill: Bool = false) -> some View {
        if options.showsPlayingBars {
            if onPill {
                PlayingBars(isPlaying: snapshot.isPlaying, height: height)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 6)
                    .background(.black.opacity(0.4), in: Capsule())
            } else {
                PlayingBars(isPlaying: snapshot.isPlaying, height: height)
            }
        }
    }

    /// The artwork filling the whole widget, cropped to fit.
    private var fullBleedArtwork: some View {
        Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                if let image = visibleArtwork {
                    Image(nsImage: image).resizable().scaledToFill()
                } else if let icon = visibleAppIcon {
                    AppIconArtwork(icon: icon, fillsWidget: true)
                } else {
                    ZStack {
                        LinearGradient(colors: [Color(white: 0.3), Color(white: 0.12)], startPoint: .top, endPoint: .bottom)
                        Image(systemName: "music.note").font(.system(size: 44)).foregroundStyle(.white.opacity(0.5))
                    }
                }
            }
            .clipped()
    }

    /// Lets the progress bar be dragged when the player accepts a new position and the track isn't hidden.
    private func seek(_ snapshot: NowPlayingSnapshot) -> ((TimeInterval) async -> Void)? {
        guard snapshot.canSeek, !isRedacted else { return nil }
        return { await state.seek(to: $0) }
    }

    /// `nil` fills the height available.
    @ViewBuilder
    private func artwork(size: CGFloat?) -> some View {
        Group {
            if let image = visibleArtwork {
                Image(nsImage: image).resizable().scaledToFill()
            } else if let icon = visibleAppIcon {
                AppIconArtwork(icon: icon, fillsWidget: false)
            } else {
                ZStack {
                    Color.primary.opacity(0.12)
                    Image(systemName: "music.note").font(.system(size: 26)).foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: size, height: size)
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func titles(_ snapshot: NowPlayingSnapshot, titleSize: CGFloat, artistSize: CGFloat, titleLines: Int = 1,
                        alignment: HorizontalAlignment = .leading) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(isRedacted ? "Playing" : snapshot.title)
                .font(.system(size: titleSize, weight: .semibold))
                .lineLimit(titleLines)
            if !isRedacted, let artist = snapshot.artist {
                Text(artist)
                    .font(.system(size: artistSize, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .multilineTextAlignment(alignment == .center ? .center : .leading)
    }

    private func controls(_ snapshot: NowPlayingSnapshot, size: CGFloat) -> some View {
        HStack {
            Spacer(minLength: 0)
            if snapshot.supportedCommands.contains(.previousTrack) {
                button("backward.fill", .previousTrack, size: size * 0.8)
                Spacer(minLength: 0)
            }
            playPause(snapshot, size: size)
            if snapshot.supportedCommands.contains(.nextTrack) {
                Spacer(minLength: 0)
                button("forward.fill", .nextTrack, size: size * 0.8)
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func playPause(_ snapshot: NowPlayingSnapshot, size: CGFloat) -> some View {
        let wanted: PlaybackCommand = snapshot.isPlaying ? .pause : .play
        let commands = snapshot.supportedCommands
        if let command = commands.contains(wanted) ? wanted : (commands.contains(.togglePlayPause) ? .togglePlayPause : nil) {
            button(snapshot.isPlaying ? "pause.fill" : "play.fill", command, size: size)
        }
    }

    private func button(_ symbol: String, _ command: PlaybackCommand, size: CGFloat) -> some View {
        Button {
            Task { await state.send(command) }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: size))
                .frame(width: size * 1.6, height: size * 1.4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Hides the widget from `hideAt` on, redrawing only at that moment rather than on a timer. `nil` keeps it shown.
/// The playing app's icon where its artwork would be, for players that don't send any.
struct AppIconArtwork: View {
    let icon: NSImage
    /// Over a wash of the icon's own colours, for artwork that fills the widget, rather than on a plain tile.
    let fillsWidget: Bool

    /// How far a blurred icon is scaled up, so its transparent margin doesn't show at the edges.
    static let bleed: CGFloat = 1.6

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                if fillsWidget {
                    Image(nsImage: icon)
                        .resizable()
                        .scaledToFill()
                        .scaleEffect(Self.bleed)
                        .blur(radius: 40, opaque: true)
                        .saturation(1.3)
                        .overlay(Color.black.opacity(0.3))
                } else {
                    Color.primary.opacity(0.12)
                }
                // App icons have a margin of their own, so the tile needs little more.
                Image(nsImage: icon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: side * (fillsWidget ? 0.42 : 0.86), height: side * (fillsWidget ? 0.42 : 0.86))
                    .shadow(color: .black.opacity(fillsWidget ? 0.3 : 0), radius: 10, y: 4)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .accessibilityHidden(true)
    }
}

private struct HideReporter: View {
    let hideAt: Date?

    var body: some View {
        TimelineView(.explicit(hideAt.map { [$0] } ?? [])) { context in
            Color.clear.widgetHidden(hideAt.map { max(context.date, .now) >= $0 } ?? false)
        }
    }
}

/// The line being sung. It redraws only when a line starts, at times worked out from the last update, rather than
/// on a timer. Shows nothing until lyrics are found.
struct CurrentLyricView: View {
    let lyrics: SyncedLyrics?
    let snapshot: NowPlayingSnapshot
    let fontSize: CGFloat
    let showsNextLine: Bool
    var alignment: HorizontalAlignment = .leading

    var body: some View {
        if let lyrics {
            TimelineView(.explicit(lyrics.lineStarts(for: snapshot))) { context in
                let index = lyrics.currentIndex(for: snapshot, at: context.date)
                VStack(alignment: alignment, spacing: 4) {
                    Text(text(of: index, in: lyrics))
                        .font(.system(size: fontSize, weight: .semibold))
                        .lineLimit(2)
                        .id(index)
                        .transition(.opacity)
                    if showsNextLine {
                        Text(text(of: index.map { $0 + 1 } ?? 0, in: lyrics))
                            .font(.system(size: fontSize * 0.85, weight: .semibold))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
                .multilineTextAlignment(alignment == .center ? .center : .leading)
                .animation(.easeInOut(duration: 0.25), value: index)
            }
        }
    }

    private func text(of index: Int?, in lyrics: SyncedLyrics) -> String {
        lyrics.displayText(of: index)
    }
}

extension SyncedLyrics {
    /// Lines light up this much early, so they appear as they're sung rather than just after.
    static let lead: TimeInterval = 0.2

    /// Now, then the moment each upcoming line starts, while playing.
    func lineStarts(for snapshot: NowPlayingSnapshot) -> [Date] {
        let now = Date.now
        guard snapshot.isPlaying, let elapsed = snapshot.elapsed(at: now) else { return [now] }
        return [now] + lines
            .filter { $0.time - Self.lead > elapsed }
            .map { now.addingTimeInterval(($0.time - Self.lead - elapsed) / snapshot.playbackRate) }
    }

    func currentIndex(for snapshot: NowPlayingSnapshot, at date: Date) -> Int? {
        index(at: (snapshot.elapsed(at: date) ?? 0) + Self.lead)
    }

    /// A note before the first line and for instrumental parts, which have empty lines; nothing after the last.
    func displayText(of index: Int?) -> String {
        guard let index, lines.indices.contains(index) else { return index == nil ? "♪" : "" }
        let text = lines[index].text
        return text.isEmpty ? "♪" : text
    }
}

/// Playback position, counted forward from the last update. Redraws once a second only while playing.
/// With `onSeek`, it can be dragged to move through the song.
///
/// The bar stays one view whatever it's doing, and only its schedule changes: swapping in another view when a drag
/// starts would cancel the drag, and the seek would never be sent.
struct ProgressBar: View {
    let snapshot: NowPlayingSnapshot
    let showsTimes: Bool
    var onSeek: ((TimeInterval) async -> Void)?

    /// Where the bar is being dragged to, from 0 to 1. Clears itself when the drag ends or is cut short.
    @GestureState private var dragging: Double?
    /// Where it was dropped, shown until the player has been asked to go there.
    @State private var seeking: Double?

    var body: some View {
        if let duration = snapshot.duration, duration > 0, snapshot.elapsed != nil {
            let held = dragging ?? seeking
            TimelineView(PlaybackSchedule(isRunning: snapshot.isPlaying && held == nil)) { context in
                bar(at: held.map { $0 * duration } ?? snapshot.elapsed(at: context.date) ?? 0, duration: duration)
            }
        }
    }

    private func bar(at elapsed: TimeInterval, duration: TimeInterval) -> some View {
        VStack(spacing: 4) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(.primary.opacity(0.2))
                    Capsule().fill(.primary).frame(width: proxy.size.width * min(max(elapsed / duration, 0), 1))
                }
                .frame(height: dragging == nil ? 4 : 7)
                // A taller strip than the bar itself, so it's easy to grab.
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(scrub(width: proxy.size.width, duration: duration), including: onSeek == nil ? .none : .all)
            }
            .frame(height: 14)
            if showsTimes {
                HStack {
                    Text(Self.time(elapsed))
                    Spacer()
                    Text("−" + Self.time(max(duration - elapsed, 0)))
                }
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
            }
        }
        .animation(.easeOut(duration: 0.15), value: dragging == nil)
    }

    private func scrub(width: CGFloat, duration: TimeInterval) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($dragging) { drag, dragging, _ in
                dragging = Self.fraction(of: drag.location.x, in: width)
            }
            .onEnded { drag in
                guard let onSeek else { return }
                let fraction = Self.fraction(of: drag.location.x, in: width)
                seeking = fraction
                Task {
                    // The state shows the new position as soon as it's asked, before the player answers.
                    await onSeek(fraction * duration)
                    seeking = nil
                }
            }
    }

    nonisolated static func fraction(of x: CGFloat, in width: CGFloat) -> Double {
        width > 0 ? min(max(Double(x / width), 0), 1) : 0
    }

    private static func time(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}

/// Every second while `isRunning`; otherwise only the moment it starts, so a paused bar never redraws.
struct PlaybackSchedule: TimelineSchedule, Sendable {
    let isRunning: Bool

    func entries(from startDate: Date, mode: TimelineScheduleMode) -> UnfoldFirstSequence<Date> {
        let isRunning = isRunning
        return sequence(first: startDate) { isRunning ? $0.addingTimeInterval(1) : nil }
    }
}
