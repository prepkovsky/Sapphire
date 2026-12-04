#if DEBUG
import CoreGraphics
import Foundation
import SapphireCore

/// A second display that isn't there, for trying the editor's displays on a Mac with one. Set with
/// `defaults write dev.patrikrepkovsky.sapphire Debug.pretendDisplay 2560x1440` and remove the key to go back. Only
/// the editor lists it: no widgets are shown on it. Debug builds only.
enum PretendDisplay {
    static let id = DisplayID(rawValue: "pretend-display")
    private static let key = "Debug.pretendDisplay"

    static var info: DisplayInfo? {
        guard let value = UserDefaults.standard.string(forKey: key) else { return nil }
        let parts = value.split(separator: "x").compactMap { Double($0) }
        guard parts.count == 2, parts.allSatisfy({ $0 >= 800 && $0 <= 8000 }) else { return nil }
        let size = CGSize(width: parts[0], height: parts[1])
        // A menu bar of its own, as displays have with separate Spaces, and no Dock.
        let visible = CGRect(x: 0, y: 24, width: size.width, height: size.height - 24)
        return DisplayInfo(id: id, name: "Pretend Display", isMain: false,
                           spaces: [.lockScreen: .lockScreen(size: size), .desktop: .desktop(size: size, visibleArea: visible)])
    }
}
#endif
