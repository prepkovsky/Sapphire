#if DEBUG
import NowPlayingKit
import SwiftUI

struct NowPlayingTestView: View {
    static let size = CGSize(width: 480, height: 300)
    let test: NowPlayingTest

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let snapshot = test.snapshot {
                HStack(alignment: .top, spacing: 16) {
                    artwork
                    details(snapshot)
                }
                controls(snapshot)
            } else {
                ContentUnavailableView(
                    "Nothing playing",
                    systemImage: "music.note",
                    description: Text("Play something in Spotify, Music, a browser or a video player.")
                )
                .frame(height: 180)
            }
            Spacer(minLength: 0)
            Divider()
            HStack {
                Text(test.status)
                Spacer()
                Text("\(test.updateCount) updates")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(width: Self.size.width, height: Self.size.height)
    }

    private var artwork: some View {
        Group {
            if let image = test.artwork {
                Image(nsImage: image).resizable().scaledToFit()
            } else {
                Image(systemName: "photo").font(.largeTitle).foregroundStyle(.tertiary)
            }
        }
        .frame(width: 120, height: 120)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func details(_ snapshot: NowPlayingSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(snapshot.title).font(.title3.bold()).lineLimit(2)
            Text(snapshot.artist ?? "No artist").foregroundStyle(snapshot.artist == nil ? .tertiary : .primary)
            Text(snapshot.album ?? "No album").foregroundStyle(snapshot.album == nil ? .tertiary : .secondary)
            Text("\(snapshot.sourceBundleID ?? "Unknown app")\(test.artworkPixels.map { " · artwork \($0)" } ?? "")")
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            // 1 Hz is enough to check the extrapolated position against the player's own.
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let elapsed = snapshot.elapsed(at: context.date)
                VStack(alignment: .leading, spacing: 4) {
                    if let elapsed, let duration = snapshot.duration {
                        ProgressView(value: elapsed, total: duration)
                    }
                    Text("\(time(elapsed)) / \(time(snapshot.duration)) · rate \(snapshot.playbackRate.formatted())")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func controls(_ snapshot: NowPlayingSnapshot) -> some View {
        let commands = snapshot.supportedCommands
        let playPause: PlaybackCommand = snapshot.isPlaying ? .pause : .play
        let canSeek = snapshot.elapsed != nil
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                button("Previous", "backward.fill", .previousTrack, enabled: commands.contains(.previousTrack))
                button(snapshot.isPlaying ? "Pause" : "Play", snapshot.isPlaying ? "pause.fill" : "play.fill", playPause,
                       enabled: commands.contains(playPause))
                button("Next", "forward.fill", .nextTrack, enabled: commands.contains(.nextTrack))
                Spacer()
                Button("−15 s") { test.skip(by: -15) }.disabled(!canSeek)
                Button("+15 s") { test.skip(by: 15) }.disabled(!canSeek)
            }
            Text("Supports: \(commands.map(\.rawValue).sorted().joined(separator: ", ").nilIfEmpty ?? "none reported")")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func button(_ title: String, _ symbol: String, _ command: PlaybackCommand, enabled: Bool) -> some View {
        Button(title, systemImage: symbol) { test.send(command) }
            .labelStyle(.iconOnly)
            .help(title)
            .disabled(!enabled)
    }

    private func time(_ seconds: TimeInterval?) -> String {
        guard let seconds else { return "–:––" }
        return Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
#endif
