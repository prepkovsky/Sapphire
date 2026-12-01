#if DEBUG
import AppKit
import NowPlayingKit
import OSLog
import SwiftUI

/// Spike A from the plan: what does the adapter report for each player, and do the controls work?
/// Debug builds only. It listens only while its window is open. The fields each player reports, and the
/// result of every command, go to the unified log; read it back with:
///
///     /usr/bin/log show --last 1h --style compact --predicate 'subsystem == "dev.patrikrepkovsky.sapphire"'
@Observable
final class NowPlayingTest {
    private(set) var snapshot: NowPlayingSnapshot?
    private(set) var artwork: NSImage?
    private(set) var artworkPixels: String?
    private(set) var status = "Stopped"
    private(set) var updateCount = 0

    @ObservationIgnored private let source = MediaRemoteAdapterSource()
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var window: NSWindow?
    @ObservationIgnored private var closeObserver: NSObjectProtocol?
    private let log = Logger(subsystem: "dev.patrikrepkovsky.sapphire", category: "NowPlayingTest")

    func showWindow() {
        let window = window ?? makeWindow()
        start()
        window.makeKeyAndOrderFront(nil)
        // A menu bar app isn't active by default, so the window would open behind other apps.
        NSApp.activate()
    }

    func send(_ command: PlaybackCommand) {
        guard let source else { return }
        Task {
            await report("\(command.rawValue)") { try await source.send(command) }
        }
    }

    func skip(by seconds: TimeInterval) {
        guard let source, let position = snapshot?.elapsed(at: .now) else { return }
        let target = max(0, position + seconds)
        Task {
            await report("seek \(seconds > 0 ? "+" : "")\(Int(seconds)) s") { try await source.seek(to: target) }
        }
    }

    private func start() {
        guard task == nil else { return }
        guard let source else {
            status = "MediaRemoteAdapter.framework is missing from the app bundle"
            log.error("\(self.status, privacy: .public)")
            return
        }
        status = "Starting…"
        log.notice("Listening")
        task = Task { [weak self] in
            for await snapshot in source.updates {
                self?.received(snapshot)
            }
            if !Task.isCancelled { self?.streamEnded() }
        }
    }

    private func stop() {
        task?.cancel()
        task = nil
        status = "Stopped"
        log.notice("Stopped listening")
    }

    private func received(_ snapshot: NowPlayingSnapshot?) {
        updateCount += 1
        if snapshot?.artworkData != self.snapshot?.artworkData {
            artwork = snapshot?.artworkData.flatMap(NSImage.init(data:))
            artworkPixels = snapshot?.artworkData.flatMap(NSBitmapImageRep.init(data:)).map { "\($0.pixelsWide) × \($0.pixelsHigh) px" }
            if let artworkPixels {
                log.notice("Artwork from \(snapshot?.sourceBundleID ?? "unknown player", privacy: .public): \(artworkPixels, privacy: .public)")
            }
        }
        self.snapshot = snapshot
        status = snapshot == nil ? "Nothing playing" : "Listening"
    }

    private func streamEnded() {
        task = nil
        snapshot = nil
        artwork = nil
        artworkPixels = nil
        status = "The adapter stopped. Check the log."
    }

    private func report(_ name: String, _ action: () async throws -> Void) async {
        let player = snapshot?.sourceBundleID ?? "unknown player"
        do {
            try await action()
            log.notice("Sent \(name, privacy: .public) to \(player, privacy: .public)")
        } catch {
            status = "\(name) failed: \(error)"
            log.error("\(name, privacy: .public) to \(player, privacy: .public) failed: \(String(describing: error), privacy: .public)")
        }
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        // Testing means clicking into the player and back, so the first click has to press the button,
        // not just bring the window forward.
        window.contentView = FirstClickHostingView(rootView: NowPlayingTestView(test: self))
        window.setContentSize(NowPlayingTestView.size)
        window.title = "Now Playing Test"
        window.isReleasedWhenClosed = false
        window.center()
        closeObserver = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        }
        self.window = window
        return window
    }
}
#endif
