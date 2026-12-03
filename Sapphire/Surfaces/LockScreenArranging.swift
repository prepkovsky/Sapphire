import AppKit
import Observation
import SapphireCore
import SapphireWidgets
import SwiftUI

/// A widget on the lock screen while it's being arranged: outlined, with its buttons off, and dragged as a whole.
/// The host moves its window; this only reports the drag.
struct ArrangeableWidget: View {
    let widget: WidgetInstance
    let theme: Theme
    let onDrag: () -> Void
    let onDrop: () -> Void

    var body: some View {
        WidgetView(widget: widget, theme: theme, surface: .lockScreen, fadesWhenHidden: true)
            .allowsHitTesting(false)
            .overlay {
                RoundedRectangle(cornerRadius: theme.cornerRadius, style: .continuous)
                    .strokeBorder(.white.opacity(0.9), style: StrokeStyle(lineWidth: 2, dash: [8, 5]))
                    .allowsHitTesting(false)
            }
            .overlay {
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { _ in onDrag() }
                        .onEnded { _ in onDrop() })
            }
    }
}

/// What a screen's overlay shows while widgets are arranged on the lock screen.
@Observable
final class ArrangeOverlayModel {
    let screenSize: CGSize
    let blocked: [CGRect]
    /// The widgets' corners, for the outline of where one will land.
    let cornerRadius: Double
    /// Where the dragged widget would land, in the screen's points with the origin at the top left.
    var target: CGRect?
    var fits = true
    var guides = SnapResult(frame: .zero)

    init(space: LayoutSpace, cornerRadius: Double) {
        screenSize = space.size
        blocked = space.blocked
        self.cornerRadius = cornerRadius
    }

    func clear() {
        target = nil
        guides = SnapResult(frame: .zero)
    }
}

/// Drawn under the widgets across a whole screen, and never takes a click, so the login works as usual: a hint at
/// the top, and while dragging, the clock and login in red, where the widget will land, and its guides.
struct ArrangeOverlayView: View {
    let model: ArrangeOverlayModel

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let target = model.target {
                ForEach(Array(model.blocked.enumerated()), id: \.offset) { _, zone in
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.red.opacity(0.2))
                        .strokeBorder(Color.red.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                        .frame(width: zone.width, height: zone.height)
                        .offset(x: zone.minX, y: zone.minY)
                }
                RoundedRectangle(cornerRadius: model.cornerRadius, style: .continuous)
                    .fill(model.fits ? Color.white.opacity(0.12) : Color.red.opacity(0.25))
                    .strokeBorder(model.fits ? Color.white.opacity(0.8) : Color.red, style: StrokeStyle(lineWidth: 2, dash: [8, 5]))
                    .frame(width: target.width, height: target.height)
                    .offset(x: target.minX, y: target.minY)
                ForEach(model.guides.verticalGuides, id: \.self) { x in
                    Rectangle().fill(Color.yellow).frame(width: 1, height: model.screenSize.height).offset(x: x)
                }
                ForEach(model.guides.horizontalGuides, id: \.self) { y in
                    Rectangle().fill(Color.yellow).frame(width: model.screenSize.width, height: 1).offset(y: y)
                }
            }
            hint
        }
        .frame(width: model.screenSize.width, height: model.screenSize.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    /// Just under the clock, which it mustn't cover.
    private var hint: some View {
        Label("Drag widgets to arrange them · Hold ⌘ to place freely · Unlock to finish", systemImage: "hand.draw")
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.black.opacity(0.45), in: Capsule())
            .frame(width: model.screenSize.width)
            .offset(y: (model.blocked.first?.maxY ?? 0) + 12)
    }
}
