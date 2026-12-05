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
    /// The display being shown, `nil` for the main one. Its own widgets if it has them, otherwise the shared ones.
    var display: DisplayID? {
        didSet {
            guard display != oldValue else { return }
            selection = nil
            notice = nil
        }
    }

    /// What the canvas and the inspector show and change.
    var target: LayoutTarget {
        LayoutTarget(surface: surface, display: display ?? LayoutModel.mainDisplayID)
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
        guard let widget = layouts.widget(id, on: target), widget.size != size else { return }
        let corner = sizeAnchor.flatMap { $0.id == id && $0.placed == widget.center ? $0.corner : nil }
            ?? layouts.space(on: target).frame(of: widget).origin
        guard layouts.resizeWidget(id, to: size, corner: corner, on: target),
              let resized = layouts.widget(id, on: target)
        else {
            notice = "There's no room for a \(size.displayName.lowercased()) widget."
            return
        }
        sizeAnchor = (id, corner, resized.center)
        notice = nil
    }

    /// Goes to where an undone or redone change was, with its widget selected if it's there, so it's never undone
    /// out of sight. A change to the shared widgets stays on the display being shown.
    func reveal(_ change: LayoutModel.Reverted, in layouts: LayoutModel) {
        surface = change.target.surface
        if let display = change.target.display {
            if display == LayoutModel.mainDisplayID {
                self.display = nil
            } else if layouts.displays.contains(where: { $0.id == display }) {
                self.display = display
            }
        }
        if let widget = change.widget, layouts.widget(widget, on: target) != nil {
            selection = widget
        } else if let selection, layouts.widget(selection, on: target) == nil {
            self.selection = nil
        }
        notice = nil
    }
}

/// The editor: surfaces and the widget library on the left, the canvas in the middle, and the selected widget's
/// settings on the right. How much it shows around them is picked in the toolbar (`EditorStyle`).
struct EditorView: View {
    @Environment(LayoutModel.self) private var layouts
    @Environment(ThemeLibrary.self) private var library
    @Environment(Sharing.self) private var sharing
    @State private var editor: EditorModel
    @State private var showsInspector = true
    @State private var showsSetups = false
    @AppStorage(EditorStyle.key) private var pickedStyle = EditorStyle.standard
    private let styleOverride: EditorStyle?

    init(editor: EditorModel = EditorModel(), style: EditorStyle? = nil) {
        _editor = State(initialValue: editor)
        styleOverride = style
    }

    private var style: EditorStyle { styleOverride ?? pickedStyle }

    /// Ends typing in a field, so what's typed is part of what the toolbar's Undo takes back. ⌘Z while typing
    /// undoes in the field first (`EditorWindowDelegate`).
    private func finishTyping() {
        guard let window = NSApp.keyWindow, window.firstResponder is NSText else { return }
        window.makeFirstResponder(nil)
    }

    var body: some View {
        @Bindable var sharing = sharing
        NavigationSplitView {
            WidgetLibrary(editor: editor)
                .navigationSplitViewColumnWidth(min: 200, ideal: style == .maximal ? 270 : 220, max: 320)
        } detail: {
            EditorCanvas(editor: editor)
                .inspector(isPresented: $showsInspector) {
                    WidgetInspector(editor: editor)
                        .inspectorColumnWidth(min: 240, ideal: 270, max: 340)
                }
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    finishTyping()
                    layouts.undo()
                } label: {
                    Label("Undo", systemImage: "arrow.uturn.backward")
                }
                .help(layouts.undoName.map { "Undo \($0) (⌘Z)" } ?? "Nothing to undo")
                .disabled(layouts.undoName == nil)
                Button {
                    finishTyping()
                    layouts.redo()
                } label: {
                    Label("Redo", systemImage: "arrow.uturn.forward")
                }
                .help(layouts.redoName.map { "Redo \($0) (⇧⌘Z)" } ?? "Nothing to redo")
                .disabled(layouts.redoName == nil)
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showsSetups = true
                } label: {
                    Label("Setups", systemImage: "square.grid.3x3.topleft.filled")
                }
                .help("Start from one of Sapphire's setups")
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Import…") {
                        Task { await sharing.importFiles() }
                    }
                    Divider()
                    Button("Export Setup…") {
                        Task { await sharing.exportSetup() }
                    }
                    Button("Export \(editor.surface.displayName) Theme…") {
                        let theme = layouts.document[editor.surface].theme
                        Task { await sharing.export(NamedTheme(name: library.matching(theme)?.name ?? "My Theme", theme: theme)) }
                    }
                } label: {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                .help("Pass on your setup or a theme, or take in someone else's")
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Picker("Editor Style", selection: $pickedStyle) {
                        ForEach(EditorStyle.allCases) { style in
                            Label(style.displayName, systemImage: style.symbol).tag(style)
                        }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label("Style", systemImage: style.symbol)
                }
                .help("How much the editor shows: \(style.displayName). \(style.summary)")
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showsInspector.toggle()
                } label: {
                    Label("Inspector", systemImage: "sidebar.right")
                }
                .help(showsInspector ? "Hide the inspector" : "Show the inspector")
            }
        }
        .environment(\.editorStyle, style)
        .frame(minWidth: 960, minHeight: 560)
        .onChange(of: layouts.reverted) { _, change in
            if let change { editor.reveal(change, in: layouts) }
        }
        .sheet(isPresented: $showsSetups) {
            SetupGallery()
        }
        .sheet(item: $sharing.incoming, onDismiss: { sharing.presentNext() }) { incoming in
            ImportSheet(incoming: incoming, surface: editor.surface)
        }
        .alert(sharing.problem ?? "", isPresented: Binding { sharing.problem != nil } set: { if !$0 { sharing.problem = nil } }) {
            Button("OK") {}
        }
    }
}
