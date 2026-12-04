import SapphireCore
import SwiftUI

/// Which display the canvas shows, and whether it has widgets of its own on the surface or the ones every display
/// shares. Only there while more than one display is connected, or one that isn't has widgets of its own.
struct DisplayBar: View {
    @Environment(LayoutModel.self) private var layouts
    @Environment(\.editorStyle) private var style
    @Bindable var editor: EditorModel
    @State private var confirmsShared = false

    var body: some View {
        let connected = layouts.displays
        let away = layouts.document.displays.filter { own in !connected.contains { $0.id == own.id } }
        if connected.count > 1 || !away.isEmpty, let current = current(in: connected) {
            let hasOwn = layouts.document.hasOwnLayout(current.id, on: editor.surface)
            let bar = HStack(spacing: 10) {
                picker(connected, away: away, current: current)
                // The whole sentence where it fits, and just what it is where it doesn't.
                ViewThatFits(in: .horizontal) {
                    Text(status(of: current, hasOwn: hasOwn))
                    Text(hasOwn ? "Its own widgets" : "Shared widgets")
                }
                .foregroundStyle(.secondary)
                .lineLimit(1)
                Spacer(minLength: 8)
                if hasOwn {
                    Button("Use Shared Widgets…") { confirmsShared = true }
                } else if !current.isMain {
                    Button("Give It Its Own Widgets") {
                        editor.selection = nil
                        layouts.giveOwnLayout(to: current, on: editor.surface)
                    }
                    .help("Starts as a copy of the shared widgets, which you then change for this display alone")
                }
            }
            .font(.callout)
            .confirmationDialog("Show the shared widgets on \(current.name)?", isPresented: $confirmsShared) {
                Button("Use Shared Widgets", role: .destructive) {
                    editor.selection = nil
                    layouts.removeOwnLayout(of: current.id, on: editor.surface)
                }
            } message: {
                Text("Its own widgets on the \(editor.surface.displayName.lowercased()) are removed.")
            }
            switch style {
            case .maximal:
                bar
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .glassCapsule()
                    .padding(.horizontal, 24)
                    .padding(.top, 10)
            case .standard, .minimal:
                VStack(spacing: 0) {
                    bar
                        .padding(.horizontal, style == .minimal ? 14 : 20)
                        .padding(.vertical, 8)
                    Divider()
                }
            }
        }
    }

    /// The display picked, or the main one if that's gone.
    private func current(in connected: [DisplayInfo]) -> DisplayInfo? {
        connected.first { $0.id == editor.display } ?? connected.first { $0.isMain } ?? connected.first
    }

    private func picker(_ connected: [DisplayInfo], away: [DisplayLayout], current: DisplayInfo) -> some View {
        Menu {
            Picker("Display", selection: Binding {
                current.id
            } set: { id in
                editor.display = connected.first { $0.id == id }?.isMain == true ? nil : id
            }) {
                ForEach(connected) { display in
                    Text(name(of: display, among: connected)
                         + (layouts.document.hasOwnLayout(display.id, on: editor.surface) ? " · Its Own Widgets" : ""))
                        .tag(display.id)
                }
            }
            .pickerStyle(.inline)
            if !away.isEmpty {
                Section("Not Connected") {
                    ForEach(away, id: \.id) { display in
                        Button("Forget \(display.name)'s Widgets", role: .destructive) {
                            layouts.forgetDisplay(display.id)
                        }
                    }
                }
            }
        } label: {
            Label(name(of: current, among: connected), systemImage: current.isMain ? "laptopcomputer" : "display")
        }
        .fixedSize()
        .help("The display the canvas shows")
    }

    private func status(of display: DisplayInfo, hasOwn: Bool) -> String {
        if hasOwn { return "Its own widgets, in the shared theme." }
        return display.isMain
            ? "Shared widgets, on every display without its own."
            : "Shared widgets: changes reach every display without its own."
    }

    /// Two displays of the same model are told apart by number.
    private func name(of display: DisplayInfo, among displays: [DisplayInfo]) -> String {
        let alike = displays.filter { $0.name == display.name }
        guard alike.count > 1, let index = alike.firstIndex(of: display) else {
            return display.isMain ? "\(display.name) (Main)" : display.name
        }
        return "\(display.name) \(index + 1)" + (display.isMain ? " (Main)" : "")
    }
}
