import Foundation
import IOKit
import Observation
import OSLog
import SapphireCore
import SwiftUI
import SystemConfiguration

/// A device's battery: the Mac's, a Magic accessory's, or headphones'.
public struct DeviceBattery: Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable {
        case mac, headphones, keyboard, mouse, trackpad, other

        var symbol: String {
            switch self {
            case .mac: "laptopcomputer"
            case .headphones: "airpods"
            case .keyboard: "keyboard"
            case .mouse: "magicmouse"
            case .trackpad: "rectangle.and.hand.point.up.left"
            case .other: "dot.radiowaves.left.and.right"
            }
        }

        var name: String {
            switch self {
            case .mac: "Mac"
            case .headphones: "Headphones"
            case .keyboard: "Keyboard"
            case .mouse: "Mouse"
            case .trackpad: "Trackpad"
            case .other: "Device"
            }
        }

        /// From what macOS calls the device: "Headphones", "Keyboard", "Magic Mouse"…
        init(describing text: String) {
            let text = text.lowercased()
            if text.contains("headphone") || text.contains("headset") || text.contains("airpods") || text.contains("beats") {
                self = .headphones
            } else if text.contains("keyboard") {
                self = .keyboard
            } else if text.contains("trackpad") {
                self = .trackpad
            } else if text.contains("mouse") {
                self = .mouse
            } else {
                self = .other
            }
        }
    }

    /// Part of a device with a battery of its own, such as an AirPod or its case.
    public struct Part: Hashable, Sendable {
        public var name: String
        public var percent: Int
    }

    public var id: String
    public var name: String
    public var kind: Kind
    /// The lowest of its parts, which is the one that runs out first.
    public var percent: Int
    public var isCharging: Bool
    public var parts: [Part]

    public init(id: String, name: String, kind: Kind, percent: Int, isCharging: Bool = false, parts: [Part] = []) {
        self.id = id
        self.name = name
        self.kind = kind
        self.percent = percent
        self.isCharging = isCharging
        self.parts = parts
    }
}

enum DeviceBatteryReader {
    /// "aa:bb:cc:dd:ee:ff" from "AA-BB-CC-DD-EE-FF" or "AA:BB:CC:DD:EE:FF", to match a device across sources.
    static func normalizedAddress(_ address: String) -> String {
        address.lowercased().replacingOccurrences(of: "-", with: ":")
    }

    /// Connected Bluetooth devices that report a battery, from `system_profiler SPBluetoothDataType -json`.
    /// AirPods report each bud and the case; a case away from the buds reports nothing.
    static func bluetoothDevices(from json: Data) -> [DeviceBattery] {
        guard let root = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let controllers = root["SPBluetoothDataType"] as? [[String: Any]]
        else { return [] }
        let parts = [("device_batteryLevelLeft", "Left"), ("device_batteryLevelRight", "Right"),
                     ("device_batteryLevelCase", "Case"), ("device_batteryLevelMain", "")]
        var devices: [DeviceBattery] = []
        for controller in controllers {
            for entry in controller["device_connected"] as? [[String: [String: Any]]] ?? [] {
                for (name, info) in entry {
                    let levels = parts.compactMap { key, label in
                        (info[key] as? String).flatMap(percent).map { DeviceBattery.Part(name: label, percent: $0) }
                    }
                    guard !levels.isEmpty else { continue }
                    let kind = DeviceBattery.Kind(describing: (info["device_minorType"] as? String ?? "") + " " + name)
                    // The case doesn't decide when the music stops.
                    let buds = levels.filter { $0.name != "Case" }
                    devices.append(DeviceBattery(
                        id: normalizedAddress(info["device_address"] as? String ?? name), name: name, kind: kind,
                        percent: (buds.isEmpty ? levels : buds).map(\.percent).min() ?? 0,
                        parts: levels.count > 1 ? levels : []))
                }
            }
        }
        return devices
    }

    /// "85%" or "85 %" to 85.
    static func percent(_ text: String) -> Int? {
        Int(text.filter(\.isNumber)).map { min(100, max(0, $0)) }
    }

    /// Magic Keyboard, Mouse and Trackpad, which report their battery to the HID system. Quick enough for the
    /// main thread.
    static func accessories() -> [DeviceBattery] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleDeviceManagementHIDEventService"),
                                           &iterator) == KERN_SUCCESS
        else { return [] }
        defer { IOObjectRelease(iterator) }
        var devices: [DeviceBattery] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            let property = { (key: String) in IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
            guard let percent = property("BatteryPercent") as? Int, let name = property("Product") as? String else { continue }
            let address = (property("DeviceAddress") as? String).map(normalizedAddress) ?? name
            // Bit 1 of the status flags is set while charging.
            let flags = property("BatteryStatusFlags") as? Int ?? 0
            devices.append(DeviceBattery(id: address, name: name, kind: DeviceBattery.Kind(describing: name),
                                         percent: min(100, max(0, percent)), isCharging: flags & 0x2 != 0))
        }
        return devices
    }

    /// Runs `system_profiler`, which takes a second or two, so never on the main thread.
    static func bluetoothJSON() async -> Data? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
                process.arguments = ["SPBluetoothDataType", "-json", "-detailLevel", "basic"]
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = FileHandle.nullDevice
                guard (try? process.run()) != nil else {
                    continuation.resume(returning: nil)
                    return
                }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                continuation.resume(returning: process.terminationStatus == 0 ? data : nil)
            }
        }
    }

    /// Accessories first, then other Bluetooth devices not already listed.
    static func merge(accessories: [DeviceBattery], bluetooth: [DeviceBattery]) -> [DeviceBattery] {
        let known = Set(accessories.map(\.id))
        return accessories + bluetooth.filter { !known.contains($0.id) }
    }
}

/// The Mac's battery and its accessories', checked every couple of minutes while a widget shows them. Batteries
/// drain slowly, and Bluetooth sends no notice when they do.
@MainActor
@Observable
public final class DeviceBatteriesState {
    public private(set) var devices: [DeviceBattery] = []

    static let interval: Duration = .seconds(120)

    @ObservationIgnored private let isLive: Bool
    @ObservationIgnored private var users = 0
    @ObservationIgnored private var task: Task<Void, Never>?

    public init() {
        isLive = true
    }

    /// Fixed devices, for tests.
    init(devices: [DeviceBattery]) {
        isLive = false
        self.devices = devices
    }

    public func beginUse() {
        users += 1
        guard users == 1, isLive else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(for: Self.interval, tolerance: .seconds(10))
            }
        }
    }

    public func endUse() {
        guard users > 0 else { return }
        users -= 1
        if users == 0 {
            task?.cancel()
            task = nil
        }
    }

    private func refresh() async {
        // The quick sources show at once; Bluetooth's slower list follows.
        let mac = BatteryReading.current().map {
            DeviceBattery(id: "mac", name: (SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? "Mac", kind: .mac, percent: $0.percent, isCharging: $0.isCharging)
        }
        let accessories = DeviceBatteryReader.accessories()
        let previousBluetooth = devices.filter { $0.kind != .mac && !accessories.map(\.id).contains($0.id) }
        update(mac: mac, accessories: accessories, bluetooth: previousBluetooth)
        guard let json = await DeviceBatteryReader.bluetoothJSON(), !Task.isCancelled else { return }
        update(mac: mac, accessories: accessories, bluetooth: DeviceBatteryReader.bluetoothDevices(from: json))
    }

    private func update(mac: DeviceBattery?, accessories: [DeviceBattery], bluetooth: [DeviceBattery]) {
        let all = (mac.map { [$0] } ?? []) + DeviceBatteryReader.merge(accessories: accessories, bluetooth: bluetooth)
        if all != devices { devices = all }
    }
}

public struct DeviceBatteriesWidget: SapphireWidget {
    public struct Options: Codable, Equatable, Sendable {
        public var showsMac: Bool

        public init(showsMac: Bool = true) {
            self.showsMac = showsMac
        }

        private enum CodingKeys: String, CodingKey { case showsMac }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            showsMac = container.value(.showsMac, default: true)
        }
    }

    public static let kind = "deviceBatteries"
    public static let displayName = "Batteries"
    public static let symbol = "airpods"
    public static let color = Color.mint
    public static let sizes: [WidgetSize] = [.medium, .small, .large]
    public static let defaultOptions = Options()
    public static let category = WidgetCategory.mac
    public static let redactedSummary: String? = "Levels, without device names"

    public static func variants(for size: WidgetSize) -> [WidgetVariant] {
        [WidgetVariant("rings", "Rings"), WidgetVariant("list", "List")]
    }

    public static func makeView(options: Options, context: WidgetContext) -> some View {
        DeviceBatteriesView(options: options, context: context)
    }
}

struct DeviceBatteriesView: View {
    @Environment(DeviceBatteriesState.self) private var batteries
    @Environment(\.isWidgetMonochrome) private var isMonochrome
    let options: DeviceBatteriesWidget.Options
    let context: WidgetContext

    private var devices: [DeviceBattery] {
        let shown = batteries.devices.filter { options.showsMac || $0.kind != .mac }
        let limit = switch (context.size, context.variant) {
        case (.small, "list"): 3
        case (.small, _): 4
        case (.large, "list"): 7
        case (.large, _): 8
        case (_, "list"): 3
        default: 4
        }
        return Array(shown.prefix(limit))
    }

    var body: some View {
        Group {
            if devices.isEmpty {
                WidgetPlaceholder(symbol: "battery.0percent", text: "No devices with a battery connected")
            } else if context.variant == "list" {
                list
            } else {
                rings
            }
        }
        .onAppear { batteries.beginUse() }
        .onDisappear { batteries.endUse() }
    }

    private func name(_ device: DeviceBattery) -> String {
        context.privacy == .full ? device.name : device.kind.name
    }

    private func color(_ device: DeviceBattery) -> Color {
        let color: Color = device.isCharging ? .green : device.percent <= 20 ? .red : device.percent <= 40 ? .orange : .green
        return .accent(color, monochrome: isMonochrome)
    }

    private var rings: some View {
        let isRoomy = context.size == .large && devices.count <= 4
        let columns = context.size == .small || isRoomy ? 2 : 4
        let rows = stride(from: 0, to: devices.count, by: columns).map { Array(devices[$0..<min($0 + columns, devices.count)]) }
        let diameter: CGFloat = isRoomy ? 92 : context.size == .small ? 54 : 64
        return VStack(spacing: context.size == .small ? 8 : 14) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(row) { device in
                        VStack(spacing: 4) {
                            ProgressRing(fraction: Double(device.percent) / 100, color: color(device), lineWidth: 5) {
                                Image(systemName: device.kind.symbol)
                                    .font(.system(size: diameter * 0.3, weight: .medium))
                                    .overlay(alignment: .bottomTrailing) {
                                        if device.isCharging {
                                            Image(systemName: "bolt.fill")
                                                .font(.system(size: 9, weight: .bold))
                                                .foregroundStyle(color(device))
                                                .offset(x: 8, y: 4)
                                        }
                                    }
                            }
                            .frame(width: diameter, height: diameter)
                            Text("\(device.percent)%")
                                .widgetFont(size: isRoomy ? 16 : 13, weight: .semibold, design: .rounded)
                                .monospacedDigit()
                            if context.size != .small {
                                Text(name(device))
                                    .font(.system(size: isRoomy ? 12 : 10, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    if context.size != .small {
                        ForEach(0..<(columns - row.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity) }
                    }
                }
            }
        }
        .padding(14)
    }

    private var list: some View {
        let isSmall = context.size == .small
        let isLarge = context.size == .large
        return VStack(spacing: isLarge ? 16 : 0) {
            ForEach(Array(devices.enumerated()), id: \.element.id) { index, device in
                if index > 0, !isLarge { Spacer(minLength: 6) }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: isSmall ? 4 : 8) {
                        if !isSmall {
                            Image(systemName: device.kind.symbol)
                                .font(.system(size: 13, weight: .medium))
                                .frame(width: 20)
                        }
                        Text(name(device))
                            .font(.system(size: isSmall ? 12 : 13, weight: .semibold))
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if device.isCharging {
                            Image(systemName: "bolt.fill").font(.system(size: 10)).foregroundStyle(color(device))
                        }
                        Text("\(device.percent)%")
                            .widgetFont(size: 13, weight: .semibold, design: .rounded)
                            .monospacedDigit()
                    }
                    ProgressCapsule(fraction: Double(device.percent) / 100, color: color(device), height: 5)
                    if context.size == .large, !device.parts.isEmpty {
                        Text(device.parts.map { "\($0.name.isEmpty ? "" : "\($0.name) ")\($0.percent)%" }.joined(separator: " · "))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if isLarge { Spacer(minLength: 0) }
        }
        .padding(16)
    }
}
