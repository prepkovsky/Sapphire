import AppKit
import NowPlayingKit
import SwiftUI

/// Little bars in Now Playing's corner that bounce while something plays and shrink to dots while it's paused, like
/// the waveform in an iPhone's Dynamic Island (`WaveformBars`). They don't follow the sound; the island's bass chart
/// does.
///
/// On the lock screen and the desktop, Core Animation moves them, so they cost Sapphire almost nothing while music
/// plays: a SwiftUI animation would redraw the widget on every frame. Previews draw them still, since an AppKit
/// view doesn't scale with the SwiftUI around it.
struct PlayingBars: View {
    let isPlaying: Bool
    var height: CGFloat = 14

    @Environment(\.isWidgetPreview) private var isPreview
    @Environment(\.colorScheme) private var colorScheme

    static let count = 4
    static let barWidth: CGFloat = 3

    var body: some View {
        let color: NSColor = colorScheme == .dark ? .white : .black
        Group {
            if isPreview {
                StillWaveform(count: Self.count, isPlaying: isPlaying, color: color)
            } else {
                WaveformBars(mode: isPlaying ? .bouncing : .resting, color: color, count: Self.count)
            }
        }
        .frame(width: CGFloat(Self.count) * Self.barWidth + CGFloat(Self.count - 1) * WaveformBarsView.gap, height: height)
        .accessibilityElement()
        .accessibilityLabel(isPlaying ? "Playing" : "Paused")
    }
}

extension EnvironmentValues {
    /// Set inside the editor's and Settings' scaled-down previews.
    @Entry var isWidgetPreview = false
}

/// The bars drawn still by SwiftUI, for previews: at their peaks while playing, dots while paused.
struct StillWaveform: View {
    let count: Int
    let isPlaying: Bool
    let color: NSColor

    var body: some View {
        GeometryReader { proxy in
            let barWidth = WaveformBarsView.barWidth(in: proxy.size.width, count: count)
            HStack(alignment: .center, spacing: WaveformBarsView.gap) {
                ForEach(0..<count, id: \.self) { index in
                    Capsule()
                        .fill(Color(nsColor: color))
                        .frame(width: barWidth,
                               height: max(proxy.size.height * (isPlaying ? WaveformBarsView.peaks[index] * 0.8 : 0), barWidth))
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }
}

/// Bars on a centre line that grow up and down from it, following the bass meter, bouncing on their own, or resting
/// as dots. Shared by Now Playing's playing bars and the island's bass chart.
struct WaveformBars: NSViewRepresentable {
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
    let count: Int

    func makeNSView(context: Context) -> WaveformBarsView {
        WaveformBarsView(count: count)
    }

    func updateNSView(_ view: WaveformBarsView, context: Context) {
        view.update(mode: mode, color: color)
    }

    static func dismantleNSView(_ view: WaveformBarsView, coordinator: ()) {
        view.update(mode: .resting, color: .clear)
    }
}

/// Each bar's height changes rather than its scale, so its ends stay round however short it gets; at its shortest
/// it's a dot.
final class WaveformBarsView: NSView {
    private var bars: [CALayer] = []
    private var mode: WaveformBars.Mode?
    private var listening: Task<Void, Never>?
    /// Each bar's height as a share of the view's, for laying them out again at another size.
    private var heights: [CGFloat]
    /// The size the bars were last laid out at. The bounce is worked out from it, so it starts again when it changes.
    private var laidOutSize = CGSize.zero

    static let gap: CGFloat = 2
    /// How high each bar reaches while bouncing on its own, so they don't all peak alike. Up to six bars.
    static let peaks: [CGFloat] = [0.75, 1, 0.85, 0.65, 0.9, 0.6]
    private static let durations: [CFTimeInterval] = [0.42, 0.55, 0.38, 0.6, 0.47, 0.52]
    private static let offsets: [CFTimeInterval] = [0, 0.2, 0.35, 0.1, 0.28, 0.05]

    static func barWidth(in width: CGFloat, count: Int) -> CGFloat {
        (width - gap * CGFloat(count - 1)) / CGFloat(count)
    }

    init(count: Int) {
        let count = min(max(count, 1), Self.peaks.count)
        heights = Array(repeating: 0, count: count)
        super.init(frame: .zero)
        wantsLayer = true
        for _ in 0..<count {
            let bar = CALayer()
            // Centred on the middle of the view, so a bar grows up and down at once.
            bar.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            layer?.addSublayer(bar)
            bars.append(bar)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private var barWidth: CGFloat { Self.barWidth(in: bounds.width, count: bars.count) }

    /// From a share of the view's height to points, never shorter than a dot.
    private func height(_ share: CGFloat) -> CGFloat {
        max(share * bounds.height, barWidth)
    }

    override func layout() {
        super.layout()
        // SwiftUI sets the mode before the view has a size.
        guard barWidth > 0, bounds.height > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, bar) in bars.enumerated() {
            bar.bounds = CGRect(x: 0, y: 0, width: barWidth, height: height(heights[index]))
            bar.cornerRadius = barWidth / 2
            bar.position = CGPoint(x: CGFloat(index) * (barWidth + Self.gap) + barWidth / 2, y: bounds.midY)
        }
        CATransaction.commit()
        if bounds.size != laidOutSize {
            laidOutSize = bounds.size
            if mode == .bouncing { bounce() }
        }
    }

    func update(mode: WaveformBars.Mode, color: NSColor) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for bar in bars { bar.backgroundColor = color.cgColor }
        CATransaction.commit()
        guard mode != self.mode else { return }
        self.mode = mode
        listening?.cancel()
        listening = nil
        for bar in bars { bar.removeAnimation(forKey: "bounce") }
        // Back to dots, gently, then on from there.
        set(Array(repeating: 0, count: bars.count), duration: 0.2)
        switch mode {
        case .meter(let meter):
            let levels = meter.levels()
            listening = Task { [weak self] in
                for await levels in levels {
                    self?.set(levels.map { CGFloat($0) }, duration: 1.0 / 30)
                }
            }
        case .bouncing:
            bounce()
        case .resting:
            break
        }
    }

    /// Each bar bounces at its own pace and out of step with the others, so they never move together.
    private func bounce() {
        guard barWidth > 0, bounds.height > 0 else { return }
        for (index, bar) in bars.enumerated() {
            let bounce = CABasicAnimation(keyPath: "bounds.size.height")
            bounce.fromValue = height(0.2)
            bounce.toValue = height(Self.peaks[index])
            bounce.duration = Self.durations[index]
            bounce.timeOffset = Self.offsets[index]
            bounce.autoreverses = true
            bounce.repeatCount = .infinity
            bounce.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            bar.add(bounce, forKey: "bounce")
        }
    }

    /// Eased over `duration`, a frame of levels while following the sound, so the bars glide rather than jump.
    private func set(_ shares: [CGFloat], duration: CFTimeInterval) {
        for (index, share) in shares.prefix(heights.count).enumerated() { heights[index] = share }
        CATransaction.begin()
        CATransaction.setAnimationDuration(duration)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .linear))
        for (bar, share) in zip(bars, heights) {
            bar.bounds.size.height = height(share)
        }
        CATransaction.commit()
    }
}
