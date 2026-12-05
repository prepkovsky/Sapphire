import AppKit
import SapphireCore
import SapphireWidgets
import SwiftUI

/// The lock screen or the desktop at a larger scale, for arranging widgets by hand. Widgets are dragged anywhere,
/// resized by their corner, or dropped in from the library, and the selected one moves with the arrow keys. While
/// dragging, they snap to guides, unless ⌘ is held, and stay off what they mustn't cover, which lights up: the clock
/// and the login, or the menu bar and the Dock. A widget lands where it's shown when let go, or if it's over
/// something, glides to the nearest place it fits.
struct EditorCanvas: View {
    @Environment(LayoutModel.self) private var layouts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.editorStyle) private var style
    @Environment(Sharing.self) private var sharing
    @Bindable var editor: EditorModel

    @State private var drag: Drag?
    @State private var isDropTarget = false
    /// Keeps the keyboard here, so Delete removes the selected widget.
    @FocusState private var isFocused: Bool

    /// A drag in progress, in canvas points.
    struct Drag: Equatable {
        enum Kind { case move, resize }
        var id: WidgetInstance.ID
        var kind: Kind
        var translation: CGSize
        /// Off while ⌘ is held.
        var snaps: Bool
    }

    /// Where the dragged widget would land, in the screen's points.
    struct Target {
        var frame: CGRect
        var fits: Bool
        var guides: SnapResult
        /// The widget's corners, at the canvas's scale.
        var cornerRadius: CGFloat
    }

    private var surface: Surface { editor.surface }
    private var target: LayoutTarget { editor.target }

    /// Drags are measured in the canvas, which stays put, rather than in the card being dragged, which moves.
    private static let coordinateSpace = "EditorCanvas"

    var body: some View {
        VStack(spacing: 0) {
            if style == .maximal {
                CanvasHeader(editor: editor)
                    .padding(.top, 14)
            }
            DisplayBar(editor: editor)
            GeometryReader { proxy in
                canvas(fitting: proxy.size)
            }
            .padding(style == .minimal ? 14 : 24)
            // Clicking around the screen, like clicking an empty part of it, deselects.
            .background {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { deselect() }
            }
            footer
        }
        .background {
            if style == .maximal { AmbientBackdrop() }
        }
        .focusable()
        .focusEffectDisabled()
        .focused($isFocused)
        .onAppear { isFocused = true }
        // A display that's unplugged can't be shown; back to the main one.
        .onChange(of: layouts.displays) { _, displays in
            if let display = editor.display, !displays.contains(where: { $0.id == display }) { editor.display = nil }
        }
        .onKeyPress(keys: [.delete, .deleteForward]) { _ in
            guard let selection = editor.selection else { return .ignored }
            layouts.removeWidget(selection, on: target)
            editor.selection = nil
            return .handled
        }
        .onKeyPress(.escape) {
            guard editor.selection != nil else { return .ignored }
            deselect()
            return .handled
        }
        .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow]) { press in
            guard let selection = editor.selection, drag == nil,
                  press.modifiers.isDisjoint(with: [.command, .control, .option])
            else { return .ignored }
            nudge(selection, with: press)
            return .handled
        }
    }

    /// What happened, or what can be done: a bar under the canvas, a glass capsule floating over the wallpaper in the
    /// maximal style, and in the minimal style only something that went wrong.
    @ViewBuilder
    private var footer: some View {
        let message = Group {
            if let notice = editor.notice {
                Label(notice, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            } else if let replaced = sharing.putBackOffer {
                // A setup was just used: offer to undo it, until the next one or Sapphire quits.
                HStack(spacing: 10) {
                    Label("Using the “\(replaced.setupName)” setup.", systemImage: "square.and.arrow.down.fill")
                    Button("Put Yours Back") { sharing.putBack() }
                    Button("Keep") { sharing.keepSetup() }
                }
            } else {
                Text(hint).foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        switch style {
        case .minimal:
            if editor.notice != nil || sharing.putBackOffer != nil {
                Divider()
                HStack { message; Spacer() }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
            }
        case .standard:
            Divider()
            HStack { message; Spacer() }
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
        case .maximal:
            message
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .glassCapsule()
                .padding(.bottom, 14)
                .padding(.horizontal, 20)
        }
    }

    private var hint: String {
        editor.selection == nil
            ? "Drag a widget anywhere, or in from the library · Hold ⌘ to place without guides · Right-click for more"
            : "Arrow keys move it, ⇧ by 10 pt · Drag the corner to resize · Hold ⌘ to drag without guides · Delete removes it · Esc deselects it"
    }

    /// Back to the whole surface's settings.
    private func deselect() {
        editor.selection = nil
        isFocused = true
    }

    // MARK: Canvas

    private func canvas(fitting available: CGSize) -> some View {
        let space = layouts.space(on: target)
        let screen = space.size
        let scale = min(available.width / screen.width, available.height / screen.height)
        let view = CanvasSpace(layout: layouts.shown(on: target), space: space, scale: scale)

        return ZStack(alignment: .topLeading) {
            SurfaceBackdrop(surface: surface, space: view.space, display: target.display)
                .frame(width: screen.width, height: screen.height)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: screen.width * scale, height: screen.height * scale, alignment: .topLeading)
                .contentShape(Rectangle())
                .onTapGesture { deselect() }
            if drag != nil || isDropTarget {
                blockedZones(view)
            }
            let target = target(view)
            if let target {
                guides(target, view: view)
            }
            ForEach(view.layout.widgets) { widget in
                card(widget, view: view, moving: drag?.id == widget.id && drag?.kind == .move ? target : nil)
            }
        }
        .frame(width: screen.width * scale, height: screen.height * scale, alignment: .topLeading)
        .coordinateSpace(.named(Self.coordinateSpace))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        // The screen floats over the window, the more so in the maximal style. Drawn behind it, so the live widgets
        // don't have to be drawn again for a shadow of their own.
        .background {
            if style != .minimal {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(.black)
                    .shadow(color: .black.opacity(style == .maximal ? 0.55 : 0.25),
                            radius: style == .maximal ? 30 : 10, y: style == .maximal ? 16 : 4)
            }
        }
        .dropDestination(for: String.self) { kinds, location in
            drop(kinds, at: location, scale: scale)
        } isTargeted: { isDropTarget = $0 }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// What widgets keep clear of, while something is being dragged.
    private func blockedZones(_ view: CanvasSpace) -> some View {
        ForEach(Array((view.space.blocked + view.space.outsideArea).enumerated()), id: \.offset) { _, zone in
            let frame = view.scaled(zone)
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.red.opacity(0.22))
                .strokeBorder(Color.red.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                .frame(width: frame.width, height: frame.height)
                .offset(x: frame.minX, y: frame.minY)
                .allowsHitTesting(false)
        }
    }

    /// The guides a moved widget lines up with, or the size a resized one will take.
    private func guides(_ target: Target, view: CanvasSpace) -> some View {
        let frame = view.scaled(target.frame)
        let canvas = view.scaled(view.space.bounds)
        return ZStack(alignment: .topLeading) {
            if drag?.kind == .resize {
                Self.outline(fits: target.fits, cornerRadius: target.cornerRadius)
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: frame.minX, y: frame.minY)
            }
            ForEach(target.guides.verticalGuides, id: \.self) { x in
                Rectangle().fill(Color.yellow).frame(width: 1, height: canvas.height).offset(x: x * view.scale)
            }
            ForEach(target.guides.horizontalGuides, id: \.self) { y in
                Rectangle().fill(Color.yellow).frame(width: canvas.width, height: 1).offset(y: y * view.scale)
            }
        }
        .allowsHitTesting(false)
    }

    /// Dashed, white where a widget fits and red where it doesn't.
    private static func outline(fits: Bool, cornerRadius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(fits ? Color.white.opacity(0.15) : Color.red.opacity(0.3))
            .strokeBorder(fits ? Color.white.opacity(0.8) : Color.red, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
    }

    /// `moving` is where the widget would land while it's being dragged: it's drawn there, snapped to the guides,
    /// so it doesn't move when let go.
    private func card(_ widget: WidgetInstance, view: CanvasSpace, moving: Target?) -> some View {
        let frame = view.scaled(view.space.frame(of: widget))
        let place = moving.map { view.scaled($0.frame).origin } ?? frame.origin
        let isSelected = editor.selection == widget.id
        let cornerRadius = view.cornerRadius(of: widget)
        return ZStack(alignment: .bottomTrailing) {
            CanvasWidget(widget: widget, theme: view.layout.theme, surface: surface, size: frame.size, scale: view.scale)
                .equatable()
                .allowsHitTesting(false)
            // Catches clicks and drags over the whole card; the widget's own buttons stay inert here.
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { select(widget.id) }
                .gesture(moveGesture(widget, view: view))
                .contextMenu { menu(for: widget) }
            if isSelected {
                Circle()
                    .fill(Color.accentColor)
                    .strokeBorder(.white, lineWidth: 2)
                    .frame(width: 16, height: 16)
                    .offset(x: 5, y: 5)
                    .gesture(resizeGesture(widget, view: view))
                    .help("Drag to resize")
            }
        }
        .frame(width: frame.width, height: frame.height)
        .overlay {
            ZStack {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: isSelected ? 3 : 0)
                if let moving, !moving.fits {
                    Self.outline(fits: false, cornerRadius: cornerRadius)
                }
            }
            .allowsHitTesting(false)
        }
        .opacity(moving == nil ? 1 : 0.85)
        .offset(x: place.x, y: place.y)
        // Dragging selects, so the widget being dragged, or gliding into place, stays above the others.
        .zIndex(isSelected ? 1 : 0)
    }

    // MARK: Gestures and drops

    private static var snaps: Bool { !NSEvent.modifierFlags.contains(.command) }

    /// How a widget let go of over something glides to the nearest place it fits, or back if there's none.
    private var landing: Animation? {
        reduceMotion ? nil : .snappy(duration: 0.25)
    }

    private func moveGesture(_ widget: WidgetInstance, view: CanvasSpace) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(Self.coordinateSpace))
            .onChanged { value in
                if editor.selection != widget.id { select(widget.id) }
                drag = Drag(id: widget.id, kind: .move, translation: value.translation, snaps: Self.snaps)
            }
            .onEnded { value in
                let final = shownDrag(of: widget.id)
                    ?? Drag(id: widget.id, kind: .move, translation: value.translation, snaps: Self.snaps)
                withAnimation(landing) {
                    if let target = target(of: final, view: view) {
                        // A drop slightly over something lands at the nearest place it fits.
                        let moved = layouts.moveWidget(widget.id, to: view.space.center(of: target.frame), on: editor.target,
                                                       reach: LayoutModel.dropReach)
                        editor.notice = moved ? nil : "There's no room there."
                    }
                    drag = nil
                }
            }
    }

    /// The arrow keys move the selected widget a point, or 10 with ⇧, stopping against whatever's in the way.
    private func nudge(_ id: WidgetInstance.ID, with press: KeyPress) {
        let step: CGFloat = press.modifiers.contains(.shift) ? 10 : 1
        let offset = switch press.key {
        case .upArrow: CGSize(width: 0, height: -step)
        case .downArrow: CGSize(width: 0, height: step)
        case .leftArrow: CGSize(width: -step, height: 0)
        default: CGSize(width: step, height: 0)
        }
        if layouts.nudgeWidget(id, by: offset, on: target) { editor.notice = nil }
    }

    private func resizeGesture(_ widget: WidgetInstance, view: CanvasSpace) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named(Self.coordinateSpace))
            .onChanged { value in
                drag = Drag(id: widget.id, kind: .resize, translation: value.translation, snaps: false)
            }
            .onEnded { value in
                let size = view.size(resizing: widget, by: shownDrag(of: widget.id)?.translation ?? value.translation)
                let resized = layouts.resizeWidget(widget.id, to: size, on: target)
                editor.notice = resized ? nil : "A \(size.displayName.lowercased()) widget doesn't fit there."
                drag = nil
            }
    }

    /// A widget dragged in from the library, centred where it was dropped.
    private func drop(_ kinds: [String], at location: CGPoint, scale: CGFloat) -> Bool {
        guard let kind = kinds.first.flatMap(WidgetCatalog.kind) else { return false }
        guard kind.allows(surface) else {
            editor.notice = WidgetLibrary.notAllowed(kind, on: surface)
            return false
        }
        let point = CGPoint(x: location.x / scale, y: location.y / scale)
        if let added = layouts.addWidget(kind, near: point, on: target) {
            select(added.id)
            return true
        }
        editor.notice = "There's no room for \(kind.displayName) there."
        return false
    }

    /// The drag as it was last drawn. Ending there rather than where the pointer was let go keeps a widget where
    /// it was shown: lifting a finger off a trackpad can move the pointer a little.
    private func shownDrag(of id: WidgetInstance.ID) -> Drag? {
        drag.flatMap { $0.id == id ? $0 : nil }
    }

    private func target(_ view: CanvasSpace) -> Target? {
        drag.flatMap { target(of: $0, view: view) }
    }

    /// Where a drag would put its widget, and whether it fits there.
    private func target(of drag: Drag, view: CanvasSpace) -> Target? {
        guard let widget = view.layout.widgets.first(where: { $0.id == drag.id }) else { return nil }
        let start = view.space.frame(of: widget)
        switch drag.kind {
        case .move:
            // Whole points, where a widget's stored place lands too.
            let moved = start.offsetBy(dx: (drag.translation.width / view.scale).rounded(),
                                       dy: (drag.translation.height / view.scale).rounded())
            let (snapped, fits) = view.layout.dragTarget(for: widget.id, at: moved, in: view.space, snapping: drag.snaps)
            return Target(frame: snapped.frame, fits: fits, guides: snapped, cornerRadius: view.cornerRadius(of: widget))
        case .resize:
            let frame = CGRect(origin: start.origin, size: view.size(resizing: widget, by: drag.translation).points)
            return Target(frame: frame, fits: view.layout.canPlace(frame, in: view.space, ignoring: widget.id),
                          guides: SnapResult(frame: frame), cornerRadius: view.cornerRadius(of: widget))
        }
    }

    @ViewBuilder
    private func menu(for widget: WidgetInstance) -> some View {
        if let kind = WidgetCatalog.kind(widget.kind), kind.variants(for: widget.size).count > 1 {
            Picker("Layout", selection: Binding {
                kind.variant(of: layouts.widget(widget.id, on: target) ?? widget)
            } set: { variant in
                layouts.setVariant(variant, for: widget.id, on: target)
            }) {
                ForEach(kind.variants(for: widget.size)) { variant in
                    Text(variant.displayName).tag(variant.id)
                }
            }
        }
        if let kind = WidgetCatalog.kind(widget.kind), kind.sizes.count > 1 {
            Picker("Size", selection: Binding {
                layouts.widget(widget.id, on: target)?.size ?? widget.size
            } set: { size in
                editor.setSize(size, of: widget.id, in: layouts)
            }) {
                ForEach(kind.sizes, id: \.self) { size in
                    Text(size.displayName).tag(size)
                }
            }
        }
        Divider()
        Button("Remove", role: .destructive) {
            layouts.removeWidget(widget.id, on: target)
            if editor.selection == widget.id { editor.selection = nil }
        }
    }

    private func select(_ id: WidgetInstance.ID) {
        editor.selection = id
        editor.showsSurfaceSettings = false
        editor.notice = nil
        isFocused = true
    }
}

/// A widget drawn at the canvas's scale. Compared without its place, so dragging it, or another widget, only moves
/// it rather than drawing what it shows again on every step.
private struct CanvasWidget: View, Equatable {
    let widget: WidgetInstance
    let theme: Theme
    let surface: Surface
    /// In canvas points.
    let size: CGSize
    let scale: CGFloat

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.widget.withCenter(.zero) == rhs.widget.withCenter(.zero) && lhs.theme == rhs.theme
            && lhs.surface == rhs.surface && lhs.size == rhs.size && lhs.scale == rhs.scale
    }

    var body: some View {
        let isHidden = surface == .lockScreen
            && WidgetCatalog.kind(widget.kind)?.privacy(for: widget, on: .lockScreen) == .hidden
        WidgetView(widget: widget, theme: theme, surface: surface, isPreview: true)
            .frame(width: size.width / scale, height: size.height / scale)
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .opacity(isHidden ? 0.4 : 1)
            .overlay {
                if isHidden {
                    Image(systemName: "eye.slash.fill")
                        .font(.title2)
                        .foregroundStyle(.white)
                        .help("Hidden on the lock screen")
                }
            }
    }
}

/// The surface's maths in the canvas's scaled-down coordinates.
private struct CanvasSpace {
    let layout: SurfaceLayout
    let space: LayoutSpace
    let scale: CGFloat

    /// The widget's corners at the canvas's scale: its own, or the theme's.
    func cornerRadius(of widget: WidgetInstance) -> CGFloat {
        layout.theme.appearance(of: widget).cornerRadius * scale
    }

    func scaled(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale)
    }

    /// The widget's size closest to the box its corner has been dragged to, among the sizes it comes in.
    func size(resizing widget: WidgetInstance, by translation: CGSize) -> WidgetSize {
        let frame = space.frame(of: widget)
        let step = SurfaceMetrics.unit + SurfaceMetrics.spacing
        let columns = max(1, Int(((frame.width + translation.width / scale + SurfaceMetrics.spacing) / step).rounded()))
        let rows = max(1, Int(((frame.height + translation.height / scale + SurfaceMetrics.spacing) / step).rounded()))
        let sizes = WidgetCatalog.kind(widget.kind)?.sizes ?? [widget.size]
        return sizes.min { distance($0, columns, rows) < distance($1, columns, rows) } ?? widget.size
    }

    private func distance(_ size: WidgetSize, _ columns: Int, _ rows: Int) -> Int {
        abs(size.span.columns - columns) + abs(size.span.rows - rows)
    }
}

/// Roughly what macOS draws on the lock screen, at full size: a dark backdrop, the date and time at the top, and the
/// avatar and password prompt at the bottom. Shows what widgets keep clear of.
struct LockScreenBackdrop: View {
    /// A stand-in for the wallpaper, for when it can't be read.
    static let wallpaper = LinearGradient(colors: [Color(red: 0.13, green: 0.17, blue: 0.32), Color(red: 0.04, green: 0.05, blue: 0.11)],
                                          startPoint: .top, endPoint: .bottom)

    /// Whose wallpaper it shows; the main display's if `nil`.
    var display: DisplayID?

    var body: some View {
        ZStack {
            // Since macOS 14 the lock screen shows the desktop's wallpaper.
            WallpaperView(display: display)
            VStack(spacing: 0) {
                Text(.now, format: .dateTime.weekday(.wide).day().month(.wide))
                    .font(.system(size: 22, weight: .semibold))
                Text(.now, format: .dateTime.hour().minute())
                    .font(.system(size: 110, weight: .bold, design: .rounded))
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .padding(.top, 40)
            VStack(spacing: 8) {
                Circle().fill(.white.opacity(0.3)).frame(width: 52, height: 52)
                Text("Touch ID or Enter Password").font(.system(size: 13, weight: .medium))
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, 60)
        }
        .foregroundStyle(.white.opacity(0.85))
    }
}
