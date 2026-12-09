import SapphireCore
import SapphireWidgets
import SwiftUI

/// The editor's right-hand pane: the selected widget's settings, or the surface's when nothing is selected.
struct WidgetInspector: View {
    @Environment(LayoutModel.self) private var layouts
    @Environment(LockScreenHost.self) private var lockScreen
    @Environment(DesktopHost.self) private var desktop
    @Environment(ThemeLibrary.self) private var library
    @Environment(\.editorStyle) private var style
    @Bindable var editor: EditorModel
    @State private var confirmsRemoveAll = false

    var body: some View {
        let selected = editor.selection.flatMap { layouts.widget($0, on: editor.target) }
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
            // A banner in its colour, staying in view while the settings scroll.
            if style == .maximal {
                Group {
                    if let selected, !editor.showsSurfaceSettings {
                        header(for: selected)
                    } else {
                        let layout = layouts.document[editor.surface]
                        InspectorHeader(title: editor.surface.displayName,
                                        subtitle: "\(library.matching(layout.theme)?.name ?? "Your own") theme",
                                        symbol: editor.surface.symbol, color: editor.surface.color)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 2)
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
                    LabeledContent("Widgets", value: "\(layouts.document.layout(for: editor.target).widgets.count)")
                }
            case .desktop:
                Section {
                    Toggle("Show widgets", isOn: $desktop.isEnabled)
                    LabeledContent("Widgets", value: "\(layouts.document.layout(for: editor.target).widgets.count)")
                } header: {
                    Text("Desktop")
                } footer: {
                    Explanation("Widgets sit on the desktop of every display and every Space, behind your windows. A widget covers any desktop icon under it.")
                }
            }
            ThemeSettings(surface: editor.surface)
            if editor.surface == .lockScreen {
                Section {
                    Toggle("Arrange on the lock screen", isOn: $lockScreen.isArranging)
                        .disabled(!lockScreen.isEnabled)
                } footer: {
                    Explanation("Next time you lock your Mac, drag the widgets into place right on the lock screen. Their buttons don't work while you arrange, so this turns off when you unlock.")
                }
            }
            if style.explains {
                Section {
                    Text(editor.selection == nil
                     ? "Select a widget to change it, or drag one in from the sidebar."
                         : "These apply to the whole \(editor.surface == .lockScreen ? "lock screen" : "desktop"). Switch back above to change the selected widget.")
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                // Ends the surface's settings as Remove Widget ends a widget's.
                Button("Remove All Widgets…", role: .destructive) { confirmsRemoveAll = true }
                    .disabled(layouts.document.layout(for: editor.target).widgets.isEmpty)
            }
            if layouts.isReadOnly {
                Section {
                    Text("Your layout was saved by a newer version of Sapphire, so changes here won't be saved.")
                        .foregroundStyle(.orange)
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(removeAllTitle, isPresented: $confirmsRemoveAll) {
            Button("Remove All Widgets", role: .destructive) {
                editor.selection = nil
                layouts.removeAllWidgets(on: editor.target)
            }
        } message: {
            Text(removeAllMessage)
        }
    }

    /// The display being shown, if it has widgets of its own on the surface.
    private var displayWithOwnWidgets: DisplayInfo? {
        guard let id = editor.target.display, layouts.document.hasOwnLayout(id, on: editor.surface) else { return nil }
        return layouts.displays.first { $0.id == id }
    }

    private var removeAllTitle: String {
        let surface = editor.surface.displayName.lowercased()
        if let display = displayWithOwnWidgets { return "Remove \(display.name)'s widgets from the \(surface)?" }
        return "Remove all widgets from the \(surface)?"
    }

    /// Says who else loses them: no one, for a display with its own, or every display showing the shared ones.
    private var removeAllMessage: String {
        if displayWithOwnWidgets != nil { return "Only this display's own widgets go; other displays keep theirs. Undo brings them back." }
        let sharing = layouts.displays.filter { !layouts.document.hasOwnLayout($0.id, on: editor.surface) }
        return sharing.count > 1
            ? "Every display showing the shared widgets loses them. Undo brings them back."
            : "Undo brings them back."
    }

    private func header(for widget: WidgetInstance) -> some View {
        let kind = WidgetCatalog.kind(widget.kind)
        return InspectorHeader(title: kind?.displayName ?? widget.kind,
                               subtitle: [kind?.category.displayName, widget.size.displayName].compactMap { $0 }.joined(separator: " · "),
                               symbol: kind?.symbol ?? "questionmark.square.dashed", color: kind?.color ?? .gray)
    }

    @ViewBuilder
    private func settings(for widget: WidgetInstance) -> some View {
        let kind = WidgetCatalog.kind(widget.kind)
        let theme = layouts.document[editor.surface].theme
        let appearance = theme.appearance(of: widget)
        let showsArtwork = kind?.showsArtwork == true
        Form {
            // The minimal style names it in the switch above only, and the maximal one over the form.
            if style == .standard {
                Section { header(for: widget) }
            }
            if let kind, kind.sizes.count > 1 {
                Section("Size") {
                    Picker("Size", selection: Binding {
                        layouts.widget(widget.id, on: editor.target)?.size ?? widget.size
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
                    LayoutPicker(widget: widget, kind: kind, target: editor.target, theme: theme)
                } header: {
                    Text("Layout")
                } footer: {
                    Explanation("Each size remembers its own layout.")
                }
            }
            Section {
                BackgroundEditor(background: widget.background ?? theme.background, colorsDisabled: appearance.isMonochrome) { background in
                    layouts.setBackground(background, for: widget.id, on: editor.target)
                }
                if widget.background != nil {
                    Button("Use Theme's Background") {
                        layouts.setBackground(nil, for: widget.id, on: editor.target)
                    }
                }
            } header: {
                Text("Background")
            } footer: {
                let background = widget.background ?? theme.background
                let source = widget.background == nil ? " From the theme." : " The widget's own, instead of the theme's."
                if appearance.isMonochrome, background.style != .none {
                    Explanation(background.style.summary + " While the widget is monochrome, it's neutral glass instead: a light blur with a soft white sheen." + source)
                } else {
                    Explanation(background.style.summary + (background.hasColor ? background.tintSource.summary : "") + source)
                }
            }
            shapeSection(for: widget, appearance: appearance)
            Section {
                FontPicker(selection: appearance.font) { font in
                    layouts.setFont(font, for: widget.id, on: editor.target)
                }
                if widget.font != nil {
                    Button("Use Theme's Font") {
                        layouts.setFont(nil, for: widget.id, on: editor.target)
                    }
                }
            } header: {
                Text("Font")
            } footer: {
                Explanation("Standard keeps the widget's own mix, such as rounded figures beside plain text. The others set all of its text in one style."
                     + (widget.font == nil ? " From the theme." : ""))
            }
            Section {
                Toggle("Monochrome", isOn: Binding {
                    appearance.isMonochrome
                } set: { isOn in
                    layouts.setMonochrome(isOn, for: widget.id, on: editor.target)
                })
                if showsArtwork, appearance.isMonochrome {
                    Toggle("Keep album cover in colour", isOn: Binding {
                        appearance.keepsArtworkInColor
                    } set: { isOn in
                        layouts.setArtworkInColor(isOn, for: widget.id, on: editor.target)
                    })
                }
                if widget.isMonochrome != nil || widget.keepsArtworkInColor != nil {
                    Button("Use Theme's Setting") {
                        layouts.useThemeMonochrome(for: widget.id, on: editor.target)
                    }
                }
            } footer: {
                let artwork = showsArtwork ? "the album cover goes grey unless you keep it in colour" : "artwork goes grey"
                Explanation("Black and white: \(artwork), coloured details take the text's colour, and the background becomes neutral glass, a light blur with a soft white sheen. Your own background comes back when you turn this off."
                     + (widget.isMonochrome == nil && widget.keepsArtworkInColor == nil ? " From the theme." : ""))
            }
            options(for: widget)
            WidgetOptionsSections(widget: widget, target: editor.target)
            if editor.surface == .lockScreen, let kind {
                privacySection(for: widget, kind: kind)
            }
            Section {
                Button("Remove Widget", role: .destructive) {
                    layouts.removeWidget(widget.id, on: editor.target)
                    editor.selection = nil
                }
            }
        }
        .formStyle(.grouped)
        // Its switches and sliders in its own colour.
        .tint(style == .maximal ? kind?.color : nil)
    }

    /// The widget's corners and shadow, each its own or the theme's.
    private func shapeSection(for widget: WidgetInstance, appearance: WidgetAppearance) -> some View {
        let fromTheme = [widget.cornerRadius == nil ? "corners" : nil, widget.hasShadow == nil ? "shadow" : nil].compactMap { $0 }
        let source = switch fromTheme.count {
        case 2: " From the theme."
        case 1: " \(fromTheme[0].capitalized) from the theme."
        default: " The widget's own, instead of the theme's."
        }
        let shadow = if appearance.background.style == .none {
            "With no background, there's no card to cast a shadow: the content has a soft one of its own."
        } else if appearance.background.isNeutralGlass {
            "While the widget is monochrome, its neutral glass always casts a soft shadow."
        } else {
            "A soft shadow lifts the card off the wallpaper."
        }
        return Section {
            CornerSlider(radius: appearance.cornerRadius) { radius in
                layouts.setCornerRadius(radius, for: widget.id, on: editor.target)
            }
            // Shows the shadow as drawn, which neutral glass always has and no background never does.
            Toggle("Shadow", isOn: Binding { appearance.castsShadow } set: { hasShadow in
                layouts.setShadow(hasShadow, for: widget.id, on: editor.target)
            })
            .disabled(appearance.background.style == .none || appearance.background.isNeutralGlass)
            if widget.cornerRadius != nil || widget.hasShadow != nil {
                Button("Use Theme's Shape") {
                    layouts.useThemeShape(for: widget.id, on: editor.target)
                }
            }
        } header: {
            Text("Shape")
        } footer: {
            Explanation(shadow + source)
        }
    }

    /// Each widget's own settings.
    @ViewBuilder
    private func options(for widget: WidgetInstance) -> some View {
        switch widget.kind {
        case NowPlayingWidget.kind:
            Section {
                Toggle("Hide when nothing is playing", isOn: Binding {
                    layouts.widget(widget.id, on: editor.target).map { LayoutModel.options(of: $0, as: NowPlayingWidget.self).hidesWhenEmpty } ?? false
                } set: { hides in
                    layouts.updateOptions(of: widget.id, as: NowPlayingWidget.self, on: editor.target) { $0.hidesWhenEmpty = hides }
                })
            } footer: {
                Explanation("Hides when no app has a song or video loaded, for example after quitting Spotify or closing the YouTube tab, and comes back when one plays. A paused song keeps it, so you can play it again.")
            }
            Section {
                Toggle("Playing bars", isOn: Binding {
                    layouts.widget(widget.id, on: editor.target).map { LayoutModel.options(of: $0, as: NowPlayingWidget.self).showsPlayingBars } ?? true
                } set: { shows in
                    layouts.updateOptions(of: widget.id, as: NowPlayingWidget.self, on: editor.target) { $0.showsPlayingBars = shows }
                })
            } footer: {
                Explanation("Little bars in the corner that bounce while something plays and rest when it's paused.")
            }
            Section {
                Toggle("Lyrics", isOn: Binding {
                    layouts.widget(widget.id, on: editor.target).map(LayoutModel.showsLyrics) ?? false
                } set: { shows in
                    layouts.setShowsLyrics(shows, for: widget.id, on: editor.target)
                })
                .disabled(!LayoutModel.hasRoomForLyrics(widget))
            } footer: {
                Text(!LayoutModel.hasRoomForLyrics(widget)
                     ? (widget.size == .small ? "Small widgets have no room for lyrics." : "This layout has no room for lyrics.")
                     : "Shows the line being sung. Lyrics come from LRCLIB (lrclib.net), which receives each new song's title, artist, album and length.")
            }
        case SystemStatsWidget.kind:
            let current = layouts.widget(widget.id, on: editor.target).map { LayoutModel.options(of: $0, as: SystemStatsWidget.self) }
                ?? SystemStatsWidget.defaultOptions
            Section {
                ForEach(SystemMetric.allCases, id: \.self) { metric in
                    Toggle(metric.displayName, isOn: Binding {
                        current.shows(metric)
                    } set: { shows in
                        layouts.updateOptions(of: widget.id, as: SystemStatsWidget.self, on: editor.target) { $0.setShows(shows, metric) }
                    })
                    // Something always has to show.
                    .disabled(current.shows(metric) && current.metrics == [metric])
                }
            } header: {
                Text("Shows")
            } footer: {
                Explanation("Updated every 2 seconds while the widget is on screen. Graphs show the last 2 minutes.")
            }
            if current.showsNetwork {
                Section {
                    Toggle("Network speed in bits", isOn: Binding {
                        current.showsBits
                    } set: { inBits in
                        layouts.updateOptions(of: widget.id, as: SystemStatsWidget.self, on: editor.target) { $0.showsBits = inBits }
                    })
                } footer: {
                    Explanation("Mb/s, as internet plans and speed tests give speeds, rather than MB/s.")
                }
            }
        case ClockWidget.kind:
            Section {
                Toggle("Show seconds", isOn: Binding {
                    layouts.widget(widget.id, on: editor.target).map { LayoutModel.options(of: $0, as: ClockWidget.self).showsSeconds } ?? false
                } set: { shows in
                    layouts.updateOptions(of: widget.id, as: ClockWidget.self, on: editor.target) { $0.showsSeconds = shows }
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
            Explanation("Anyone at your Mac can see the lock screen, so you can show less there.")
        }
    }

    private func privacyBinding(for widget: WidgetInstance, default defaultPrivacy: PrivacyLevel) -> Binding<PrivacyLevel> {
        Binding {
            layouts.widget(widget.id, on: editor.target)?.privacy ?? defaultPrivacy
        } set: { privacy in
            // The default is stored as `nil`, so the widget follows it if it ever changes.
            layouts.setPrivacy(privacy == defaultPrivacy ? nil : privacy, for: widget.id, on: editor.target)
        }
    }
}
