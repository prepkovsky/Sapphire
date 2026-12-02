import SapphireCore
import SapphireWidgets
import SwiftUI

/// The editor's sidebar: the surfaces, and every widget there is. Clicking a widget selects it on the canvas to
/// edit it; widgets are dragged onto the canvas, or added to the first free spot with their button.
struct WidgetLibrary: View {
    @Environment(LayoutModel.self) private var layouts
    @Bindable var editor: EditorModel

    var body: some View {
        List(selection: $editor.surface) {
            Section("Surfaces") {
                Label("Lock Screen", systemImage: "lock.display")
                    .tag(Surface.lockScreen)
                HStack {
                    Label("Desktop", systemImage: "menubar.dock.rectangle")
                    Spacer()
                    Text("Soon").font(.caption).foregroundStyle(.secondary)
                }
                .foregroundStyle(.secondary)
                .selectionDisabled()
            }
            Section("Widgets") {
                ForEach(WidgetCatalog.all) { kind in
                    row(kind)
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            Text("Click a widget to edit it. Drag one onto the lock screen, or click + to add it.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(12)
        }
    }

    private func row(_ kind: WidgetKind) -> some View {
        let placed = placed(kind)
        let isSelected = placed.contains { $0.id == editor.selection }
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
            .help("Add \(kind.displayName)")
        }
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
        layouts.document[editor.surface].normalized(blocked: layouts.blockedCells(on: editor.surface))
            .widgets.filter { $0.kind == kind.id }
    }

    /// Where it is if it's placed, or the sizes it comes in if not.
    private func subtitle(_ kind: WidgetKind, placed: [WidgetInstance]) -> String {
        switch placed.count {
        case 0: kind.sizes.map(\.displayName).joined(separator: ", ")
        case 1: "\(placed[0].size.displayName) on the \(surfaceName)"
        default: "\(placed.count) on the \(surfaceName)"
        }
    }

    private var surfaceName: String {
        editor.surface == .lockScreen ? "lock screen" : "desktop"
    }

    /// Selects this kind's widget to edit it. With several, each click moves on to the next.
    private func select(_ kind: WidgetKind) {
        let placed = placed(kind)
        guard !placed.isEmpty else {
            editor.notice = "\(kind.displayName) isn't on the \(surfaceName) yet. Drag it in, or click + to add it."
            return
        }
        let current = placed.firstIndex { $0.id == editor.selection }
        editor.selection = placed[current.map { ($0 + 1) % placed.count } ?? 0].id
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
