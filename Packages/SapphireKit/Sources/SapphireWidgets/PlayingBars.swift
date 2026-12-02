import AppKit
import SwiftUI

/// Little bars that bounce while something plays and rest while it's paused. They don't follow the sound.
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
    static let gap: CGFloat = 2
    /// How high each bar rests while paused, and where it starts bouncing from.
    static let resting: [CGFloat] = [0.35, 0.6, 0.45, 0.3]

    var body: some View {
        Group {
            if isPreview {
                HStack(alignment: .bottom, spacing: Self.gap) {
                    ForEach(0..<Self.count, id: \.self) { index in
                        Capsule()
                            .fill(.primary)
                            .frame(width: Self.barWidth, height: height * (isPlaying ? [0.55, 1, 0.7, 0.85][index] : Self.resting[index]))
                    }
                }
            } else {
                AnimatedBars(isPlaying: isPlaying, color: colorScheme == .dark ? .white : .black)
            }
        }
        .frame(width: CGFloat(Self.count) * Self.barWidth + CGFloat(Self.count - 1) * Self.gap, height: height, alignment: .bottom)
        .accessibilityElement()
        .accessibilityLabel(isPlaying ? "Playing" : "Paused")
    }
}

extension EnvironmentValues {
    /// Set inside the editor's and Settings' scaled-down previews.
    @Entry var isWidgetPreview = false
}

private struct AnimatedBars: NSViewRepresentable {
    let isPlaying: Bool
    let color: NSColor

    func makeNSView(context: Context) -> BarsView {
        BarsView()
    }

    func updateNSView(_ view: BarsView, context: Context) {
        view.update(isPlaying: isPlaying, color: color)
    }
}

private final class BarsView: NSView {
    private var bars: [CALayer] = []
    private var isPlaying: Bool?

    /// Each bar bounces at its own pace, and they start out of step, so they never move together.
    private static let durations: [CFTimeInterval] = [0.42, 0.55, 0.38, 0.6]
    private static let offsets: [CFTimeInterval] = [0, 0.2, 0.35, 0.1]

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for _ in 0..<PlayingBars.count {
            let bar = CALayer()
            // Bars grow up from the bottom. A layer-backed view's layer isn't flipped, so its bottom is y = 0.
            bar.anchorPoint = CGPoint(x: 0.5, y: 0)
            bar.cornerRadius = PlayingBars.barWidth / 2
            layer?.addSublayer(bar)
            bars.append(bar)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, bar) in bars.enumerated() {
            bar.bounds = CGRect(x: 0, y: 0, width: PlayingBars.barWidth, height: bounds.height)
            bar.position = CGPoint(x: CGFloat(index) * (PlayingBars.barWidth + PlayingBars.gap) + PlayingBars.barWidth / 2, y: 0)
        }
        CATransaction.commit()
    }

    func update(isPlaying: Bool, color: NSColor) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for bar in bars { bar.backgroundColor = color.cgColor }
        CATransaction.commit()
        guard isPlaying != self.isPlaying else { return }
        self.isPlaying = isPlaying
        for (index, bar) in bars.enumerated() {
            bar.removeAnimation(forKey: "bounce")
            let resting = PlayingBars.resting[index]
            bar.transform = CATransform3DMakeScale(1, resting, 1)
            guard isPlaying else { continue }
            let bounce = CABasicAnimation(keyPath: "transform.scale.y")
            bounce.fromValue = resting * 0.6
            bounce.toValue = 1
            bounce.duration = Self.durations[index]
            bounce.timeOffset = Self.offsets[index]
            bounce.autoreverses = true
            bounce.repeatCount = .infinity
            bounce.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            bar.add(bounce, forKey: "bounce")
        }
    }
}
