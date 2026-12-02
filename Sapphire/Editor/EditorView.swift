import SapphireCore
import SapphireWidgets
import SwiftUI

/// What the editor's panes share: which surface is open, which widget is selected, and why the last change didn't work.
@Observable
final class EditorModel {
    var surface: Surface = .lockScreen {
        didSet {
            guard surface != oldValue else { return }
            selection = nil
            notice = nil
        }
    }
    var selection: WidgetInstance.ID? {
        didSet {
            // Picking a widget shows its settings, even if the surface's were showing.
            if selection != oldValue { showsSurfaceSettings = selection == nil }
        }
    }
    /// Whether the inspector shows the whole surface's settings while a widget is selected.
    var showsSurfaceSettings = true
    var notice: String?

    /// Where the last widget given a new size from a menu was before that, and where it went. While it stays there,
    /// sizes keep being picked from its first place, so going back to the old size puts it back.
    @ObservationIgnored private var sizeAnchor: (id: WidgetInstance.ID, corner: CGPoint, placed: RelativePoint)?

    /// Gives a widget a new size, keeping its top-left corner where it is: if the new size would cover the clock,
    /// the login or another widget, it shifts as little as it can.
    func setSize(_ size: WidgetSize, of id: WidgetInstance.ID, in layouts: LayoutModel) {
        guard let widget = layouts.widget(id, on: surface), widget.size != size else { return }
        let corner = sizeAnchor.flatMap { $0.id == id && $0.placed == widget.center ? $0.corner : nil }
            ?? layouts.space(on: surface).frame(of: widget).origin
        guard layouts.resizeWidget(id, to: size, corner: corner, on: surface),
              let resized = layouts.widget(id, on: surface)
        else {
            notice = "There's no room for a \(size.displayName.lowercased()) widget."
            return
        }
        sizeAnchor = (id, corner, resized.center)
        notice = nil
    }
}

/// The editor: surfaces and the widget library on the left, the canvas in the middle, and the selected widget's
/// settings on the right.
struct EditorView: View {
    @State private var editor = EditorModel()
    @State private var showsInspector = true

    var body: some View {
        NavigationSplitView {
            WidgetLibrary(editor: editor)
                .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 280)
        } detail: {
            EditorCanvas(editor: editor)
                .inspector(isPresented: $showsInspector) {
                    WidgetInspector(editor: editor)
                        .inspectorColumnWidth(min: 240, ideal: 270, max: 340)
                }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showsInspector.toggle()
                } label: {
                    Label("Inspector", systemImage: "sidebar.right")
                }
                .help(showsInspector ? "Hide the inspector" : "Show the inspector")
            }
        }
        .frame(minWidth: 960, minHeight: 560)
    }
}
