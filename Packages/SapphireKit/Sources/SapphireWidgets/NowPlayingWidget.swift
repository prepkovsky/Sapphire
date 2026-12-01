import NowPlayingKit
import SapphireCore
import SwiftUI

public struct NowPlayingWidget: SapphireWidget {
    public struct Options: Codable, Equatable, Sendable {
        public init() {}
    }

    public static let kind = "nowPlaying"
    public static let displayName = "Now Playing"
    public static let symbol = "music.note"
    public static let sizes: [WidgetSize] = [.medium, .large, .small]
    public static let defaultOptions = Options()

    public static func makeView(options: Options, context: WidgetContext) -> some View {
        NowPlayingView(context: context)
    }
}

struct NowPlayingView: View {
    @Environment(NowPlayingState.self) private var state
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
        .onAppear { state.beginUse() }
        .onDisappear { state.endUse() }
    }

    private var isRedacted: Bool { context.privacy != .full }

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

    private func medium(_ snapshot: NowPlayingSnapshot) -> some View {
        HStack(spacing: 14) {
            artwork(size: nil)
            VStack(alignment: .leading, spacing: 0) {
                titles(snapshot, titleSize: 16, artistSize: 14)
                Spacer(minLength: 6)
                ProgressBar(snapshot: snapshot, showsTimes: false)
                Spacer(minLength: 6)
                controls(snapshot, size: 20)
            }
        }
    }

    private func large(_ snapshot: NowPlayingSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                artwork(size: 132)
                Spacer(minLength: 0)
            }
            Spacer(minLength: 10)
            titles(snapshot, titleSize: 18, artistSize: 15)
            Spacer(minLength: 10)
            ProgressBar(snapshot: snapshot, showsTimes: true)
            Spacer(minLength: 10)
            controls(snapshot, size: 26)
        }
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

/// Playback position, counted forward from the last update. Redraws once a second only while playing.
struct ProgressBar: View {
    let snapshot: NowPlayingSnapshot
    let showsTimes: Bool

    var body: some View {
        if snapshot.duration != nil, snapshot.elapsed != nil {
            if snapshot.isPlaying {
                TimelineView(.periodic(from: .now, by: 1)) { bar(at: $0.date) }
            } else {
                bar(at: .now)
            }
        }
    }

    private func bar(at date: Date) -> some View {
        let duration = snapshot.duration ?? 0
        let elapsed = snapshot.elapsed(at: date) ?? 0
        return VStack(spacing: 4) {
            GeometryReader { proxy in
                Capsule()
                    .fill(.white.opacity(0.2))
                    .overlay(alignment: .leading) {
                        Capsule().fill(.white).frame(width: proxy.size.width * (duration > 0 ? elapsed / duration : 0))
                    }
            }
            .frame(height: 4)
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
    }

    private static func time(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}
