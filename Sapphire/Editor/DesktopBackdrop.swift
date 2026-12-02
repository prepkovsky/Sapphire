import AppKit
import ImageIO
import SapphireCore
import SwiftUI

/// What's behind the widgets in the editor and the previews, at full size.
struct SurfaceBackdrop: View {
    let surface: Surface
    let space: LayoutSpace

    var body: some View {
        switch surface {
        case .lockScreen: LockScreenBackdrop()
        case .desktop: DesktopBackdrop(space: space)
        }
    }
}

/// The main display's desktop: its wallpaper, with the menu bar and the Dock where they take room.
struct DesktopBackdrop: View {
    let space: LayoutSpace
    @State private var wallpaper = DesktopWallpaper.shared

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let image = wallpaper.image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: space.size.width, height: space.size.height)
                    .clipped()
            } else {
                LockScreenBackdrop.wallpaper
            }
            ForEach(Array(space.outsideArea.enumerated()), id: \.offset) { _, strip in
                if strip.minY == 0, strip.width == space.size.width {
                    Rectangle()
                        .fill(.black.opacity(0.3))
                        .frame(width: strip.width, height: strip.height)
                } else if min(strip.width, strip.height) > 20 {
                    dock(in: strip)
                }
            }
        }
        .frame(width: space.size.width, height: space.size.height, alignment: .topLeading)
        .task { await wallpaper.load() }
    }

    /// A stand-in for the Dock, centred along the edge it's on. Its real length isn't known.
    private func dock(in strip: CGRect) -> some View {
        let isAcross = strip.width > strip.height
        let length = (isAcross ? strip.width : strip.height) * 0.55
        let size = isAcross ? CGSize(width: length, height: strip.height - 8) : CGSize(width: strip.width - 8, height: length)
        return RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(.white.opacity(0.18))
            .strokeBorder(.white.opacity(0.25))
            .frame(width: size.width, height: size.height)
            .offset(x: strip.midX - size.width / 2, y: strip.midY - size.height / 2)
    }
}

/// The main display's wallpaper, scaled down, since the editor only shows it small. Loaded once per picture.
@Observable
final class DesktopWallpaper {
    static let shared = DesktopWallpaper()

    private(set) var image: NSImage?
    @ObservationIgnored private var loadedURL: URL?

    func load() async {
        guard let screen = LayoutModel.mainScreen, let url = NSWorkspace.shared.desktopImageURL(for: screen),
              url != loadedURL
        else { return }
        loadedURL = url
        let thumbnail = await Task.detached(priority: .utility) { Self.thumbnail(of: url) }.value
        image = thumbnail.map { NSImage(cgImage: $0, size: .zero) }
    }

    /// A wallpaper that macOS makes on the fly, such as one from Photos, may have no picture to read.
    private nonisolated static func thumbnail(of url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1600,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
