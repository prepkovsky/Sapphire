import SapphireCore
import SapphireWidgets
import SwiftUI

/// A setup or theme someone passed on, shown before it's used.
struct ImportSheet: View {
    let incoming: Sharing.Incoming
    /// The surface open in the editor, which a theme is offered for first.
    let surface: Surface

    var body: some View {
        switch incoming.content {
        case .setup(let setup, let leftOut): SetupImport(setup: setup, leftOut: leftOut)
        case .theme(let theme): ThemeImport(theme: theme, surface: surface)
        }
    }
}

/// Each surface the setup has, as a map of its widgets, to pick which to use it on, and which of the services its
/// widgets use online to allow. None are allowed until ticked. Displays with widgets of their own get the setup too,
/// unless unticked.
struct SetupImport: View {
    @Environment(Sharing.self) private var sharing
    @Environment(ThemeLibrary.self) private var library
    @Environment(LayoutModel.self) private var layouts
    @Environment(\.dismiss) private var dismiss
    let setup: Setup
    let leftOut: Int
    private let subtitle: String
    private let symbol: String
    private let color: Color
    /// Goes back to where the setup was picked, if anywhere.
    private let back: (() -> Void)?
    @State private var surfaces: Set<Surface>
    @State private var allowed: Set<OnlineService> = []
    /// Displays that keep their own widgets, by surface.
    @State private var kept: Set<LayoutTarget> = []

    init(setup: Setup, leftOut: Int = 0, subtitle: String = "Sapphire setup", symbol: String = "square.grid.3x3.topleft.filled",
         color: Color = .indigo, back: (() -> Void)? = nil) {
        self.setup = setup
        self.leftOut = leftOut
        self.subtitle = subtitle
        self.symbol = symbol
        self.color = color
        self.back = back
        _surfaces = State(initialValue: Set(setup.surfaces))
    }

    var body: some View {
        let services = SetupSharing.onlineServices(in: setup)
        let limited = SetupSharing.limited(setup, to: allowed)
        VStack(alignment: .leading, spacing: 18) {
            ImportHeader(title: setup.name, subtitle: subtitle, symbol: symbol, color: color)
            HStack(alignment: .top, spacing: 16) {
                ForEach(setup.surfaces, id: \.self) { surface in
                    if let layout = limited.layouts[surface] {
                        VStack(alignment: .leading, spacing: 8) {
                            SetupMap(surface: surface, layout: layout)
                                .opacity(surfaces.contains(surface) ? 1 : 0.35)
                                .animation(.easeOut(duration: 0.2), value: surfaces)
                            Toggle("Use on \(surface.displayName)", isOn: binding(for: surface))
                            Text(summary(of: layout))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            ownDisplays(on: surface)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            if !services.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Some of its widgets use the internet")
                        .font(.headline)
                    ForEach(services) { service in
                        Toggle(isOn: binding(for: service)) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(service.title)
                                Text(service.explanation)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    Text("Without them, those widgets are left out, or what they look up is turned off.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("It replaces your widgets and theme where it's used. You can put yours back until Sapphire quits.")
                if kept.contains(where: { surfaces.contains($0.surface) }) {
                    Text("A display that keeps its own widgets shows them in the setup's theme.")
                }
                Text("Places, notes, lists, photos, habits and shortcuts aren't part of a setup. Set your own in the editor.")
                if leftOut > 0 {
                    Text(leftOut == 1
                         ? "One widget this version of Sapphire can't show where it was put is left out."
                         : "\(leftOut) widgets this version of Sapphire can't show where they were put are left out.")
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            HStack {
                if let back {
                    Button(action: back) {
                        Label("All Setups", systemImage: "chevron.left")
                    }
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Use Setup") {
                    sharing.use(limited, on: Surface.allCases.filter(surfaces.contains), keeping: kept)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(surfaces.isEmpty)
            }
        }
        .toggleStyle(.checkbox)
        .padding(24)
        .frame(width: setup.surfaces.count > 1 ? 680 : 440)
    }

    /// A box for each display with widgets of its own on the surface, to keep them instead.
    private func ownDisplays(on surface: Surface) -> some View {
        let displays = layouts.document.displays.filter { $0[surface] != nil }
        return ForEach(displays, id: \.id) { display in
            Toggle(isOn: binding(for: display.id, on: surface)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Also replace \(name(of: display, among: displays))'s own widgets")
                        .fixedSize(horizontal: false, vertical: true)
                    if !layouts.displays.contains(where: { $0.id == display.id }) {
                        Text("Not connected")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .disabled(!surfaces.contains(surface))
            .help("Unticked, it keeps its own widgets, in the setup's theme")
        }
    }

    /// Two displays of the same model are told apart by number.
    private func name(of display: DisplayLayout, among displays: [DisplayLayout]) -> String {
        let alike = displays.filter { $0.name == display.name }
        guard alike.count > 1, let index = alike.firstIndex(of: display) else { return display.name }
        return "\(display.name) \(index + 1)"
    }

    private func summary(of layout: SurfaceLayout) -> String {
        let widgets = layout.widgets.count == 1 ? "1 widget" : "\(layout.widgets.count) widgets"
        return "\(widgets) · \(library.matching(layout.theme)?.name ?? "Its own") theme"
    }

    private func binding(for surface: Surface) -> Binding<Bool> {
        Binding { surfaces.contains(surface) } set: { isOn in
            if isOn { surfaces.insert(surface) } else { surfaces.remove(surface) }
        }
    }

    private func binding(for display: DisplayID, on surface: Surface) -> Binding<Bool> {
        let target = LayoutTarget(surface: surface, display: display)
        return Binding { !kept.contains(target) } set: { replaces in
            if replaces { kept.remove(target) } else { kept.insert(target) }
        }
    }

    private func binding(for service: OnlineService) -> Binding<Bool> {
        Binding { allowed.contains(service) } set: { isOn in
            if isOn { allowed.insert(service) } else { allowed.remove(service) }
        }
    }
}

/// A theme drawn on a few widgets over the wallpaper, to add to the user's themes and maybe use at once.
private struct ThemeImport: View {
    @Environment(Sharing.self) private var sharing
    @Environment(LayoutModel.self) private var layouts
    @Environment(\.dismiss) private var dismiss
    let theme: NamedTheme
    @State private var surfaces: Set<Surface>

    private static let samples = [
        WidgetInstance(kind: ClockWidget.kind, size: .small, center: .zero),
        WidgetInstance(kind: DateWidget.kind, size: .small, center: .zero),
        WidgetInstance(kind: YearProgressWidget.kind, size: .small, center: .zero),
    ]

    init(theme: NamedTheme, surface: Surface) {
        self.theme = theme
        _surfaces = State(initialValue: [surface])
    }

    var body: some View {
        // Drawn in the font chosen, which using a theme keeps.
        let shown = theme.theme.withFont(layouts.document[surfaces.first ?? .lockScreen].theme.font)
        VStack(alignment: .leading, spacing: 18) {
            ImportHeader(title: theme.name, subtitle: "Sapphire theme", symbol: "paintpalette.fill", color: .pink)
            HStack(spacing: 12) {
                ForEach(Self.samples) { widget in
                    WidgetThumbnail(widget: widget, theme: shown, surface: .desktop, naturalSize: widget.size.points)
                }
            }
            .padding(16)
            .background { WallpaperView().clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)) }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Surface.allCases, id: \.self) { surface in
                    Toggle("Use on \(surface.displayName)", isOn: Binding { surfaces.contains(surface) } set: { isOn in
                        if isOn { surfaces.insert(surface) } else { surfaces.remove(surface) }
                    })
                }
            }
            .toggleStyle(.checkbox)
            Text("It's added to your themes either way. Using a theme keeps your font.")
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(surfaces.isEmpty ? "Add Theme" : "Add and Use") {
                    sharing.add(theme, usingOn: Surface.allCases.filter(surfaces.contains))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 440)
    }
}

private struct ImportHeader: View {
    let title: String
    let subtitle: String
    let symbol: String
    let color: Color

    var body: some View {
        HStack(spacing: 12) {
            WidgetIcon(symbol: symbol, color: color, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title2.weight(.bold))
                Text(subtitle).foregroundStyle(.secondary)
            }
        }
        .environment(\.editorStyle, .standard)
    }
}

/// A surface's widgets as tiles in their colours, where they'd go on the main display. Nothing runs, so looking
/// doesn't start what the widgets would, such as looking up lyrics.
struct SetupMap: View {
    @Environment(LayoutModel.self) private var layouts
    let surface: Surface
    let layout: SurfaceLayout

    var body: some View {
        let screen = LayoutModel.mainScreenSize
        let space = layouts.space(on: LayoutTarget(surface: surface))
        let shown = layout.shown(in: space)
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                SurfaceBackdrop(surface: surface, space: space)
                ForEach(shown.widgets) { widget in
                    let frame = space.frame(of: widget)
                    let kind = WidgetCatalog.kind(widget.kind)
                    let shape = RoundedRectangle(cornerRadius: shown.theme.appearance(of: widget).cornerRadius, style: .continuous)
                    shape
                        .fill((kind?.color ?? .gray).gradient)
                        .overlay {
                            Image(systemName: kind?.symbol ?? "questionmark")
                                .font(.system(size: min(frame.width, frame.height) * 0.36, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        .overlay(shape.strokeBorder(.white.opacity(0.45), lineWidth: 4))
                        .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(surface.displayName): \(shown.widgets.compactMap { WidgetCatalog.kind($0.kind)?.displayName }.joined(separator: ", "))")
    }
}
