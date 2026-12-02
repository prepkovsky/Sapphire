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
        let selected = editor.selection.flatMap { layouts.widget($0, on: editor.surface) }
        VStack(spacing: 0) {
            if let selected {
                // The whole surface's settings stay a click away while a widget is selected.
                Picker("Settings for", selection: $editor.showsSurfaceSettings) {
                    Text(editor.surface == .lockScreen ? "Lock Screen" : "Desktop").tag(true)
                    Text(WidgetCatalog.kind(selected.kind)?.displayName ?? "Widget").tag(false)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 4)
            }
            if let selected, !editor.showsSurfaceSettings {
                settings(for: selected)
            } else {
                surfaceSettings
            }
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
            let widgets = layouts.document[editor.surface].widgets
            if !widgets.isEmpty {
                Section {
                    SurfaceBackgroundControls(surface: editor.surface)
                } header: {
                    Text("Background for All Widgets")
                } footer: {
                    Text(widgets.allSatisfy(\.isMonochrome)
                         ? "Every widget is monochrome, so they're all neutral glass. Their own backgrounds come back when monochrome is off."
                         : "Changes every widget's background at once. Each widget can still be changed on its own, and widgets you add take what the others share.")
                }
                Section {
                    let first = widgets[0].font
                    FontPicker(selection: widgets.allSatisfy { $0.font == first } ? first : nil) { font in
                        layouts.setFont(font, on: editor.surface)
                    }
                } header: {
                    Text("Font for All Widgets")
                } footer: {
                    Text("Standard keeps each widget's own mix, such as rounded figures beside plain text. The others set all of every widget's text in one style.")
                }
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
                Text(editor.selection == nil
                     ? "Select a widget to change it, or drag one in from the sidebar."
                     : "These apply to the whole \(editor.surface == .lockScreen ? "lock screen" : "desktop"). Switch back above to change the selected widget.")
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
                FontPicker(selection: widget.font) { font in
                    layouts.setFont(font, for: widget.id, on: editor.surface)
                }
            } header: {
                Text("Font")
            } footer: {
                Text("Standard keeps the widget's own mix, such as rounded figures beside plain text. The others set all of its text in one style.")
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
            WidgetOptionsSections(widget: widget, surface: editor.surface)
            if editor.surface == .lockScreen, let kind {
                privacySection(for: widget, kind: kind)
            }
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
        case SystemStatsWidget.kind:
            let current = layouts.widget(widget.id, on: editor.surface).map { LayoutModel.options(of: $0, as: SystemStatsWidget.self) }
                ?? SystemStatsWidget.defaultOptions
            Section {
                ForEach(SystemMetric.allCases, id: \.self) { metric in
                    Toggle(metric.displayName, isOn: Binding {
                        current.shows(metric)
                    } set: { shows in
                        layouts.updateOptions(of: widget.id, as: SystemStatsWidget.self, on: editor.surface) { $0.setShows(shows, metric) }
                    })
                    // Something always has to show.
                    .disabled(current.shows(metric) && current.metrics == [metric])
                }
            } header: {
                Text("Shows")
            } footer: {
                Text("Updated every 2 seconds while the widget is on screen. Graphs show the last 2 minutes.")
            }
            if current.showsNetwork {
                Section {
                    Toggle("Network speed in bits", isOn: Binding {
                        current.showsBits
                    } set: { inBits in
                        layouts.updateOptions(of: widget.id, as: SystemStatsWidget.self, on: editor.surface) { $0.showsBits = inBits }
                    })
                } footer: {
                    Text("Mb/s, as internet plans and speed tests give speeds, rather than MB/s.")
                }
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

    /// What the widget shows on the lock screen. Widgets with something private to leave out offer a middle way.
    private func privacySection(for widget: WidgetInstance, kind: WidgetKind) -> some View {
        Section {
            Picker("Shows", selection: privacyBinding(for: widget, default: kind.defaultPrivacy)) {
                Text(kind.id == NowPlayingWidget.kind ? "Song and artwork" : "Everything").tag(PrivacyLevel.full)
                if let summary = kind.redactedSummary {
                    Text(summary).tag(PrivacyLevel.redacted)
                }
                Text("Nothing").tag(PrivacyLevel.hidden)
            }
            .pickerStyle(.radioGroup)
        } header: {
            Text("On the Lock Screen")
        } footer: {
            Text("Anyone at your Mac can see the lock screen, so you can show less there.")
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
