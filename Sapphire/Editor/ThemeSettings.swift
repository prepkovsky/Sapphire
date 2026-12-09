import SapphireCore
import SapphireWidgets
import SwiftUI

/// The surface's theme in the inspector: themes to pick from, then each part of the look. Every change shows at once
/// on the canvas and on the real surface.
struct ThemeSettings: View {
    @Environment(LayoutModel.self) private var layouts
    let surface: Surface

    private var theme: Theme { layouts.document[surface].theme }
    private var surfaceName: String { surface == .lockScreen ? "lock screen" : "desktop" }

    var body: some View {
        Section {
            ThemeGallery(surface: surface)
        } header: {
            Text("Theme")
        } footer: {
            Explanation("Every widget on the \(surfaceName) takes the theme, unless you change one on its own. Picking a theme keeps your font.")
        }
        Section {
            BackgroundEditor(background: theme.background, colorsDisabled: theme.isMonochrome) { background in
                layouts.updateTheme(on: surface) { $0.background = background }
            }
        } header: {
            Text("Background")
        } footer: {
            Explanation(theme.isMonochrome && theme.background.style != .none
                 ? "Monochrome widgets are neutral glass, so colours wait until monochrome is off."
                 : theme.background.style.summary + (theme.background.hasColor ? theme.background.tintSource.summary : ""))
        }
        Section("Shape") {
            CornerSlider(radius: theme.cornerRadius) { radius in
                layouts.updateTheme(on: surface) { $0.cornerRadius = radius }
            }
            // Monochrome widgets are neutral glass, which always casts a shadow.
            let alwaysShadowed = theme.isMonochrome && theme.background.style != .none
            Toggle("Shadow", isOn: Binding { theme.hasShadow || alwaysShadowed } set: { hasShadow in
                layouts.updateTheme(on: surface) { $0.hasShadow = hasShadow }
            })
            .disabled(theme.background.style == .none || alwaysShadowed)
        }
        Section {
            FontPicker(selection: theme.font) { font in
                layouts.updateTheme(on: surface) { $0.font = font }
            }
            Toggle("Monochrome", isOn: Binding { theme.isMonochrome } set: { isOn in
                layouts.updateTheme(on: surface) { $0.isMonochrome = isOn }
            })
            if theme.isMonochrome {
                Toggle("Keep album covers in colour", isOn: Binding { theme.keepsArtworkInColor } set: { isOn in
                    layouts.updateTheme(on: surface) { $0.keepsArtworkInColor = isOn }
                })
            }
        } header: {
            Text("Text")
        } footer: {
            Explanation("Standard keeps each widget's own mix of fonts, such as rounded figures beside plain text. Monochrome turns widgets black and white, on neutral glass, though album covers in Now Playing and Lyrics can keep their colour.")
        }
        let own = layouts.document.allWidgets(on: surface).filter(\.hasOwnAppearance).count
        if own > 0 {
            Section {
                Button("Use Theme for All Widgets") {
                    layouts.useThemeForAllWidgets(on: surface)
                }
            } footer: {
                Text(own == 1
                     ? "One widget has its own background, corners, shadow, font or monochrome, which goes before the theme's."
                     : "\(own) widgets have their own background, corners, shadow, font or monochrome, which go before the theme's.")
            }
        }
    }
}

/// The themes as small widgets drawn in them, to pick one by clicking it, and a button to save the current look.
private struct ThemeGallery: View {
    @Environment(LayoutModel.self) private var layouts
    @Environment(ThemeLibrary.self) private var library
    @Environment(Sharing.self) private var sharing
    let surface: Surface

    @State private var isNaming = false
    @State private var name = ""
    @State private var problem: String?

    private var current: Theme { layouts.document[surface].theme }

    var body: some View {
        let matching = library.matching(current)
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 10)], spacing: 10) {
                ForEach(library.all) { named in
                    // Drawn, and picked, with the font chosen: a theme changes the look, not the font.
                    ThemeTile(named: named, theme: named.theme.withFont(current.font), surface: surface, isPicked: named.id == matching?.id) {
                        layouts.updateTheme(on: surface) { $0 = named.theme.withFont($0.font) }
                        problem = nil
                    }
                    .contextMenu {
                        Button("Export…") {
                            Task { await sharing.export(named) }
                        }
                        if named.fileURL != nil {
                            Button("Move to Trash", role: .destructive) { delete(named) }
                        }
                    }
                }
            }
            HStack {
                Text(matching.map { "\($0.name), as it comes" } ?? "Your own changes")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Save as Theme…") {
                    name = matching == nil ? "" : "\(matching?.name ?? "") Copy"
                    isNaming = true
                }
                .fixedSize()
            }
            if let problem {
                Text(problem).foregroundStyle(.red)
            }
        }
        .padding(.vertical, 4)
        .onAppear { library.reload() }
        .alert("Save Theme", isPresented: $isNaming) {
            TextField("Name", text: $name)
            Button("Save") { save() }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Saved themes can be used on the lock screen and the desktop. A theme with the same name is replaced.")
        }
    }

    private func save() {
        do {
            try library.save(current, named: name)
            problem = nil
        } catch {
            problem = "Couldn't save the theme: \(error.localizedDescription)"
        }
    }

    private func delete(_ theme: NamedTheme) {
        do {
            try library.delete(theme)
            problem = nil
        } catch {
            problem = "Couldn't move the theme to the Trash: \(error.localizedDescription)"
        }
    }
}

/// One theme, drawn as a small clock in it over the surface's background.
private struct ThemeTile: View {
    let named: NamedTheme
    let theme: Theme
    let surface: Surface
    let isPicked: Bool
    let pick: () -> Void

    private static let sample = WidgetInstance(kind: ClockWidget.kind, size: .small, center: .zero)

    var body: some View {
        Button(action: pick) {
            VStack(spacing: 4) {
                WidgetThumbnail(widget: Self.sample, theme: theme, surface: surface, naturalSize: WidgetSize.small.points)
                    .padding(7)
                    .background { WallpaperView().clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous)) }
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(isPicked ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: isPicked ? 2.5 : 1)
                    }
                Text(named.name)
                    .font(.caption.weight(isPicked ? .semibold : .regular))
                    .foregroundStyle(isPicked ? .primary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(named.fileURL == nil ? named.name : "\(named.name) (saved)")
        .accessibilityLabel(named.name)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}
