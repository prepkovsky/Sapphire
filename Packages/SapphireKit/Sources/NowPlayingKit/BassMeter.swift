import Foundation
import Observation

/// The bass of whatever the Mac plays, for the island's bass chart, heard through a Core Audio tap (macOS 14.2 and
/// later). It listens only while a chart on screen uses it: charts call `beginUse()` while music plays and
/// `endUse()` when it stops or they go.
///
/// macOS asks once whether Sapphire may hear what the Mac plays (“System Audio Recording Only”). Only Settings asks,
/// through `requestAccess()`, and nothing listens before then, so the prompt never appears anywhere else. A tap macOS
/// doesn't allow hears only silence, which is how `hearsSound` can tell.
@MainActor
@Observable
public final class BassMeter {
    public static var isSupported: Bool {
        if #available(macOS 14.2, *) { true } else { false }
    }

    /// Whether Settings has asked macOS yet. Until then, charts show the decorative bars.
    public private(set) var hasAsked = UserDefaults.standard.bool(forKey: BassMeter.askedKey)
    /// `nil` until it has listened for a few seconds while being used, then whether anything but silence came in.
    /// Silence all along most likely means macOS doesn't allow it.
    public private(set) var hearsSound: Bool?

    /// After this long with nothing but silence, `hearsSound` turns `false`.
    static let silenceLimit: TimeInterval = 4
    private static let askedKey = "BassMeter.asked"

    @ObservationIgnored private var users = 0
    @ObservationIgnored private var tap: AnyObject?
    @ObservationIgnored private var frames: Task<Void, Never>?
    @ObservationIgnored private var subscribers: [UUID: AsyncStream<[Float]>.Continuation] = [:]
    @ObservationIgnored private var lastSound: Date?
    @ObservationIgnored private var startedAt = Date.now

    public init() {}

    /// The levels, from 0 to 1 for each of `BassAnalyzer.bandCount` bands, about 30 times a second while listening.
    public func levels() -> AsyncStream<[Float]> {
        let (stream, continuation) = AsyncStream.makeStream(of: [Float].self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        subscribers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in self?.subscribers[id] = nil }
        }
        return stream
    }

    public func beginUse() {
        users += 1
        if users == 1 { start() }
    }

    public func endUse() {
        guard users > 0 else { return }
        users -= 1
        if users == 0 { stop() }
    }

    /// Listens for a moment, which makes macOS ask for permission the first time. Settings calls this when the bass
    /// chart is turned on, never a chart.
    public func requestAccess() {
        hasAsked = true
        UserDefaults.standard.set(true, forKey: Self.askedKey)
        beginUse()
        Task {
            try? await Task.sleep(for: .seconds(Self.silenceLimit + 1))
            endUse()
        }
    }

    private func start() {
        guard hasAsked, tap == nil, #available(macOS 14.2, *) else { return }
        let (stream, continuation) = AsyncStream.makeStream(of: BassFrame.self, bufferingPolicy: .bufferingNewest(1))
        let tap = SystemAudioTap { continuation.yield($0) }
        self.tap = tap
        startedAt = .now
        lastSound = nil
        frames = Task { [weak self] in
            for await frame in stream {
                self?.receive(frame)
            }
        }
        tap.start()
    }

    private func stop() {
        if #available(macOS 14.2, *) { (tap as? SystemAudioTap)?.stop() }
        tap = nil
        frames?.cancel()
        frames = nil
        for subscriber in subscribers.values { subscriber.yield(Array(repeating: 0, count: BassAnalyzer.bandCount)) }
    }

    private func receive(_ frame: BassFrame) {
        let now = Date.now
        if frame.heardSound {
            lastSound = now
            if hearsSound != true { hearsSound = true }
        } else if now.timeIntervalSince(lastSound ?? startedAt) > Self.silenceLimit, hearsSound != false {
            hearsSound = false
        }
        for subscriber in subscribers.values { subscriber.yield(frame.levels) }
    }
}
