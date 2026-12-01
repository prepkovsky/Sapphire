import Foundation

/// A private window-server space that macOS draws above the lock screen.
///
/// There's no public API for this. The calls go to SkyLight, the private framework behind the window
/// server, the same way SkyLightWindow does it (MIT, https://github.com/Lakr233/SkyLightWindow).
/// Every symbol is looked up at runtime, so a macOS update that removes one makes `init` throw
/// instead of crashing the app.
@MainActor
public final class LockScreenSpace {
    public enum Failure: Error, CustomStringConvertible {
        case frameworkUnavailable
        case symbolMissing(String)
        case spaceNotCreated

        public var description: String {
            switch self {
            case .frameworkUnavailable: "the SkyLight framework couldn't be loaded"
            case .symbolMissing(let name): "SkyLight has no \(name)"
            case .spaceNotCreated: "SLSSpaceCreate returned no space"
            }
        }
    }

    private typealias MainConnectionID = @convention(c) () -> Int32
    private typealias SpaceCreate = @convention(c) (Int32, Int32, Int32) -> UInt64
    private typealias SpaceSetAbsoluteLevel = @convention(c) (Int32, UInt64, Int32) -> Int32
    private typealias ShowSpaces = @convention(c) (Int32, CFArray) -> Int32
    private typealias AddWindowsToSpace = @convention(c) (Int32, UInt64, CFArray, Int32) -> Int32

    private static let frameworkPath = "/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight"
    /// Reverse-engineered absolute space levels: the lock screen is 300, so 400 is drawn on top of it.
    private static let notificationCenterAtScreenLockLevel: Int32 = 400

    public let connectionID: Int32
    public let spaceID: UInt64
    /// Raw return values, kept for diagnostics. On macOS 27.2 setting the level returns 0, but showing the space
    /// returns non-zero values even when it works, so neither can be used to detect failure (see docs/spikes.md).
    public let setLevelResult: Int32
    public let showResult: Int32
    private let addWindowsToSpace: AddWindowsToSpace

    public init() throws(Failure) {
        guard let handle = dlopen(Self.frameworkPath, RTLD_NOW) else { throw .frameworkUnavailable }
        let mainConnectionID: MainConnectionID = try Self.symbol("SLSMainConnectionID", in: handle)
        let spaceCreate: SpaceCreate = try Self.symbol("SLSSpaceCreate", in: handle)
        let setAbsoluteLevel: SpaceSetAbsoluteLevel = try Self.symbol("SLSSpaceSetAbsoluteLevel", in: handle)
        let showSpaces: ShowSpaces = try Self.symbol("SLSShowSpaces", in: handle)
        addWindowsToSpace = try Self.symbol("SLSSpaceAddWindowsAndRemoveFromSpaces", in: handle)

        connectionID = mainConnectionID()
        // Space IDs are small numbers. Masking keeps the value right whether SkyLight returns 32 or 64 bits.
        spaceID = spaceCreate(connectionID, 1, 0) & 0xFFFF_FFFF
        guard spaceID != 0 else { throw .spaceNotCreated }

        setLevelResult = setAbsoluteLevel(connectionID, spaceID, Self.notificationCenterAtScreenLockLevel)
        showResult = showSpaces(connectionID, [NSNumber(value: spaceID)] as CFArray)
    }

    /// Moves a window into the space so it's drawn above the lock screen. Returns SkyLight's raw result, which
    /// isn't a reliable error code: it's non-zero on macOS 27.2 even when the move works.
    @discardableResult
    public func add(windowNumber: Int) -> Int32 {
        // The trailing 7 is a flags value used by SkyLightWindow and yabai; what it means isn't documented.
        addWindowsToSpace(connectionID, spaceID, [NSNumber(value: windowNumber)] as CFArray, 7)
    }

    private static func symbol<Function>(_ name: String, in handle: UnsafeMutableRawPointer) throws(Failure) -> Function {
        guard let pointer = dlsym(handle, name) else { throw .symbolMissing(name) }
        return unsafeBitCast(pointer, to: Function.self)
    }
}
