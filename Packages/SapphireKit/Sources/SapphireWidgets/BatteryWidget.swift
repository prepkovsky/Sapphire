import Foundation
import IOKit.ps
import Observation
import SapphireCore
import SwiftUI

/// The Mac's own battery.
public struct BatteryReading: Hashable, Sendable {
    public var percent: Int
    public var isCharging: Bool
    public var isOnPower: Bool
    /// Until empty on battery, until full while charging. `nil` while macOS is still estimating.
    public var minutesRemaining: Int?

    public init(percent: Int, isCharging: Bool, isOnPower: Bool, minutesRemaining: Int? = nil) {
        self.percent = percent
        self.isCharging = isCharging
        self.isOnPower = isOnPower
        self.minutesRemaining = minutesRemaining
    }

    /// Reads one power source's description from IOKit. Only the internal battery counts.
    static func reading(from description: [String: Any]) -> BatteryReading? {
        guard description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
              let current = description[kIOPSCurrentCapacityKey] as? Int,
              let maximum = description[kIOPSMaxCapacityKey] as? Int, maximum > 0
        else { return nil }
        let isCharging = description[kIOPSIsChargingKey] as? Bool ?? false
        let isOnPower = description[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
        let minutes = description[isCharging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int
        return BatteryReading(percent: min(100, max(0, current * 100 / maximum)), isCharging: isCharging, isOnPower: isOnPower,
                              minutesRemaining: minutes.flatMap { $0 > 0 ? $0 : nil })
    }

    static func current() -> BatteryReading? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }
        for source in sources {
            if let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
               let reading = reading(from: description) {
                return reading
            }
        }
        return nil
    }
}

/// The battery, kept current from IOKit's power notifications while a widget shows it. No polling.
@MainActor
@Observable
public final class BatteryState {
    /// `nil` on a Mac without a battery.
    public private(set) var reading: BatteryReading?

    @ObservationIgnored private var users = 0
    @ObservationIgnored private var runLoopSource: CFRunLoopSource?

    public init() {}

    public func beginUse() {
        users += 1
        if users == 1 { start() }
    }

    public func endUse() {
        guard users > 0 else { return }
        users -= 1
        if users == 0 { stop() }
    }

    private func start() {
        update()
        // The callback gets this object back through `context`. It stays registered only while in use, and the
        // state lives as long as the app, so the unretained pointer is never left dangling.
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let state = Unmanaged<BatteryState>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { state.update() }
        }, context)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        runLoopSource = source
    }

    private func stop() {
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        runLoopSource = nil
    }

    private func update() {
        let reading = BatteryReading.current()
        if reading != self.reading { self.reading = reading }
    }
}

public struct BatteryWidget: SapphireWidget {
    public struct Options: Codable, Equatable, Sendable {
        public init() {}
    }

    public static let kind = "battery"
    public static let displayName = "Battery"
    public static let symbol = "battery.75percent"
    public static let sizes: [WidgetSize] = [.small, .medium]
    public static let defaultOptions = Options()

    public static func makeView(options: Options, context: WidgetContext) -> some View {
        BatteryView(size: context.size)
    }
}

struct BatteryView: View {
    @Environment(BatteryState.self) private var battery
    let size: WidgetSize

    var body: some View {
        Group {
            if let reading = battery.reading {
                if size == .small {
                    VStack(spacing: 10) {
                        ring(reading, diameter: 86)
                        Text(status(reading))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.7))
                            .lineLimit(1)
                    }
                } else {
                    HStack(spacing: 20) {
                        ring(reading, diameter: 104)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("MacBook").font(.system(size: 20, weight: .semibold))
                            Text(status(reading)).font(.system(size: 15, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                        }
                        Spacer(minLength: 0)
                    }
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "powerplug.fill").font(.system(size: 34))
                    Text("Power adapter").font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                }
            }
        }
        .padding(16)
        .onAppear { battery.beginUse() }
        .onDisappear { battery.endUse() }
    }

    private func ring(_ reading: BatteryReading, diameter: CGFloat) -> some View {
        ZStack {
            Circle().stroke(.white.opacity(0.15), lineWidth: 8)
            Circle()
                .trim(from: 0, to: CGFloat(reading.percent) / 100)
                .stroke(color(reading), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                if reading.isCharging {
                    Image(systemName: "bolt.fill").font(.system(size: 13, weight: .bold))
                }
                Text("\(reading.percent)%")
                    .font(.system(size: diameter * 0.24, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
        }
        .frame(width: diameter, height: diameter)
    }

    private func color(_ reading: BatteryReading) -> Color {
        if reading.isCharging || reading.isOnPower { return .green }
        return reading.percent <= 20 ? .red : .white
    }

    private func status(_ reading: BatteryReading) -> String {
        if reading.isCharging {
            return reading.minutesRemaining.map { "Full in \(Self.duration($0))" } ?? "Charging"
        }
        if reading.isOnPower { return "On power" }
        return reading.minutesRemaining.map { "\(Self.duration($0)) left" } ?? "On battery"
    }

    private static func duration(_ minutes: Int) -> String {
        minutes >= 60 ? "\(minutes / 60) h \(minutes % 60) min" : "\(minutes) min"
    }
}
