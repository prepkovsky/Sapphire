import AppKit

/// Takes in the files opened with Sapphire, such as a setup double-clicked in the Finder.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Set at launch, before any file can come in.
    static var openFiles: ([URL]) -> Void = { _ in }

    func application(_ application: NSApplication, open urls: [URL]) {
        Self.openFiles(urls)
    }
}
