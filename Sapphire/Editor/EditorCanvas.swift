import AppKit
import SapphireCore
import SapphireWidgets
import SwiftUI

/// The lock screen or the desktop at a larger scale, for arranging widgets by hand. Widgets are dragged anywhere,
/// resized by their corner, or dropped in from the library. While dragging, they line up with guides, unless ⌘ is
/// held, and stay off what they mustn't cover, which lights up: the clock and the login, or the menu bar and the Dock.
struct EditorCanvas: View {
    @Environment(LayoutModel.self) private var layouts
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
    }

    private var surface: Surface { editor.surface }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { proxy in
                canvas(fitting: proxy.size)
            }
            .padding(24)
            // Clicking around the screen, like clicking an empty part of it, deselects.
            .background {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { deselect() }
            }
            Divider()
            HStack {
                if let notice = editor.notice {
                    Label(notice, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                } else {
                    Text("Drag anywhere · Hold ⌘ to place without guides · Drag the corner to resize · Right-click for more · Delete removes the selected widget · Esc deselects it")
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .font(.callout)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
        .focusable()
        .focusEffectDisabled()
        .focused($isFocused)
        .onAppear { isFocused = true }
        .onKeyPress(keys: [.delete, .deleteForward]) { _ in
            guard let selection = editor.selection else { return .ignored }
            layouts.removeWidget(selection, on: surface)
            editor.selection = nil
            return .handled
        }
        .onKeyPress(.escape) {
            guard editor.selection != nil else { return .ignored }
            deselect()
            return .handled
        }
    }

    /// Back to the whole surface's settings.
    private func deselect() {
        editor.selection = nil
        isFocused = true
    }

    // MARK: Canvas

    private func canvas(fitting available: CGSize) -> some View {
        let screen = LayoutModel.mainScreenSize
        let scale = min(available.width / screen.width, available.height / screen.height)
        let view = CanvasSpace(layout: layouts.shown(on: surface), space: layouts.space(on: surface), scale: scale)

        return ZStack(alignment: .topLeading) {
            SurfaceBackdrop(surface: surface, space: view.space)
                .frame(width: screen.width, height: screen.height)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: screen.width * scale, height: screen.height * scale, alignment: .topLeading)
                .contentShape(Rectangle())
                .onTapGesture { deselect() }
            if drag != nil || isDropTarget {
                blockedZones(view)
            }
            if let target = target(view) {
                outline(target, view: view)
            }
            ForEach(view.layout.widgets) { widget in
                card(widget, view: view)
            }
        }
        .frame(width: screen.width * scale, height: screen.height * scale, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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

    /// Where the widget will land, and the guides it lines up with.
    private func outline(_ target: Target, view: CanvasSpace) -> some View {
        let frame = view.scaled(target.frame)
        let canvas = view.scaled(view.space.bounds)
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: WidgetView.cornerRadius * view.scale, style: .continuous)
                .fill(target.fits ? Color.white.opacity(0.15) : Color.red.opacity(0.3))
                .strokeBorder(target.fits ? Color.white.opacity(0.8) : Color.red, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                .frame(width: frame.width, height: frame.height)
                .offset(x: frame.minX, y: frame.minY)
            ForEach(target.guides.verticalGuides, id: \.self) { x in
                Rectangle().fill(Color.yellow).frame(width: 1, height: canvas.height).offset(x: x * view.scale)
            }
            ForEach(target.guides.horizontalGuides, id: \.self) { y in
                Rectangle().fill(Color.yellow).frame(width: canvas.width, height: 1).offset(y: y * view.scale)
            }
        }
        .allowsHitTesting(false)
    }

    private func card(_ widget: WidgetInstance, view: CanvasSpace) -> some View {
        let frame = view.scaled(view.space.frame(of: widget))
        let isSelected = editor.selection == widget.id
        let moving = drag.flatMap { $0.id == widget.id && $0.kind == .move ? $0.translation : nil }
        let isHidden = surface == .lockScreen
            && WidgetCatalog.kind(widget.kind)?.privacy(for: widget, on: .lockScreen) == .hidden
        return ZStack(alignment: .bottomTrailing) {
            WidgetView(widget: widget, surface: surface, isPreview: true)
                .frame(width: frame.width / view.scale, height: frame.height / view.scale)
                .scaleEffect(view.scale, anchor: .topLeading)
                .frame(width: frame.width, height: frame.height, alignment: .topLeading)
                .opacity(isHidden ? 0.4 : 1)
                .overlay {
                    if isHidden {
                        Image(systemName: "eye.slash.fill")
                            .font(.title2)
                            .foregroundStyle(.white)
                            .help("Hidden on the lock screen")
                    }
                }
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
            RoundedRectangle(cornerRadius: WidgetView.cornerRadius * view.scale, style: .continuous)
                .strokeBorder(Color.accentColor, lineWidth: isSelected ? 3 : 0)
                .allowsHitTesting(false)
        }
        .opacity(moving == nil ? 1 : 0.85)
        .offset(x: frame.minX + (moving?.width ?? 0), y: frame.minY + (moving?.height ?? 0))
        .zIndex(drag?.id == widget.id ? 1 : 0)
    }

    // MARK: Gestures and drops

    private static var snaps: Bool { !NSEvent.modifierFlags.contains(.command) }

    private func moveGesture(_ widget: WidgetInstance, view: CanvasSpace) -> some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { value in
                if editor.selection != widget.id { select(widget.id) }
                drag = Drag(id: widget.id, kind: .move, translation: value.translation, snaps: Self.snaps)
            }
            .onEnded { value in
                let final = Drag(id: widget.id, kind: .move, translation: value.translation, snaps: Self.snaps)
                if let target = target(of: final, view: view) {
                    // A drop slightly over something lands at the nearest place it fits.
                    let moved = layouts.moveWidget(widget.id, to: view.space.center(of: target.frame), on: surface,
                                                   reach: LayoutModel.dropReach)
                    editor.notice = moved ? nil : "There's no room there."
                }
                drag = nil
            }
    }

    private func resizeGesture(_ widget: WidgetInstance, view: CanvasSpace) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                drag = Drag(id: widget.id, kind: .resize, translation: value.translation, snaps: false)
            }
            .onEnded { value in
                let size = view.size(resizing: widget, by: value.translation)
                let resized = layouts.resizeWidget(widget.id, to: size, on: surface)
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
        if let added = layouts.addWidget(kind, near: point, on: surface) {
            select(added.id)
            return true
        }
        editor.notice = "There's no room for \(kind.displayName) there."
        return false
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
            let moved = start.offsetBy(dx: drag.translation.width / view.scale, dy: drag.translation.height / view.scale)
            let (snapped, fits) = view.layout.dragTarget(for: widget.id, at: moved, in: view.space, snapping: drag.snaps)
            return Target(frame: snapped.frame, fits: fits, guides: snapped)
        case .resize:
            let frame = CGRect(origin: start.origin, size: view.size(resizing: widget, by: drag.translation).points)
            return Target(frame: frame, fits: view.layout.canPlace(frame, in: view.space, ignoring: widget.id),
                          guides: SnapResult(frame: frame))
        }
    }

    @ViewBuilder
    private func menu(for widget: WidgetInstance) -> some View {
        if let kind = WidgetCatalog.kind(widget.kind), kind.variants(for: widget.size).count > 1 {
            Picker("Layout", selection: Binding {
                kind.variant(of: layouts.widget(widget.id, on: surface) ?? widget)
            } set: { variant in
                layouts.setVariant(variant, for: widget.id, on: surface)
            }) {
                ForEach(kind.variants(for: widget.size)) { variant in
                    Text(variant.displayName).tag(variant.id)
                }
            }
        }
        if let kind = WidgetCatalog.kind(widget.kind), kind.sizes.count > 1 {
            Picker("Size", selection: Binding {
                layouts.widget(widget.id, on: surface)?.size ?? widget.size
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
            layouts.removeWidget(widget.id, on: surface)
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

/// The surface's maths in the canvas's scaled-down coordinates.
private struct CanvasSpace {
    let layout: SurfaceLayout
    let space: LayoutSpace
    let scale: CGFloat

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
    /// A stand-in for the wallpaper, also behind the layout thumbnails.
    static let wallpaper = LinearGradient(colors: [Color(red: 0.13, green: 0.17, blue: 0.32), Color(red: 0.04, green: 0.05, blue: 0.11)],
                                          startPoint: .top, endPoint: .bottom)

    var body: some View {
        ZStack {
            Self.wallpaper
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
