import AppKit
import Foundation
import ImageIO
import SapphireCore
import SwiftUI
import UniformTypeIdentifiers

/// Photos picked for a photo widget, copied into Sapphire's own folder at a size a widget needs. The widget then
/// never reads the user's folders, which macOS could ask permission for, possibly on the lock screen.
public enum PhotoAlbum {
    /// At most this many photos per widget.
    public static let limit = 200
    /// Enough for a large widget on a Retina display.
    static let maxPixels = 1400

    static var root: URL { SapphireFolders.support.appending(path: "Photos") }

    static func folder(_ album: UUID) -> URL {
        root.appending(path: album.uuidString)
    }

    public static func photos(in album: UUID) -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder(album), includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "jpg" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Replaces the album with the pictures at `urls`, and those in any folders among them. Returns how many it
    /// took. Runs off the main thread.
    public static func importPhotos(from urls: [URL], into album: UUID) async throws -> Int {
        try await Task.detached(priority: .userInitiated) {
            let images = urls.flatMap(imageFiles).prefix(limit)
            let destination = folder(album)
            let staging = root.appending(path: "\(album.uuidString)-importing")
            try? FileManager.default.removeItem(at: staging)
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
            var count = 0
            for image in images {
                guard let data = downsampled(image) else { continue }
                count += 1
                try data.write(to: staging.appending(path: String(format: "%04d.jpg", count)))
            }
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: staging, to: destination)
            return count
        }.value
    }

    public static func removeAlbum(_ album: UUID) {
        try? FileManager.default.removeItem(at: folder(album))
    }

    /// Deletes the photos of widgets that are gone, and any import that was cut short.
    public static func removeAlbums(except kept: Set<UUID>) {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        for folder in folders where !(UUID(uuidString: folder.lastPathComponent).map(kept.contains) ?? false) {
            try? FileManager.default.removeItem(at: folder)
        }
    }

    private static func imageFiles(_ url: URL) -> [URL] {
        let isFolder = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        guard isFolder else { return isImage(url) ? [url] : [] }
        let files = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.contentTypeKey],
                                                                  options: [.skipsHiddenFiles])) ?? []
        return files.filter(isImage).sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    private static func isImage(_ url: URL) -> Bool {
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) ?? false
    }

    private static func downsampled(_ url: URL) -> Data? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}

public struct PhotoFrameWidget: SapphireWidget {
    public struct Options: Codable, Equatable, Sendable {
        /// Where its photos are kept (see `PhotoAlbum`). Given when photos are first chosen, so no two widgets share one.
        public var album: UUID?
        /// Seconds each photo stays.
        public var interval: Int
        public var shuffles: Bool

        public init(album: UUID? = nil, interval: Int = 300, shuffles: Bool = false) {
            self.album = album
            self.interval = interval
            self.shuffles = shuffles
        }

        private enum CodingKeys: String, CodingKey { case album, interval, shuffles }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            album = container.value(.album, default: nil)
            interval = container.value(.interval, default: 300)
            shuffles = container.value(.shuffles, default: false)
        }
    }

    public static let kind = "photos"
    public static let displayName = "Photo Frame"
    public static let symbol = "photo.on.rectangle.angled"
    public static let color = Color.teal
    public static let sizes: [WidgetSize] = [.small, .medium, .large]
    public static let defaultOptions = Options()
    public static let category = WidgetCategory.personal

    /// The photos are the person's, and stay on their Mac.
    public static func shared(_ options: Options) -> Options {
        var options = options
        options.album = nil
        return options
    }
    /// Photos are personal, and anyone can see the lock screen.
    public static let defaultPrivacy = PrivacyLevel.hidden

    public static func variants(for size: WidgetSize) -> [WidgetVariant] {
        [WidgetVariant("fill", "Fill"), WidgetVariant("framed", "Framed")]
    }

    /// Which photo shows at `date`: the next one every `interval`, in order or shuffled.
    static func index(at date: Date, count: Int, interval: Int, shuffles: Bool) -> Int {
        guard count > 0 else { return 0 }
        let step = Int(date.timeIntervalSince1970) / max(1, interval)
        guard shuffles else { return step % count }
        // A cheap, fixed scramble of the step, so the order looks random but doesn't change when redrawn.
        var value = UInt64(truncatingIfNeeded: step) &* 0x9E37_79B9_7F4A_7C15
        value ^= value >> 31
        return Int(value % UInt64(count))
    }

    public static func makeView(options: Options, context: WidgetContext) -> some View {
        PhotoFrameView(options: options, context: context)
    }
}

struct PhotoFrameView: View {
    let options: PhotoFrameWidget.Options
    let context: WidgetContext
    @State private var photos: [URL] = []
    @State private var image: NSImage?

    var body: some View {
        Group {
            if photos.isEmpty {
                WidgetPlaceholder(symbol: "photo.on.rectangle.angled", text: "Choose photos in the editor")
            } else {
                TimelineView(.periodic(from: .now, by: TimeInterval(max(10, options.interval)))) { timeline in
                    let index = PhotoFrameWidget.index(at: timeline.date, count: photos.count, interval: options.interval,
                                                       shuffles: options.shuffles)
                    frame
                        .task(id: photos[index]) { await load(photos[index]) }
                }
            }
        }
        .task(id: options.album) {
            photos = options.album.map(PhotoAlbum.photos) ?? []
        }
    }

    @ViewBuilder
    private var frame: some View {
        if context.variant == "framed" {
            // A print with a white border, a little deeper at the bottom.
            photo
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .padding(EdgeInsets(top: 12, leading: 12, bottom: 30, trailing: 12))
                .background(Color(white: 0.97))
        } else {
            photo
        }
    }

    private var photo: some View {
        GeometryReader { proxy in
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
                    .transition(.opacity)
            } else {
                Color.primary.opacity(0.08)
            }
        }
    }

    private func load(_ url: URL) async {
        let data = await Task.detached(priority: .utility) { try? Data(contentsOf: url) }.value
        withAnimation(.easeInOut(duration: 0.6)) { image = data.flatMap(NSImage.init(data:)) }
    }
}
