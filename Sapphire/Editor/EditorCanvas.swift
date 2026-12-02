import SapphireCore
import SapphireWidgets
import SwiftUI

/// The lock screen at a larger scale, for arranging widgets by hand. Widgets are dragged into place, resized by their
/// corner, or dropped in from the library; everything snaps to the grid and stays off the clock and the login,
/// which light up while dragging.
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
    }

    private var surface: Surface { editor.surface }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { proxy in
                canvas(fitting: proxy.size)
            }
            .padding(24)
            Divider()
            HStack {
                if let notice = editor.notice {
                    Label(notice, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                } else {
                    Text("Drag to move · Drag the corner to resize · Right-click for more · Delete removes the selected widget")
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
    }

    // MARK: Canvas

    private func canvas(fitting available: CGSize) -> some View {
        let screen = LayoutModel.mainScreenSize
        let scale = min(available.width / screen.width, available.height / screen.height)
        let layout = layouts.document[surface]
        let (geometry, blocked) = layouts.grid(on: surface)
        let grid = EditorGrid(layout: layout, geometry: geometry, blocked: blocked, scale: scale)

        return ZStack(alignment: .topLeading) {
            LockScreenBackdrop()
                .frame(width: screen.width, height: screen.height)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: screen.width * scale, height: screen.height * scale, alignment: .topLeading)
                .contentShape(Rectangle())
                .onTapGesture {
                    editor.selection = nil
                    isFocused = true
                }
            if drag != nil || isDropTarget {
                cells(grid)
            }
            if let target = target(grid) {
                RoundedRectangle(cornerRadius: WidgetView.cornerRadius * scale, style: .continuous)
                    .fill(target.fits ? Color.white.opacity(0.15) : Color.red.opacity(0.3))
                    .strokeBorder(target.fits ? Color.white.opacity(0.8) : Color.red, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .frame(width: target.frame.width, height: target.frame.height)
                    .offset(x: target.frame.minX, y: target.frame.minY)
                    .allowsHitTesting(false)
            }
            ForEach(layout.normalized(blocked: blocked).widgets) { widget in
                card(widget, grid: grid)
            }
        }
        .frame(width: screen.width * scale, height: screen.height * scale, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .dropDestination(for: String.self) { kinds, location in
            drop(kinds, at: location, scale: scale)
        } isTargeted: { isDropTarget = $0 }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Every cell while dragging, with the ones under the clock and login in red.
    private func cells(_ grid: EditorGrid) -> some View {
        ForEach(0..<grid.layout.rows, id: \.self) { row in
            ForEach(0..<grid.layout.columns, id: \.self) { column in
                let position = GridPosition(column: column, row: row)
                let frame = grid.frame(at: position, size: .small)
                RoundedRectangle(cornerRadius: 10 * grid.scale, style: .continuous)
                    .fill(grid.blocked.contains(position) ? Color.red.opacity(0.22) : Color.white.opacity(0.05))
                    .strokeBorder(Color.white.opacity(0.12))
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: frame.minX, y: frame.minY)
                    .allowsHitTesting(false)
            }
        }
    }

    private func card(_ widget: WidgetInstance, grid: EditorGrid) -> some View {
        let frame = grid.frame(at: widget.position, size: widget.size)
        let isSelected = editor.selection == widget.id
        let moving = drag.flatMap { $0.id == widget.id && $0.kind == .move ? $0.translation : nil }
        let isHidden = surface == .lockScreen
            && WidgetCatalog.kind(widget.kind)?.privacy(for: widget, on: .lockScreen) == .hidden
        return ZStack(alignment: .bottomTrailing) {
            WidgetView(widget: widget, surface: surface, isPreview: true)
                .frame(width: frame.width / grid.scale, height: frame.height / grid.scale)
                .scaleEffect(grid.scale, anchor: .topLeading)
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
                .gesture(moveGesture(widget, grid: grid))
                .contextMenu { menu(for: widget) }
            if isSelected {
                Circle()
                    .fill(Color.accentColor)
                    .strokeBorder(.white, lineWidth: 2)
                    .frame(width: 16, height: 16)
                    .offset(x: 5, y: 5)
                    .gesture(resizeGesture(widget, grid: grid))
                    .help("Drag to resize")
            }
        }
        .frame(width: frame.width, height: frame.height)
        .overlay {
            RoundedRectangle(cornerRadius: WidgetView.cornerRadius * grid.scale, style: .continuous)
                .strokeBorder(Color.accentColor, lineWidth: isSelected ? 3 : 0)
                .allowsHitTesting(false)
        }
        .opacity(moving == nil ? 1 : 0.85)
        .offset(x: frame.minX + (moving?.width ?? 0), y: frame.minY + (moving?.height ?? 0))
        .zIndex(drag?.id == widget.id ? 1 : 0)
    }

    // MARK: Gestures and drops

    private func moveGesture(_ widget: WidgetInstance, grid: EditorGrid) -> some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { value in
                if editor.selection != widget.id { select(widget.id) }
                drag = Drag(id: widget.id, kind: .move, translation: value.translation)
            }
            .onEnded { value in
                let position = grid.position(movingTo: value.translation, from: widget)
                editor.notice = layouts.moveWidget(widget.id, to: position, on: surface) ? nil : "There's no room there."
                drag = nil
            }
    }

    private func resizeGesture(_ widget: WidgetInstance, grid: EditorGrid) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                drag = Drag(id: widget.id, kind: .resize, translation: value.translation)
            }
            .onEnded { value in
                let size = grid.size(resizing: widget, by: value.translation)
                let resized = layouts.resizeWidget(widget.id, to: size, on: surface)
                editor.notice = resized ? nil : "A \(size.displayName.lowercased()) widget doesn't fit there."
                drag = nil
            }
    }

    /// A widget dragged in from the library, centred where it was dropped.
    private func drop(_ kinds: [String], at location: CGPoint, scale: CGFloat) -> Bool {
        guard let kind = kinds.first.flatMap(WidgetCatalog.kind) else { return false }
        let point = CGPoint(x: location.x / scale, y: location.y / scale)
        if let added = layouts.addWidget(kind, near: point, on: surface) {
            select(added.id)
            return true
        }
        editor.notice = "There's no room for \(kind.displayName) there."
        return false
    }

    /// Where the dragged widget would land, and whether it fits there.
    private func target(_ grid: EditorGrid) -> (frame: CGRect, fits: Bool)? {
        guard let drag, let widget = layouts.widget(drag.id, on: surface) else { return nil }
        let position: GridPosition
        let size: WidgetSize
        switch drag.kind {
        case .move:
            position = grid.position(movingTo: drag.translation, from: widget)
            size = widget.size
        case .resize:
            position = widget.position
            size = grid.size(resizing: widget, by: drag.translation)
        }
        let fits = grid.layout.canPlace(size, at: position, blocked: grid.blocked, ignoring: widget.id)
        return (grid.frame(at: position, size: size), fits)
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
        editor.notice = nil
        isFocused = true
    }
}

/// The grid's maths in the canvas's scaled-down coordinates.
private struct EditorGrid {
    let layout: WidgetGrid
    let geometry: GridGeometry
    let blocked: Set<GridPosition>
    let scale: CGFloat

    func frame(at position: GridPosition, size: WidgetSize) -> CGRect {
        let frame = geometry.frame(at: position, span: size.span)
        return CGRect(x: frame.minX * scale, y: frame.minY * scale, width: frame.width * scale, height: frame.height * scale)
    }

    /// The cell a widget snaps to after being dragged by `translation`.
    func position(movingTo translation: CGSize, from widget: WidgetInstance) -> GridPosition {
        let start = geometry.frame(of: widget).origin
        let point = CGPoint(x: start.x + translation.width / scale, y: start.y + translation.height / scale)
        return geometry.position(nearest: point, span: widget.size.span)
    }

    /// The widget's size closest to the box its corner has been dragged to, among the sizes it comes in.
    func size(resizing widget: WidgetInstance, by translation: CGSize) -> WidgetSize {
        let frame = geometry.frame(of: widget)
        let step = geometry.cellSize + geometry.spacing
        let columns = max(1, Int(((frame.width + translation.width / scale + geometry.spacing) / step).rounded()))
        let rows = max(1, Int(((frame.height + translation.height / scale + geometry.spacing) / step).rounded()))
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
