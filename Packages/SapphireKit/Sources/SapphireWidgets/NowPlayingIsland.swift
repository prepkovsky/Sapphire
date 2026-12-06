import AppKit
import NowPlayingKit
import SapphireCore
import SwiftUI

/// Now Playing as an island floating at the top of the screen: the artwork, the song and its artist, the line being
/// sung if lyrics are on, how far along it is, and a chart of its bass, with buttons to go back, play or pause, and
/// skip. Clicking anywhere else opens the app that's playing.
public struct NowPlayingIsland: View {
    @Environment(NowPlayingState.self) private var state
    @Environment(ThemeColors.self) private var colors
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Real bass levels rather than decorative bars, once Settings has asked macOS.
    let showsBassChart: Bool
    /// The line being sung, looked up on LRCLIB, beside the title. The island is wider for it (`size(showsLyrics:)`).
    let showsLyrics: Bool
    /// Shown in place of looked-up lyrics, which aren't looked up then, for drawing the island without asking LRCLIB.
    let previewLyric: String?
    let onOpen: () -> Void

    /// What's shown while the song changes, when there's briefly nothing playing, so the island doesn't blink.
    @State private var lastSnapshot: NowPlayingSnapshot?
    @State private var hasAppeared = false
    @State private var isHovered = false
    @State private var isUsingLyrics = false

    public static let cornerRadius: CGFloat = 22
    /// How wide the title and artist may be beside the lyrics, so the lyrics start in the same place for every song.
    static let titleWidthBesideLyrics: CGFloat = 150

    public init(showsBassChart: Bool, showsLyrics: Bool = false, previewLyric: String? = nil, onOpen: @escaping () -> Void) {
        self.showsBassChart = showsBassChart
        self.showsLyrics = showsLyrics
        self.previewLyric = previewLyric
        self.onOpen = onOpen
    }

    /// Wider with lyrics, so most lines fit on two lines of about 40 characters and the title keeps its room.
    public static func size(showsLyrics: Bool) -> CGSize {
        CGSize(width: showsLyrics ? 520 : 460, height: 76)
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
        // A tap rather than a button around everything, so the playback buttons inside take their own clicks.
        ZStack {
            shape.fill(.black)
            if isHovered { shape.fill(.white.opacity(0.07)) }
            if let snapshot = state.snapshot ?? lastSnapshot {
                content(snapshot)
            }
        }
        .contentShape(shape)
        .onTapGesture(perform: onOpen)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: appName.map { "Open \($0)" } ?? "Open") { onOpen() }
        .environment(\.colorScheme, .dark)
        .onHover { isHovered = $0 }
        .scaleEffect(hasAppeared || reduceMotion ? 1 : 0.85, anchor: .top)
        .opacity(hasAppeared ? 1 : 0)
        .onAppear {
            lastSnapshot = state.snapshot
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.4, bounce: 0.25)) { hasAppeared = true }
        }
        .onChange(of: state.snapshot) { _, snapshot in
            if let snapshot { lastSnapshot = snapshot }
        }
        .onAppear { useLyrics(looksUpLyrics) }
        .onDisappear { useLyrics(false) }
        .onChange(of: looksUpLyrics) { _, looksUp in useLyrics(looksUp) }
        .accessibilityLabel(accessibilityLabel)
    }

    private var looksUpLyrics: Bool { showsLyrics && previewLyric == nil }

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
                            .foregroundStyle(.white)
                        if let artist = snapshot.artist, !artist.isEmpty {
                            Text(artist)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.white.opacity(0.6))
                        }
                    }
                    .lineLimit(1)
                    .frame(width: showsLyrics ? Self.titleWidthBesideLyrics : nil, alignment: .leading)
                    if showsLyrics {
                        IslandLyric(lyrics: state.lyrics, snapshot: snapshot, preview: previewLyric)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Spacer(minLength: 0)
                    }
                    BassChart(isPlaying: snapshot.isPlaying, listens: showsBassChart, color: chartColor)
                }
                HStack(spacing: 10) {
                    controls(snapshot)
                    IslandProgress(snapshot: snapshot)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var artwork: some View {
        Group {
            if let image = state.artwork {
                Image(nsImage: image).resizable().scaledToFill()
            } else if let icon = state.appIcon {
                AppIconArtwork(icon: icon, fillsWidget: false)
            } else {
                ZStack {
                    Color.white.opacity(0.12)
                    Image(systemName: "music.note").font(.system(size: 22)).foregroundStyle(.white.opacity(0.6))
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

    private func control(_ symbol: String, _ label: String, _ command: PlaybackCommand?, size: CGFloat) -> some View {
        Button {
            guard let command else { return }
            Task { await state.send(command) }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: size))
                .foregroundStyle(.white)
                .frame(width: 22, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(IslandControlStyle())
        .disabled(command == nil)
        .accessibilityLabel(label)
    }

    /// The cover's colour made bright enough to glow on black, as on an iPhone. White for grey covers and without one.
    private var chartColor: Color {
        guard let tint = colors.color(ofArtwork: state.artwork) else { return .white }
        let hsb = tint.hsb
        guard hsb.saturation > 0.08 else { return .white }
        let bright = RGBAColor(hue: hsb.hue, saturation: min(hsb.saturation, 0.7), brightness: 1)
        return Color(red: bright.red, green: bright.green, blue: bright.blue)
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
        }
    }

    private func line(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.white.opacity(0.6))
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
                            Capsule().fill(.white.opacity(0.2))
                            Capsule().fill(.white).frame(width: proxy.size.width * min(max(elapsed / duration, 0), 1))
                        }
                        .frame(height: 4)
                        .frame(maxHeight: .infinity)
                    }
                    Text(Self.time(duration))
                }
                .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.55))
                .frame(height: 13)
            }
        } else {
            // A live stream has no length to show progress through.
            Text(snapshot.isPlaying ? "Live" : "Paused")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
                .frame(height: 13)
        }
    }

    private static func time(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}

/// Bars for the bands of bass, which follow the sound while `listens` and music plays. Otherwise, or while macOS
/// lets Sapphire hear only silence, they bounce on their own like the Now Playing widget's, and rest when paused.
///
/// Core Animation moves them, so following the sound doesn't redraw the island 30 times a second.
struct BassChart: View {
    let isPlaying: Bool
    let listens: Bool
    let color: Color

    @Environment(BassMeter.self) private var meter
    @State private var isUsing = false

    /// Six bars 3 pt wide, as small as the Now Playing widget's.
    static let size = CGSize(width: 28, height: 16)

    /// Listening while it's on and playing, even while it hears only silence, so it notices once macOS allows it.
    private var wantsMeter: Bool { listens && isPlaying && meter.hasAsked && BassMeter.isSupported }

    var body: some View {
        BassBars(mode: wantsMeter && meter.hearsSound != false ? .meter(meter) : (isPlaying ? .bouncing : .resting),
                 color: NSColor(color))
            .frame(width: Self.size.width, height: Self.size.height)
            .onAppear { use(wantsMeter) }
            .onDisappear { use(false) }
            .onChange(of: wantsMeter) { _, wants in use(wants) }
            .accessibilityHidden(true)
    }

    private func use(_ uses: Bool) {
        guard uses != isUsing else { return }
        isUsing = uses
        if uses { meter.beginUse() } else { meter.endUse() }
    }
}

private struct BassBars: NSViewRepresentable {
    enum Mode: Equatable {
        case meter(BassMeter)
        case bouncing
        case resting

        static func == (lhs: Mode, rhs: Mode) -> Bool {
            switch (lhs, rhs) {
            case (.meter(let a), .meter(let b)): a === b
            case (.bouncing, .bouncing), (.resting, .resting): true
            default: false
            }
        }
    }

    let mode: Mode
    let color: NSColor

    func makeNSView(context: Context) -> BassBarsView {
        BassBarsView()
    }

    func updateNSView(_ view: BassBarsView, context: Context) {
        view.update(mode: mode, color: color)
    }

    static func dismantleNSView(_ view: BassBarsView, coordinator: ()) {
        view.update(mode: .resting, color: .clear)
    }
}

private final class BassBarsView: NSView {
    private var bars: [CALayer] = []
    private var mode: BassBars.Mode?
    private var listening: Task<Void, Never>?

    static let count = BassAnalyzer.bandCount
    static let gap: CGFloat = 2
    /// The lowest a bar goes, so silence shows as a row of dots rather than nothing.
    static let minimum: CGFloat = 0.12
    static let resting: [CGFloat] = [0.3, 0.45, 0.35, 0.25, 0.2, 0.15]
    private static let durations: [CFTimeInterval] = [0.42, 0.55, 0.38, 0.6, 0.47, 0.52]
    private static let offsets: [CFTimeInterval] = [0, 0.2, 0.35, 0.1, 0.28, 0.05]

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for _ in 0..<Self.count {
            let bar = CALayer()
            // Bars grow up from the bottom, which is y = 0 in a layer-backed view's layer.
            bar.anchorPoint = CGPoint(x: 0.5, y: 0)
            layer?.addSublayer(bar)
            bars.append(bar)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private var barWidth: CGFloat {
        (bounds.width - Self.gap * CGFloat(Self.count - 1)) / CGFloat(Self.count)
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, bar) in bars.enumerated() {
            bar.bounds = CGRect(x: 0, y: 0, width: barWidth, height: bounds.height)
            bar.cornerRadius = barWidth / 2
            bar.position = CGPoint(x: CGFloat(index) * (barWidth + Self.gap) + barWidth / 2, y: 0)
        }
        CATransaction.commit()
    }

    func update(mode: BassBars.Mode, color: NSColor) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for bar in bars { bar.backgroundColor = color.cgColor }
        CATransaction.commit()
        guard mode != self.mode else { return }
        self.mode = mode
        listening?.cancel()
        listening = nil
        for (index, bar) in bars.enumerated() {
            bar.removeAnimation(forKey: "bounce")
            bar.transform = CATransform3DMakeScale(1, Self.resting[index], 1)
        }
        switch mode {
        case .meter(let meter):
            let levels = meter.levels()
            listening = Task { [weak self] in
                for await levels in levels {
                    self?.show(levels)
                }
            }
        case .bouncing:
            for (index, bar) in bars.enumerated() {
                let bounce = CABasicAnimation(keyPath: "transform.scale.y")
                bounce.fromValue = Self.resting[index] * 0.6
                bounce.toValue = 0.9
                bounce.duration = Self.durations[index]
                bounce.timeOffset = Self.offsets[index]
                bounce.autoreverses = true
                bounce.repeatCount = .infinity
                bounce.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                bar.add(bounce, forKey: "bounce")
            }
        case .resting:
            break
        }
    }

    /// Eased over one frame of levels, so the bars glide rather than jump.
    private func show(_ levels: [Float]) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(1.0 / 30)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .linear))
        for (bar, level) in zip(bars, levels) {
            bar.transform = CATransform3DMakeScale(1, max(CGFloat(level), Self.minimum), 1)
        }
        CATransaction.commit()
    }
}
