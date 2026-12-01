#if DEBUG
import AppKit
import OSLog
import SwiftUI

/// Spike W from the plan: how do desktop widgets behave with Spaces, Mission Control, Show Desktop, Stage Manager
/// and full-screen apps, and do they take clicks behind or above Finder's desktop icons? Both layers stay behind
/// every app window; widgets floating above apps aren't planned. Shows one panel per layer on every display.
/// Debug builds only. Everything it sees goes to the unified log; read it back with:
///
///     /usr/bin/log show --last 1h --style compact --predicate 'subsystem == "dev.patrikrepkovsky.sapphire"'
@Observable
final class DesktopTest {
    enum Layer: String, CaseIterable {
        case behindIcons = "Behind icons"
        case aboveIcons = "Above icons"

        /// On macOS 27 the wallpaper is one level below the desktop level, and Finder's icons are at the desktop
        /// icon level, so the desktop level lands between them.
        var level: NSWindow.Level {
            switch self {
            case .behindIcons: NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
            case .aboveIcons: NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
            }
        }
    }

    var isEnabled = UserDefaults.standard.bool(forKey: DesktopTest.enabledKey) {
        didSet { enabledChanged() }
    }
    private(set) var taps: [Layer: Int] = [:]

    var summary: String {
        isEnabled ? Layer.allCases.map { "\($0.rawValue): \(taps[$0, default: 0])" }.joined(separator: " · ") : "Off"
    }

    @ObservationIgnored private var panels: [(layer: Layer, panel: NSPanel)] = []
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    private static let enabledKey = "DesktopTest.enabled"
    private let log = Logger(subsystem: "dev.patrikrepkovsky.sapphire", category: "DesktopTest")

    init() {
        observeSystemEvents()
        if isEnabled { showPanels(reason: "launch") }
    }

    func tap(_ layer: Layer, on screenName: String) {
        taps[layer, default: 0] += 1
        log.notice("Tap \(self.taps[layer, default: 0], privacy: .public) on \(layer.rawValue, privacy: .public) (\(screenName, privacy: .public))")
    }

    private func enabledChanged() {
        UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
        log.notice("Test \(self.isEnabled ? "enabled" : "disabled", privacy: .public)")
        if isEnabled { showPanels(reason: "enabled") } else { hidePanels() }
    }

    private func showPanels(reason: String) {
        hidePanels()
        let size = CGSize(width: 250, height: 150)
        for screen in NSScreen.screens {
            let area = screen.visibleFrame
            for (index, layer) in Layer.allCases.enumerated() {
                let origin = CGPoint(x: area.minX + 40 + CGFloat(index) * (size.width + 24), y: area.maxY - 40 - size.height)
                let panel = DesktopTestPanel(frame: CGRect(origin: origin, size: size), level: layer.level,
                                             content: DesktopTestView(test: self, layer: layer, screenName: screen.localizedName))
                panel.orderFrontRegardless()
                panels.append((layer, panel))
            }
        }
        log.notice("Panels shown (\(reason, privacy: .public)) on \(NSScreen.screens.map(\.localizedName).joined(separator: ", "), privacy: .public)")
    }

    private func hidePanels() {
        guard !panels.isEmpty else { return }
        panels.forEach { $0.panel.close() }
        panels.removeAll()
        log.notice("Panels removed")
    }

    /// Whether each layer's panels are on the Space being shown, to check that they follow every Space.
    private func logSpaceChange() {
        let onSpace = Layer.allCases.map { layer in
            let visible = panels.filter { $0.layer == layer }.map { $0.panel.isOnActiveSpace }
            return "\(layer.rawValue): \(visible.allSatisfy { $0 } ? "on this Space" : "missing")"
        }
        log.notice("Space changed. \(onSpace.joined(separator: ", "), privacy: .public)")
    }

    private func observeSystemEvents() {
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isEnabled else { return }
                self.logSpaceChange()
            }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isEnabled else { return }
                self.showPanels(reason: "screens changed")
            }
        })
    }
}

/// A desktop widget stand-in: never key, so typing elsewhere isn't interrupted, and on every Space.
private final class DesktopTestPanel: NSPanel {
    init(frame: CGRect, level: NSWindow.Level, content: some View) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        self.level = level
        // On every Space, and left in place by Mission Control and Show Desktop.
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        contentView = FirstClickHostingView(rootView: content)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private struct DesktopTestView: View {
    let test: DesktopTest
    let layer: DesktopTest.Layer
    let screenName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(layer.rawValue).font(.headline)
            // Ticks every second, which shows whether the panel keeps redrawing.
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(context.date, format: .dateTime.hour().minute().second())
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
            Spacer(minLength: 0)
            Button("Tap me (\(test.taps[layer, default: 0]))") {
                test.tap(layer, on: screenName)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(BlurBackground())
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .environment(\.colorScheme, .dark)
    }
}
#endif
