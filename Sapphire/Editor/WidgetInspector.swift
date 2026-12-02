import SapphireCore
import SapphireWidgets
import SwiftUI

/// The editor's right-hand pane: the selected widget's settings, or the surface's when nothing is selected.
struct WidgetInspector: View {
    @Environment(LayoutModel.self) private var layouts
    @Environment(LockScreenHost.self) private var lockScreen
    @Environment(DesktopHost.self) private var desktop
    @Bindable var editor: EditorModel

    var body: some View {
        if let id = editor.selection, let widget = layouts.widget(id, on: editor.surface) {
            settings(for: widget)
        } else {
            surfaceSettings
        }
    }

    private var surfaceSettings: some View {
        @Bindable var lockScreen = lockScreen
        @Bindable var desktop = desktop
        return Form {
            switch editor.surface {
            case .lockScreen:
                Section("Lock Screen") {
                    Toggle("Show widgets", isOn: $lockScreen.isEnabled)
                    LabeledContent("Widgets", value: "\(layouts.document[editor.surface].widgets.count)")
                }
            case .desktop:
                Section {
                    Toggle("Show widgets", isOn: $desktop.isEnabled)
                    LabeledContent("Widgets", value: "\(layouts.document[editor.surface].widgets.count)")
                } header: {
                    Text("Desktop")
                } footer: {
                    Text("Widgets sit on the desktop of every display and every Space, behind your windows. A widget covers any desktop icon under it.")
                }
            }
            Section {
                let widgets = layouts.document[editor.surface].widgets
                Toggle("Monochrome widgets", isOn: Binding {
                    !widgets.isEmpty && widgets.allSatisfy(\.isMonochrome)
                } set: { isOn in
                    layouts.setMonochrome(isOn, on: editor.surface)
                })
                .disabled(widgets.isEmpty)
            } footer: {
                Text("Turns every widget black and white, or back. Each widget can also be set on its own.")
            }
            if editor.surface == .lockScreen {
                Section {
                    Toggle("Arrange on the lock screen", isOn: $lockScreen.isArranging)
                        .disabled(!lockScreen.isEnabled)
                } footer: {
                    Text("Next time you lock your Mac, drag the widgets into place right on the lock screen. Their buttons don't work while you arrange, so this turns off when you unlock.")
                }
            }
            Section {
                Text("Select a widget to change it, or drag one in from the sidebar.")
                    .foregroundStyle(.secondary)
            }
            if layouts.isReadOnly {
                Section {
                    Text("Your layout was saved by a newer version of Sapphire, so changes here won't be saved.")
                        .foregroundStyle(.orange)
                }
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private func settings(for widget: WidgetInstance) -> some View {
        let kind = WidgetCatalog.kind(widget.kind)
        Form {
            Section {
                Label(kind?.displayName ?? widget.kind, systemImage: kind?.symbol ?? "questionmark.square.dashed")
                    .font(.headline)
            }
            if let kind, kind.sizes.count > 1 {
                Section("Size") {
                    Picker("Size", selection: Binding {
                        layouts.widget(widget.id, on: editor.surface)?.size ?? widget.size
                    } set: { size in
                        editor.setSize(size, of: widget.id, in: layouts)
                    }) {
                        ForEach(kind.sizes, id: \.self) { size in
                            Text(size.displayName).tag(size)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
            }
            if let kind, kind.variants(for: widget.size).count > 1 {
                Section {
                    LayoutPicker(widget: widget, kind: kind, surface: editor.surface)
                } header: {
                    Text("Layout")
                } footer: {
                    Text("Each size remembers its own layout.")
                }
            }
            Section {
                BackgroundControls(widget: widget, surface: editor.surface)
            } header: {
                Text("Background")
            } footer: {
                let background = widget.background ?? .standard
                if widget.isMonochrome, background.style != .none {
                    Text(background.style.summary + " While the widget is monochrome, it's neutral glass instead: a light blur with a soft white sheen.")
                } else {
                    Text(background.style.summary
                         + (background.tint != nil && background.style != .solid ? " The tint's opacity sets how strong it is." : ""))
                }
            }
            Section {
                Toggle("Monochrome", isOn: Binding {
                    layouts.widget(widget.id, on: editor.surface)?.isMonochrome ?? false
                } set: { isOn in
                    layouts.setMonochrome(isOn, for: widget.id, on: editor.surface)
                })
            } footer: {
                Text("Black and white: artwork goes grey, coloured details take the text's colour, and the background becomes neutral glass, a light blur with a soft white sheen. Your own background comes back when you turn this off.")
            }
            options(for: widget)
            Section {
                Button("Remove Widget", role: .destructive) {
                    layouts.removeWidget(widget.id, on: editor.surface)
                    editor.selection = nil
                }
            }
        }
        .formStyle(.grouped)
    }

    /// Each widget's own settings.
    @ViewBuilder
    private func options(for widget: WidgetInstance) -> some View {
        switch widget.kind {
        case NowPlayingWidget.kind:
            Section {
                Toggle("Hide when nothing is playing", isOn: Binding {
                    layouts.widget(widget.id, on: editor.surface).map { LayoutModel.options(of: $0, as: NowPlayingWidget.self).hidesWhenEmpty } ?? false
                } set: { hides in
                    layouts.updateOptions(of: widget.id, as: NowPlayingWidget.self, on: editor.surface) { $0.hidesWhenEmpty = hides }
                })
            } footer: {
                Text("Hides when no app has a song or video loaded, for example after quitting Spotify or closing the YouTube tab, and comes back when one plays. A paused song keeps it, so you can play it again.")
            }
            Section {
                Toggle("Playing bars", isOn: Binding {
                    layouts.widget(widget.id, on: editor.surface).map { LayoutModel.options(of: $0, as: NowPlayingWidget.self).showsPlayingBars } ?? true
                } set: { shows in
                    layouts.updateOptions(of: widget.id, as: NowPlayingWidget.self, on: editor.surface) { $0.showsPlayingBars = shows }
                })
            } footer: {
                Text("Little bars in the corner that bounce while something plays and rest when it's paused.")
            }
            if editor.surface == .lockScreen {
                Section {
                    Picker("Shows", selection: privacyBinding(for: widget, default: NowPlayingWidget.defaultPrivacy)) {
                        Text("Song and artwork").tag(PrivacyLevel.full)
                        Text("Just “Playing”").tag(PrivacyLevel.redacted)
                        Text("Nothing").tag(PrivacyLevel.hidden)
                    }
                    .pickerStyle(.radioGroup)
                } header: {
                    Text("On the Lock Screen")
                } footer: {
                    Text("Anyone at your Mac can see the lock screen, so you can show less there.")
                }
            }
            Section {
                Toggle("Lyrics", isOn: Binding {
                    layouts.widget(widget.id, on: editor.surface).map(LayoutModel.showsLyrics) ?? false
                } set: { shows in
                    layouts.setShowsLyrics(shows, for: widget.id, on: editor.surface)
                })
                .disabled(!LayoutModel.hasRoomForLyrics(widget))
            } footer: {
                Text(!LayoutModel.hasRoomForLyrics(widget)
                     ? (widget.size == .small ? "Small widgets have no room for lyrics." : "This layout has no room for lyrics.")
                     : "Shows the line being sung. Lyrics come from LRCLIB (lrclib.net), which receives each new song's title, artist, album and length.")
            }
        case ClockWidget.kind:
            Section {
                Toggle("Show seconds", isOn: Binding {
                    layouts.widget(widget.id, on: editor.surface).map { LayoutModel.options(of: $0, as: ClockWidget.self).showsSeconds } ?? false
                } set: { shows in
                    layouts.updateOptions(of: widget.id, as: ClockWidget.self, on: editor.surface) { $0.showsSeconds = shows }
                })
            }
        default:
            EmptyView()
        }
    }

    private func privacyBinding(for widget: WidgetInstance, default defaultPrivacy: PrivacyLevel) -> Binding<PrivacyLevel> {
        Binding {
            layouts.widget(widget.id, on: editor.surface)?.privacy ?? defaultPrivacy
        } set: { privacy in
            // The default is stored as `nil`, so the widget follows it if it ever changes.
            layouts.setPrivacy(privacy == defaultPrivacy ? nil : privacy, for: widget.id, on: editor.surface)
        }
    }
}
