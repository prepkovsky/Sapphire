import Foundation
import NowPlayingKit
import SapphireCore
import SapphireWidgets

/// Checks now and then that Now Playing can still see what's playing, so a macOS update that blocks it shows in the
/// menu and the widgets, rather than as nothing playing: shortly after launch, then on unlocking once a day has
/// passed, and when a widget that uses it is added. Only while a widget uses Now Playing, since with nothing playing
/// at all, the check poses as a player for a moment. Never while locked, where nothing could be done about it.
final class NowPlayingCheck {
    private let nowPlaying: NowPlayingState
    private let layouts: LayoutModel
    private let lockState: LockStateMonitor
    /// When a check last began on its own. One that couldn't tell isn't tried again for an hour, rather than at
    /// every change to the layouts.
    private var lastAttempt: Date?

    static let interval: TimeInterval = 24 * 60 * 60
    static let retryInterval: TimeInterval = 60 * 60
    /// Long enough for launch to settle, and for a song already playing to come through, which spares the test.
    static let launchDelay: Duration = .seconds(10)
    static let kinds: Set<String> = [NowPlayingWidget.kind, LyricsWidget.kind]

    init(nowPlaying: NowPlayingState, layouts: LayoutModel, lockState: LockStateMonitor) {
        self.nowPlaying = nowPlaying
        self.layouts = layouts
        self.lockState = lockState
        lockState.addHandler { [weak self] in self?.checkIfDue() }
        layouts.addHandler { [weak self] _ in self?.checkIfDue() }
        Task { [weak self] in
            try? await Task.sleep(for: Self.launchDelay)
            self?.checkIfDue()
        }
    }

    /// For the menu's Check Again.
    func checkNow() {
        Task { await nowPlaying.check() }
    }

    private func checkIfDue() {
        guard !lockState.isLocked, lockState.isScreenVisible, isUsed,
              nowPlaying.lastChecked.map({ Date.now.timeIntervalSince($0) > Self.interval }) ?? true,
              lastAttempt.map({ Date.now.timeIntervalSince($0) > Self.retryInterval }) ?? true
        else { return }
        lastAttempt = .now
        checkNow()
    }

    /// Whether a widget on either surface, on any display, shows what's playing.
    private var isUsed: Bool {
        Surface.allCases.contains { surface in
            layouts.document.allWidgets(on: surface).contains { Self.kinds.contains($0.kind) }
        }
    }
}
