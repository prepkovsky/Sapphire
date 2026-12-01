import SapphireCore
import SapphireWidgets
import SwiftUI

/// The editor's sidebar: the surfaces, and every widget there is. Widgets are dragged onto the canvas, or added to
/// the first free spot with their button.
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
            Text("Drag a widget onto the lock screen, or click + to add it.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(12)
        }
    }

    private func row(_ kind: WidgetKind) -> some View {
        HStack(spacing: 10) {
            Image(systemName: kind.symbol)
                .font(.system(size: 15))
                .frame(width: 30, height: 30)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(kind.displayName)
                Text(kind.sizes.map(\.displayName).joined(separator: ", "))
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
        .selectionDisabled()
        .draggable(kind.id) {
            Label(kind.displayName, systemImage: kind.symbol)
                .padding(8)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        }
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
