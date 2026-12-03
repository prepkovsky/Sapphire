import SapphireCore
import SapphireWidgets
import SwiftUI

/// The editor's sidebar: the surfaces, and every widget there is, by category. Clicking a widget selects it on the
/// canvas to edit it; widgets are dragged onto the canvas, or added to the first free spot with their button.
struct WidgetLibrary: View {
    @Environment(LayoutModel.self) private var layouts
    @Bindable var editor: EditorModel

    var body: some View {
        List(selection: $editor.surface) {
            Section("Surfaces") {
                Label("Lock Screen", systemImage: "lock.display")
                    .tag(Surface.lockScreen)
                Label("Desktop", systemImage: "menubar.dock.rectangle")
                    .tag(Surface.desktop)
            }
            ForEach(WidgetCategory.allCases, id: \.self) { category in
                Section(category.displayName) {
                    ForEach(WidgetCatalog.all.filter { $0.category == category }) { kind in
                        row(kind)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        // A bar of its own, so the list scrolls under it rather than showing through the text.
        .safeAreaInset(edge: .bottom, spacing: 0) {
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

    private func row(_ kind: WidgetKind) -> some View {
        let placed = placed(kind)
        let isSelected = placed.contains { $0.id == editor.selection }
        let isAllowed = kind.allows(editor.surface)
        return HStack(spacing: 10) {
            Image(systemName: kind.symbol)
                .font(.system(size: 15))
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .frame(width: 30, height: 30)
                .background(isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary),
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(kind.displayName)
                    .fontWeight(isSelected ? .semibold : .regular)
                Text(subtitle(kind, placed: placed))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button {
                add(kind)
            } label: {
                Image(systemName: "plus.circle.fill")
            }
            .buttonStyle(.borderless)
            .disabled(!isAllowed)
            .help(isAllowed ? "Add \(kind.displayName)" : Self.notAllowed(kind, on: editor.surface))
        }
        .opacity(isAllowed ? 1 : 0.5)
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture { select(kind) }
        .selectionDisabled()
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(placed.isEmpty ? "Not on the \(surfaceName) yet" : "Selects it to edit")
        .draggable(kind.id) {
            Label(kind.displayName, systemImage: kind.symbol)
                .padding(8)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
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
