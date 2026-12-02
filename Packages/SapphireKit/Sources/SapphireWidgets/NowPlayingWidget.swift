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

        public init(showsLyrics: Bool = false, hidesWhenEmpty: Bool = false) {
            self.showsLyrics = showsLyrics
            self.hidesWhenEmpty = hidesWhenEmpty
        }

        private enum CodingKeys: String, CodingKey {
            case showsLyrics, hidesWhenEmpty
        }

        /// Missing keys take their defaults, so options saved before a setting existed still load.
        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            showsLyrics = try container.decodeIfPresent(Bool.self, forKey: .showsLyrics) ?? false
            hidesWhenEmpty = try container.decodeIfPresent(Bool.self, forKey: .hidesWhenEmpty) ?? false
        }
    }

    /// How long a widget that hides when nothing is loaded waits after the last song goes, so it doesn't blink out
    /// in a gap between songs. When nothing was loaded as the widget appeared, it's hidden from the start.
    public static let emptyDelay: TimeInterval = 3

    public static let kind = "nowPlaying"
    public static let displayName = "Now Playing"
    public static let symbol = "music.note"
    public static let sizes: [WidgetSize] = [.medium, .large, .small]
    public static let defaultOptions = Options()

    public static func makeView(options: Options, context: WidgetContext) -> some View {
        NowPlayingView(options: options, context: context)
    }
}

struct NowPlayingView: View {
    @Environment(NowPlayingState.self) private var state
    let options: NowPlayingWidget.Options
    let context: WidgetContext

    var body: some View {
        Group {
            if let snapshot = state.snapshot {
                switch context.size {
                case .small: small(snapshot)
                case .large: large(snapshot)
                case .medium, .wide: medium(snapshot)
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: state.isAvailable ? "music.note" : "exclamationmark.triangle")
                        .font(.system(size: 30))
                    Text(state.isAvailable ? "Nothing playing" : "Now Playing isn't available")
                        .font(.system(size: 14, weight: .medium))
                        .multilineTextAlignment(.center)
                }
                .foregroundStyle(.white.opacity(0.6))
            }
        }
        .padding(14)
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

    private var isRedacted: Bool { context.privacy != .full }

    /// Never on small widgets, which have no room, nor when the lock screen hides what's playing.
    private var showsLyrics: Bool {
        options.showsLyrics && context.size != .small && !isRedacted
    }

    private func small(_ snapshot: NowPlayingSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                artwork(size: 64)
                Spacer(minLength: 0)
                playPause(snapshot, size: 22)
            }
            Spacer(minLength: 0)
            titles(snapshot, titleSize: 14, artistSize: 12)
        }
    }

    /// The progress bar sits just above the buttons, leaving the room above it for the titles and lyrics.
    private func medium(_ snapshot: NowPlayingSnapshot) -> some View {
        HStack(spacing: 14) {
            artwork(size: nil)
            VStack(alignment: .leading, spacing: 0) {
                titles(snapshot, titleSize: 16, artistSize: 14)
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

    private func large(_ snapshot: NowPlayingSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                artwork(size: showsLyrics ? 112 : 132)
                Spacer(minLength: 0)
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

    /// Lets the progress bar be dragged when the player accepts a new position and the track isn't hidden.
    private func seek(_ snapshot: NowPlayingSnapshot) -> ((TimeInterval) async -> Void)? {
        guard snapshot.canSeek, !isRedacted else { return nil }
        return { await state.seek(to: $0) }
    }

    /// `nil` fills the height available.
    @ViewBuilder
    private func artwork(size: CGFloat?) -> some View {
        Group {
            if !isRedacted, let image = state.artwork {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    Color.white.opacity(0.12)
                    Image(systemName: "music.note").font(.system(size: 26)).foregroundStyle(.white.opacity(0.6))
                }
            }
        }
        .frame(width: size, height: size)
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func titles(_ snapshot: NowPlayingSnapshot, titleSize: CGFloat, artistSize: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(isRedacted ? "Playing" : snapshot.title)
                .font(.system(size: titleSize, weight: .semibold))
                .lineLimit(1)
            if !isRedacted, let artist = snapshot.artist {
                Text(artist)
                    .font(.system(size: artistSize, weight: .medium))
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(1)
            }
        }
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

    /// Lines light up this much early, so they appear as they're sung rather than just after.
    private static let lead: TimeInterval = 0.2

    var body: some View {
        if let lyrics {
            TimelineView(.explicit(lineStarts(lyrics))) { context in
                let index = lyrics.index(at: (snapshot.elapsed(at: context.date) ?? 0) + Self.lead)
                VStack(alignment: .leading, spacing: 4) {
                    Text(text(of: index, in: lyrics))
                        .font(.system(size: fontSize, weight: .semibold))
                        .lineLimit(2)
                        .id(index)
                        .transition(.opacity)
                    if showsNextLine {
                        Text(text(of: index.map { $0 + 1 } ?? 0, in: lyrics))
                            .font(.system(size: fontSize * 0.85, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.4))
                            .lineLimit(1)
                    }
                }
                .animation(.easeInOut(duration: 0.25), value: index)
            }
        }
    }

    /// Now, then the moment each upcoming line starts, while playing.
    private func lineStarts(_ lyrics: SyncedLyrics) -> [Date] {
        let now = Date.now
        guard snapshot.isPlaying, let elapsed = snapshot.elapsed(at: now) else { return [now] }
        return [now] + lyrics.lines
            .filter { $0.time - Self.lead > elapsed }
            .map { now.addingTimeInterval(($0.time - Self.lead - elapsed) / snapshot.playbackRate) }
    }

    /// A note before the first line and for instrumental parts, which have empty lines; nothing after the last.
    private func text(of index: Int?, in lyrics: SyncedLyrics) -> String {
        guard let index, lyrics.lines.indices.contains(index) else { return index == nil ? "♪" : "" }
        let text = lyrics.lines[index].text
        return text.isEmpty ? "♪" : text
    }
}

/// Playback position, counted forward from the last update. Redraws once a second only while playing.
/// With `onSeek`, it can be dragged to move through the song.
struct ProgressBar: View {
    let snapshot: NowPlayingSnapshot
    let showsTimes: Bool
    var onSeek: ((TimeInterval) async -> Void)?

    /// Where the bar is being dragged to, from 0 to 1.
    @State private var scrubbing: Double?

    var body: some View {
        if let duration = snapshot.duration, duration > 0, snapshot.elapsed != nil {
            if let scrubbing {
                bar(at: scrubbing * duration, duration: duration)
            } else if snapshot.isPlaying {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    bar(at: snapshot.elapsed(at: context.date) ?? 0, duration: duration)
                }
            } else {
                bar(at: snapshot.elapsed(at: .now) ?? 0, duration: duration)
            }
        }
    }

    private func bar(at elapsed: TimeInterval, duration: TimeInterval) -> some View {
        VStack(spacing: 4) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.2))
                    Capsule().fill(.white).frame(width: proxy.size.width * min(max(elapsed / duration, 0), 1))
                }
                .frame(height: scrubbing == nil ? 4 : 7)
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
                .foregroundStyle(.white.opacity(0.6))
            }
        }
        .animation(.easeOut(duration: 0.15), value: scrubbing == nil)
    }

    private func scrub(width: CGFloat, duration: TimeInterval) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { drag in
                scrubbing = width > 0 ? min(max(drag.location.x / width, 0), 1) : 0
            }
            .onEnded { _ in
                guard let fraction = scrubbing, let onSeek else { return }
                Task {
                    // The state shows the new position as soon as it's asked, before the player answers.
                    await onSeek(fraction * duration)
                    scrubbing = nil
                }
            }
    }

    private static func time(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}
