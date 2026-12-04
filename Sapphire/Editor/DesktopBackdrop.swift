import AppKit
import CoreImage
import ImageIO
import SapphireCore
import SwiftUI

/// What's behind the widgets in the editor and the previews, at full size.
struct SurfaceBackdrop: View {
    let surface: Surface
    let space: LayoutSpace
    /// Whose wallpaper it shows; the main display's if `nil`.
    var display: DisplayID?

    var body: some View {
        switch surface {
        case .lockScreen: LockScreenBackdrop(display: display)
        case .desktop: DesktopBackdrop(space: space, display: display)
        }
    }
}

/// A display's desktop: its wallpaper, with the menu bar and the Dock where they take room.
struct DesktopBackdrop: View {
    let space: LayoutSpace
    let display: DisplayID?

    private var wallpaper: DesktopWallpaper { DesktopWallpaper.of(display) }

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
        .task(id: display) { await wallpaper.load() }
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

/// A display's wallpaper, scaled down, since the editor only shows it small. Loaded once per picture.
@Observable
final class DesktopWallpaper {
    /// The main display's.
    static let shared = DesktopWallpaper(display: nil)
    private static var others: [DisplayID: DesktopWallpaper] = [:]

    /// `nil`, or a display that isn't connected, for the main display's.
    static func of(_ display: DisplayID?) -> DesktopWallpaper {
        guard let display, display != LayoutModel.mainDisplayID else { return shared }
        if let wallpaper = others[display] { return wallpaper }
        let wallpaper = DesktopWallpaper(display: display)
        others[display] = wallpaper
        return wallpaper
    }

    private let display: DisplayID?

    private init(display: DisplayID?) {
        self.display = display
    }

    private(set) var image: NSImage?
    /// The wallpaper blurred, tiny: it's drawn scaled up behind the maximal editor, which costs nothing like a blur
    /// filter over the whole window would.
    private(set) var blurred: NSImage?
    @ObservationIgnored private var loadedURL: URL?

    func load() async {
        let screen = display.flatMap { display in NSScreen.screens.first { $0.displayID == display } } ?? LayoutModel.mainScreen
        guard let screen, let url = NSWorkspace.shared.desktopImageURL(for: screen),
              url != loadedURL
        else { return }
        loadedURL = url
        let (thumbnail, blurred) = await Task.detached(priority: .utility) {
            let thumbnail = Self.thumbnail(of: url)
            return (thumbnail, thumbnail.flatMap(Self.blurred))
        }.value
        image = thumbnail.map { NSImage(cgImage: $0, size: .zero) }
        self.blurred = blurred.map { NSImage(cgImage: $0, size: .zero) }
    }

    /// 64 pixels across, blurred and a little more colourful, for glowing behind things.
    private nonisolated static func blurred(_ image: CGImage) -> CGImage? {
        let width = 64
        let height = max(1, Int((Double(width) * Double(image.height) / Double(max(image.width, 1))).rounded()))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let small = context.makeImage() else { return nil }
        let output = CIImage(cgImage: small)
            .clampedToExtent()
            .applyingGaussianBlur(sigma: 2.5)
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.3])
        return CIContext(options: [.cacheIntermediates: false])
            .createCGImage(output, from: CGRect(x: 0, y: 0, width: width, height: height), format: .RGBA8, colorSpace: space)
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
