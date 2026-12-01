import SapphireCore
import SapphireWidgets
import SwiftUI

/// What the editor's panes share: which surface is open, which widget is selected, and why the last change didn't work.
@Observable
final class EditorModel {
    var surface: Surface = .lockScreen
    var selection: WidgetInstance.ID?
    var notice: String?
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
