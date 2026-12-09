import NowPlayingKit
import SapphireCore
import SwiftUI

/// The words of the song that's playing, line by line as they're sung. Adding it is what turns lyrics on: each
/// song's title, artist, album and length go to LRCLIB to find them.
public struct LyricsWidget: SapphireWidget {
    public struct Options: Codable, Equatable, Sendable {
        public init() {}
    }

    public static let kind = "lyrics"
    public static let displayName = "Lyrics"
    public static let symbol = "quote.bubble.fill"
    public static let color = Color.purple
    public static let sizes: [WidgetSize] = [.medium, .large]
    public static let defaultOptions = Options()
    public static let category = WidgetCategory.music
    public static let showsArtwork = true

    public static func onlineService(for options: Options) -> OnlineService? { .lyrics }
    public static let redactedSummary: String? = "Just “Playing”"

    public static func variants(for size: WidgetSize) -> [WidgetVariant] {
        size == .large
            ? [WidgetVariant("lines", "Lines"), WidgetVariant("cover", "Cover")]
            : [WidgetVariant("lines", "Lines"), WidgetVariant("focus", "Focus")]
    }

    /// The lines around `index` to show: one before it, and the rest after.
    static func window(around index: Int?, count: Int, lines: Int) -> Range<Int> {
        guard lines > 0 else { return 0..<0 }
        let first = max(0, (index ?? -1) - 1)
        let end = min(lines, first + count)
        return max(0, end - count)..<end
    }

    public static func makeView(options: Options, context: WidgetContext) -> some View {
        LyricsView(context: context)
    }
}

struct LyricsView: View {
    @Environment(NowPlayingState.self) private var state
    @Environment(\.isWidgetMonochrome) private var isMonochrome
    let context: WidgetContext

    private var isRedacted: Bool { context.privacy != .full }

    var body: some View {
        Group {
            if let snapshot = state.snapshot, !isRedacted {
                if context.variant == "cover" {
                    cover(snapshot)
                } else {
                    content(snapshot).padding(18)
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: snapshot == nil ? "music.note" : "waveform")
                        .font(.system(size: 30))
                    Text(snapshot == nil ? "Nothing playing" : "Playing")
                        .font(.system(size: 14, weight: .medium))
                }
                .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            state.beginUse()
            if !isRedacted { state.beginLyrics() }
        }
        .onDisappear {
            state.endUse()
            if !isRedacted { state.endLyrics() }
        }
        .onChange(of: isRedacted) { _, redacted in
            if redacted { state.endLyrics() } else { state.beginLyrics() }
        }
    }

    private var snapshot: NowPlayingSnapshot? { state.snapshot }

    /// `showsSong` names the song while there are no lyrics, unless the layout already does.
    @ViewBuilder
    private func content(_ snapshot: NowPlayingSnapshot, showsSong: Bool = true) -> some View {
        if let lyrics = state.lyrics {
            TimelineView(.explicit(lyrics.lineStarts(for: snapshot))) { timeline in
                let index = lyrics.currentIndex(for: snapshot, at: timeline.date)
                if context.variant == "focus" {
                    focus(lyrics, index: index, snapshot: snapshot)
                } else {
                    lines(lyrics, index: index, count: context.size == .large ? 7 : 4, fontSize: context.size == .large ? 19 : 16)
                }
            }
        } else if !showsSong {
            Text("♪")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        } else {
            // Before the lyrics arrive, or for a song LRCLIB doesn't have.
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: "music.note").font(.system(size: 22)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text(snapshot.title).font(.system(size: 17, weight: .semibold)).lineLimit(2)
                if let artist = snapshot.artist {
                    Text(artist).font(.system(size: 14)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    /// The current line bright, the one before and those after dimmed, sliding up as the song goes on.
    private func lines(_ lyrics: SyncedLyrics, index: Int?, count: Int, fontSize: CGFloat) -> some View {
        let shown = LyricsWidget.window(around: index, count: count, lines: lyrics.lines.count)
        return VStack(alignment: .leading, spacing: fontSize * 0.45) {
            if index == nil {
                Text("♪").font(.system(size: fontSize + 2, weight: .bold))
            }
            ForEach(shown, id: \.self) { line in
                Text(lyrics.displayText(of: line))
                    .font(.system(size: line == index ? fontSize + 2 : fontSize, weight: .bold))
                    .foregroundStyle(line == index ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .clipped()
        .animation(.easeInOut(duration: 0.35), value: index)
    }

    /// Just the line being sung, large, with the song underneath.
    private func focus(_ lyrics: SyncedLyrics, index: Int?, snapshot: NowPlayingSnapshot) -> some View {
        VStack(spacing: 8) {
            Spacer(minLength: 0)
            Text(lyrics.displayText(of: index))
                .font(.system(size: 22, weight: .bold))
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.7)
                .id(index)
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            Spacer(minLength: 0)
            Text([snapshot.title, snapshot.artist].compactMap { $0 }.joined(separator: " · "))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .animation(.easeInOut(duration: 0.3), value: index)
    }

    /// The artwork blurred behind the lines, like a full-screen player.
    private func cover(_ snapshot: NowPlayingSnapshot) -> some View {
        ZStack {
            if let artwork = state.artwork ?? state.appIcon {
                Image(nsImage: artwork)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: 30)
                    // An app's icon, for players that send no artwork, has a margin that would darken the edges.
                    .scaleEffect(state.artwork == nil ? AppIconArtwork.bleed : 1.3)
                    // Grey even when the cover keeps its colour: it's the widget's backdrop, not the cover.
                    .grayscale(isMonochrome ? 1 : 0)
                    .overlay(Color.black.opacity(0.35))
            } else {
                LinearGradient(colors: [Color(white: 0.3), Color(white: 0.1)], startPoint: .top, endPoint: .bottom)
            }
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Group {
                        if let artwork = state.artwork {
                            Image(nsImage: artwork).resizable().scaledToFill()
                        } else if let icon = state.appIcon {
                            AppIconArtwork(icon: icon, fillsWidget: false)
                        } else {
                            Color.white.opacity(0.15)
                        }
                    }
                    .frame(width: 40, height: 40)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(snapshot.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        if let artist = snapshot.artist {
                            Text(artist).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
                content(snapshot, showsSong: false)
            }
            .padding(18)
        }
        .clipped()
        .environment(\.colorScheme, .dark)
    }
}
