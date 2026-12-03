import AppKit
import ImageIO
import NowPlayingKit
import Observation
import SapphireCore
import SwiftUI

/// The colours of tints that follow the wallpaper or what's playing (`WidgetBackground.TintSource`), each worked out
/// once per picture and made into a tint white text reads well over.
///
/// macOS says nothing when the wallpaper changes, so it's read again whenever a widget tinted after it appears (on
/// every lock, for the lock screen) and when the Space changes, which can change the wallpaper with it.
@MainActor
@Observable
public final class ThemeColors {
    /// `nil` until it's read, or for a wallpaper with no picture to read, such as one macOS makes on the fly.
    public private(set) var wallpaper: RGBAColor?

    @ObservationIgnored private var wallpaperURL: URL?
    @ObservationIgnored private weak var artwork: NSImage?
    @ObservationIgnored private var artworkColor: RGBAColor?
    @ObservationIgnored private var spaceObserver: NSObjectProtocol?

    public init() {}

    /// Reads the main display's wallpaper again, if it's another picture.
    public func refreshWallpaper() {
        observeSpaces()
        guard let screen = NSScreen.screens.first, let url = NSWorkspace.shared.desktopImageURL(for: screen),
              url != wallpaperURL
        else { return }
        wallpaperURL = url
        Task {
            let color = await Task.detached(priority: .utility) { Self.color(ofImageAt: url) }.value
            guard url == wallpaperURL else { return }
            wallpaper = color
        }
    }

    /// The colour of a song's cover. Covers come decoded once per song (`NowPlayingState.artwork`), so the last one
    /// is remembered for every widget that asks.
    public func color(ofArtwork image: NSImage?) -> RGBAColor? {
        guard let image else { return nil }
        if image === artwork { return artworkColor }
        artwork = image
        artworkColor = image.cgImage(forProposedRect: nil, context: nil, hints: nil).flatMap(DominantColor.of)?.asTint
        return artworkColor
    }

    private func observeSpaces() {
        guard spaceObserver == nil else { return }
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                                                          object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshWallpaper() }
        }
    }

    /// A small copy is all the colour needs, and decoding one stays quick even for a large HEIC.
    private nonisolated static func color(ofImageAt url: URL) -> RGBAColor? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 256,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).flatMap(DominantColor.of)?.asTint
    }
}

/// Keeps what a tint follows up to date while the widget is on screen: the wallpaper read, and what's playing
/// running for a tint from the artwork.
struct TintSourceUse: ViewModifier {
    let source: WidgetBackground.TintSource?
    @Environment(ThemeColors.self) private var colors
    @Environment(NowPlayingState.self) private var nowPlaying
    @State private var usesNowPlaying = false

    func body(content: Content) -> some View {
        content
            .onAppear { follow(source) }
            .onDisappear { follow(nil) }
            .onChange(of: source) { _, source in follow(source) }
    }

    private func follow(_ source: WidgetBackground.TintSource?) {
        if source == .wallpaper || source == .artwork { colors.refreshWallpaper() }
        let uses = source == .artwork
        guard uses != usesNowPlaying else { return }
        usesNowPlaying = uses
        if uses { nowPlaying.beginUse() } else { nowPlaying.endUse() }
    }
}
