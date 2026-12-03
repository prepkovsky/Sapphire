import SapphireCore
import SapphireWidgets
import SwiftUI

/// The editor's sidebar: the surfaces, and every widget there is, by category. Clicking a widget selects it on the
/// canvas to edit it; widgets are dragged onto the canvas, or added to the first free spot with their button.
struct WidgetLibrary: View {
    @Environment(LayoutModel.self) private var layouts
    @Environment(\.editorStyle) private var style
    @Bindable var editor: EditorModel

    var body: some View {
        List(selection: $editor.surface) {
            Section("Surfaces") {
                ForEach(Surface.allCases, id: \.self) { surface in
                    Label {
                        Text(surface.displayName)
                    } icon: {
                        WidgetIcon(symbol: surface.symbol, color: surface.color, size: 22)
                    }
                    .tag(surface)
                }
            }
            ForEach(WidgetCategory.allCases, id: \.self) { category in
                let kinds = WidgetCatalog.all.filter { $0.category == category }
                Section(category.displayName) {
                    if style == .maximal {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                            ForEach(kinds) { card($0) }
                        }
                        .padding(.vertical, 4)
                        .selectionDisabled()
                    } else {
                        ForEach(kinds) { row($0) }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        // A bar of its own, so the list scrolls under it rather than showing through the text.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if style.explains {
                VStack(spacing: 0) {
                    Divider()
                    Text("Click a widget to edit it. Drag one onto the \(surfaceName), or click + to add it.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                }
                .background(.bar)
            }
        }
    }

    /// A row with the widget's icon, name and, unless minimal, where it is; minimal marks a placed widget with a dot.
    private func row(_ kind: WidgetKind) -> some View {
        let placed = placed(kind)
        let isSelected = placed.contains { $0.id == editor.selection }
        let isAllowed = kind.allows(editor.surface)
        let iconSize: CGFloat = style == .minimal ? 22 : 30
        return HStack(spacing: style == .minimal ? 8 : 10) {
            WidgetIcon(symbol: kind.symbol, color: kind.color, size: iconSize)
                .overlay {
                    if isSelected {
                        RoundedRectangle(cornerRadius: iconSize * 0.26 + 3, style: .continuous)
                            .strokeBorder(Color.accentColor, lineWidth: 2)
                            .padding(-3)
                    }
                }
            VStack(alignment: .leading, spacing: 1) {
                Text(kind.displayName)
                    .fontWeight(isSelected ? .semibold : .regular)
                if style.explains {
                    Text(subtitle(kind, placed: placed))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if style == .minimal, !placed.isEmpty {
                Circle()
                    .fill(kind.color)
                    .frame(width: 6, height: 6)
                    .help(subtitle(kind, placed: placed))
            }
            Spacer(minLength: 0)
            addButton(kind, isAllowed: isAllowed)
        }
        .opacity(isAllowed ? 1 : 0.5)
        .padding(.vertical, style == .minimal ? 0 : 2)
        .contentShape(Rectangle())
        .onTapGesture { select(kind) }
        .selectionDisabled()
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(placed.isEmpty ? "Not on the \(surfaceName) yet" : "Selects it to edit")
        .draggable(kind.id) { dragPreview(kind) }
    }

    /// A card in the widget's colour, two to a row: its symbol, name and where it is, with + in the corner.
    private func card(_ kind: WidgetKind) -> some View {
        let placed = placed(kind)
        let isSelected = placed.contains { $0.id == editor.selection }
        let isAllowed = kind.allows(editor.surface)
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let ink: Color = kind.color.prefersDarkText ? .black.opacity(0.78) : .white
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top) {
                Image(systemName: kind.symbol)
                    .font(.system(size: 20, weight: .semibold))
                    .frame(height: 24)
                Spacer(minLength: 0)
                Button {
                    add(kind)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 10, weight: .heavy))
                        .frame(width: 20, height: 20)
                        .background(ink.opacity(0.2), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!isAllowed)
                .help(isAllowed ? "Add \(kind.displayName)" : Self.notAllowed(kind, on: editor.surface))
            }
            Spacer(minLength: 10)
            Text(kind.displayName)
                .font(.system(size: 12.5, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(cardSubtitle(kind, placed: placed))
                .font(.system(size: 10.5, weight: .medium))
                .opacity(0.75)
                .lineLimit(1)
        }
        .foregroundStyle(ink)
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 86, alignment: .topLeading)
        .background {
            shape.fill(kind.color.gradient)
            // Light catching the top of the card.
            shape.fill(LinearGradient(colors: [.white.opacity(0.22), .clear], startPoint: .top, endPoint: .center))
        }
        .overlay {
            shape.strokeBorder(.white.opacity(isSelected ? 0.95 : 0.15), lineWidth: isSelected ? 2.5 : 1)
        }
        .shadow(color: kind.color.opacity(isAllowed ? 0.35 : 0), radius: 6, y: 3)
        .saturation(isAllowed ? 1 : 0)
        .opacity(isAllowed ? 1 : 0.5)
        .contentShape(shape)
        .onTapGesture { select(kind) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(kind.displayName)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(placed.isEmpty ? "Not on the \(surfaceName) yet" : "Selects it to edit")
        .draggable(kind.id) { dragPreview(kind) }
    }

    private func addButton(_ kind: WidgetKind, isAllowed: Bool) -> some View {
        Button {
            add(kind)
        } label: {
            Image(systemName: "plus.circle.fill")
        }
        .buttonStyle(.borderless)
        .disabled(!isAllowed)
        .help(isAllowed ? "Add \(kind.displayName)" : Self.notAllowed(kind, on: editor.surface))
    }

    private func dragPreview(_ kind: WidgetKind) -> some View {
        HStack(spacing: 8) {
            WidgetIcon(symbol: kind.symbol, color: kind.color, size: 24)
            Text(kind.displayName)
        }
        .padding(8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
    }

    /// Short enough for a card: where it is, or the sizes it comes in.
    private func cardSubtitle(_ kind: WidgetKind, placed: [WidgetInstance]) -> String {
        if !kind.allows(editor.surface) { return kind.allows(.desktop) ? "Desktop only" : "Lock screen only" }
        return switch placed.count {
        case 0: kind.sizes.map(\.displayName).joined(separator: " · ")
        case 1: "\(placed[0].size.displayName) · placed"
        default: "\(placed.count) placed"
        }
    }

    /// This kind's widgets on the surface, as the canvas shows them, in the order they were added.
    private func placed(_ kind: WidgetKind) -> [WidgetInstance] {
        layouts.shown(on: editor.surface).widgets.filter { $0.kind == kind.id }
    }

    /// Where it is if it's placed, or the sizes it comes in if not.
    private func subtitle(_ kind: WidgetKind, placed: [WidgetInstance]) -> String {
        if !kind.allows(editor.surface) { return kind.allows(.desktop) ? "Desktop only" : "Lock screen only" }
        return switch placed.count {
        case 0: kind.sizes.map(\.displayName).joined(separator: ", ")
        case 1: "\(placed[0].size.displayName) on the \(surfaceName)"
        default: "\(placed.count) on the \(surfaceName)"
        }
    }

    private var surfaceName: String {
        editor.surface == .lockScreen ? "lock screen" : "desktop"
    }

    /// Why a widget can't go on a surface.
    static func notAllowed(_ kind: WidgetKind, on surface: Surface) -> String {
        surface == .lockScreen
            ? "\(kind.displayName) only goes on the desktop, so nobody can use it without unlocking the Mac."
            : "\(kind.displayName) only goes on the lock screen."
    }

    /// Selects this kind's widget to edit it. With several, each click moves on to the next.
    private func select(_ kind: WidgetKind) {
        guard kind.allows(editor.surface) else {
            editor.notice = Self.notAllowed(kind, on: editor.surface)
            return
        }
        let placed = placed(kind)
        guard !placed.isEmpty else {
            editor.notice = "\(kind.displayName) isn't on the \(surfaceName) yet. Drag it in, or click + to add it."
            return
        }
        let current = placed.firstIndex { $0.id == editor.selection }
        editor.selection = placed[current.map { ($0 + 1) % placed.count } ?? 0].id
        editor.showsSurfaceSettings = false
        editor.notice = nil
    }

    private func add(_ kind: WidgetKind) {
        if let added = layouts.addWidget(kind, on: editor.surface) {
            editor.selection = added.id
            editor.notice = nil
        } else {
            editor.notice = "There's no room for another \(kind.displayName) widget. Remove or shrink one first."
        }
    }
}
