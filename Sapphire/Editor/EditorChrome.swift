import SapphireCore
import SapphireWidgets
import SwiftUI

/// A display's wallpaper, the main one's unless given, filling the space it's given, or a stand-in while it's read
/// or if it can't be.
struct WallpaperView: View {
    var display: DisplayID?

    private var wallpaper: DesktopWallpaper { DesktopWallpaper.of(display) }

    var body: some View {
        Color.clear
            .overlay {
                if let image = wallpaper.image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    LockScreenBackdrop.wallpaper
                }
            }
            .clipped()
            .task(id: display) { await wallpaper.load() }
    }
}

/// The wallpaper, blurred and dimmed, all around the canvas in the maximal style. On macOS 26 and later it reaches
/// under the glass sidebar and inspector too.
struct AmbientBackdrop: View {
    @State private var wallpaper = DesktopWallpaper.shared

    var body: some View {
        let backdrop = Color.clear
            .overlay {
                if let blurred = wallpaper.blurred {
                    Image(nsImage: blurred)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fill)
                } else {
                    LockScreenBackdrop.wallpaper
                }
            }
            .clipped()
            .overlay(Color.black.opacity(0.4))
            .task { await wallpaper.load() }
            .ignoresSafeArea()
        if #available(macOS 26, *) {
            backdrop.backgroundExtensionEffect()
        } else {
            backdrop
        }
    }
}

/// What's being edited, over the canvas in the maximal style: the surface, its theme, and its widgets as dots in their
/// colours. Clicking the theme shows its settings.
struct CanvasHeader: View {
    @Environment(LayoutModel.self) private var layouts
    @Environment(ThemeLibrary.self) private var library
    @Bindable var editor: EditorModel

    var body: some View {
        let layout = layouts.document.layout(for: editor.target)
        let kinds = layout.widgets.compactMap { WidgetCatalog.kind($0.kind) }
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                WidgetIcon(symbol: editor.surface.symbol, color: editor.surface.color, size: 22)
                Text(editor.surface.displayName).fontWeight(.semibold)
            }
            Divider().frame(height: 16)
            Button {
                editor.selection = nil
            } label: {
                Label(library.matching(layout.theme)?.name ?? "Your own theme", systemImage: "paintpalette.fill")
            }
            .buttonStyle(.plain)
            .help("Show the theme's settings")
            Divider().frame(height: 16)
            HStack(spacing: -3) {
                ForEach(Array(kinds.prefix(10).enumerated()), id: \.offset) { _, kind in
                    Circle()
                        .fill(kind.color.gradient)
                        .frame(width: 11, height: 11)
                        .overlay(Circle().strokeBorder(.black.opacity(0.35), lineWidth: 1))
                        .help(kind.displayName)
                }
            }
            Text(kinds.count == 1 ? "1 widget" : "\(kinds.count) widgets")
                .foregroundStyle(.secondary)
        }
        .font(.callout)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .glassCapsule()
    }
}

extension Surface {
    var displayName: String {
        switch self {
        case .lockScreen: "Lock Screen"
        case .desktop: "Desktop"
        }
    }

    var symbol: String {
        switch self {
        case .lockScreen: "lock.display"
        case .desktop: "menubar.dock.rectangle"
        }
    }

    var color: Color {
        switch self {
        case .lockScreen: .blue
        case .desktop: .teal
        }
    }
}

extension View {
    /// A capsule of glass behind the view: Liquid Glass on macOS 26 and later, a thin material before.
    @ViewBuilder
    func glassCapsule() -> some View {
        if #available(macOS 26, *) {
            glassEffect(.regular, in: Capsule())
        } else {
            background(.ultraThinMaterial, in: Capsule())
        }
    }
}

/// Whether white or dark text reads better on a colour, for cards filled with a widget's colour.
extension Color {
    var prefersDarkText: Bool {
        guard let srgb = NSColor(self).usingColorSpace(.sRGB) else { return false }
        func linear(_ value: CGFloat) -> CGFloat {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linear(srgb.redComponent) + 0.7152 * linear(srgb.greenComponent) + 0.0722 * linear(srgb.blueComponent)
        return luminance > 0.5
    }
}
