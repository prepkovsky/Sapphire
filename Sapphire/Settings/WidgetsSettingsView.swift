import SapphireCore
import SapphireWidgets
import SwiftUI

/// A glance at the lock screen and the desktop, and their switches. Widgets are arranged and set up in the editor.
struct WidgetsSettingsView: View {
    @Environment(LockScreenHost.self) private var lockScreen
    @Environment(DesktopHost.self) private var desktop
    @Environment(LayoutEditorWindow.self) private var editor
    @State private var surface = Surface.lockScreen

    var body: some View {
        @Bindable var lockScreen = lockScreen
        @Bindable var desktop = desktop
        Form {
            Section {
                Picker("Surface", selection: $surface) {
                    Text("Lock Screen").tag(Surface.lockScreen)
                    Text("Desktop").tag(Surface.desktop)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                LayoutPreview(surface: surface)
                switch surface {
                case .lockScreen: Toggle("Show widgets on the lock screen", isOn: $lockScreen.isEnabled)
                case .desktop: Toggle("Show widgets on the desktop", isOn: $desktop.isEnabled)
                }
            } footer: {
                HStack {
                    Text("Add, arrange and set up widgets in the editor.")
                    Spacer()
                    Button("Open Editor…") { editor.show() }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 560)
        .fixedSize()
    }
}

/// The surface on the main display, scaled down, with the real widgets where they'll appear. Follows every change.
struct LayoutPreview: View {
    @Environment(LayoutModel.self) private var layouts
    let surface: Surface

    var body: some View {
        let screen = LayoutModel.mainScreenSize
        // What the main display shows, which may be widgets of its own.
        let target = LayoutTarget(surface: surface, display: LayoutModel.mainDisplayID)
        let space = layouts.space(on: target)
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                SurfaceBackdrop(surface: surface, space: space)
                let layout = layouts.shown(on: target)
                ForEach(layout.widgets) { widget in
                    let frame = space.frame(of: widget)
                    WidgetView(widget: widget, theme: layout.theme, surface: surface, isPreview: true)
                        .frame(width: frame.width, height: frame.height)
                        .offset(x: frame.minX, y: frame.minY)
                }
            }
            .frame(width: screen.width, height: screen.height, alignment: .topLeading)
            .scaleEffect(proxy.size.width / screen.width, anchor: .topLeading)
        }
        .aspectRatio(screen.width / screen.height, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .allowsHitTesting(false)
        .accessibilityLabel(surface == .lockScreen ? "Preview of the lock screen with its widgets" : "Preview of the desktop with its widgets")
    }
}
