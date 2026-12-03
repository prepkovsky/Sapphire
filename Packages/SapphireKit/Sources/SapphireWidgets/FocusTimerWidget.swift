import AppKit
import Foundation
import Observation
import SapphireCore
import SwiftUI

/// A focus timer's state, kept so it carries on across a lock, or Sapphire quitting.
struct FocusSession: Codable, Equatable, Sendable {
    enum Phase: String, Codable, Sendable { case focus, rest }

    var phase: Phase = .focus
    /// While running.
    var endsAt: Date?
    /// While paused.
    var pausedRemaining: TimeInterval?
    var focusLength: TimeInterval = 25 * 60
    var restLength: TimeInterval = 5 * 60
    var completedToday = 0
    /// The day `completedToday` counts, as "2026-12-02".
    var day = ""

    var isRunning: Bool { endsAt != nil }
    var isIdle: Bool { endsAt == nil && pausedRemaining == nil }

    var length: TimeInterval { phase == .focus ? focusLength : restLength }

    func remaining(at date: Date) -> TimeInterval {
        if let endsAt { return max(0, endsAt.timeIntervalSince(date)) }
        return pausedRemaining ?? length
    }

    mutating func start(focus: TimeInterval, rest: TimeInterval, at date: Date) {
        if isIdle {
            focusLength = focus
            restLength = rest
            phase = .focus
        }
        endsAt = date.addingTimeInterval(remaining(at: date))
        pausedRemaining = nil
    }

    mutating func pause(at date: Date) {
        guard let endsAt else { return }
        pausedRemaining = max(0, endsAt.timeIntervalSince(date))
        self.endsAt = nil
    }

    mutating func reset() {
        endsAt = nil
        pausedRemaining = nil
        phase = .focus
    }

    /// When a phase is over: a finished focus counts and a break starts; a finished break waits for the next focus.
    mutating func finishPhase(at date: Date, today: String) {
        if day != today {
            day = today
            completedToday = 0
        }
        if phase == .focus {
            completedToday += 1
            phase = .rest
            endsAt = date.addingTimeInterval(restLength)
        } else {
            phase = .focus
            endsAt = nil
        }
        pausedRemaining = nil
    }
}

/// One focus timer for the whole app, so it's the same on the desktop and the lock screen. It runs on its own,
/// waking only when a phase ends, and plays a sound then.
@MainActor
@Observable
public final class FocusTimerState {
    private(set) var session: FocusSession {
        didSet { save() }
    }
    @ObservationIgnored private var ending: Task<Void, Never>?
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored var playsSound = true

    private static let key = "FocusTimer.session"

    public init() {
        defaults = .standard
        var session = (UserDefaults.standard.data(forKey: Self.key)).flatMap { try? JSONDecoder().decode(FocusSession.self, from: $0) }
            ?? FocusSession()
        // Ran out while Sapphire wasn't running.
        if let endsAt = session.endsAt, endsAt <= .now { session.reset() }
        self.session = session
        scheduleEnd()
    }

    /// Never saved, for tests.
    init(session: FocusSession) {
        defaults = nil
        self.session = session
    }

    func start(focusMinutes: Int, restMinutes: Int, sound: Bool) {
        playsSound = sound
        session.start(focus: TimeInterval(focusMinutes * 60), rest: TimeInterval(restMinutes * 60), at: .now)
        scheduleEnd()
    }

    func pause() {
        session.pause(at: .now)
        scheduleEnd()
    }

    func reset() {
        session.reset()
        scheduleEnd()
    }

    /// Ends the phase now, as if it had run out.
    func skip() {
        session.finishPhase(at: .now, today: Self.today())
        scheduleEnd()
    }

    private func scheduleEnd() {
        ending?.cancel()
        guard let endsAt = session.endsAt else { return }
        ending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, endsAt.timeIntervalSinceNow)), tolerance: .milliseconds(200))
            guard !Task.isCancelled, let self else { return }
            if self.playsSound { NSSound(named: self.session.phase == .focus ? "Glass" : "Hero")?.play() }
            self.session.finishPhase(at: .now, today: Self.today())
            self.scheduleEnd()
        }
    }

    private static func today() -> String {
        DayKey.string(for: .now)
    }

    private func save() {
        guard let defaults, let data = try? JSONEncoder().encode(session) else { return }
        defaults.set(data, forKey: Self.key)
    }
}

public struct FocusTimerWidget: SapphireWidget {
    public struct Options: Codable, Equatable, Sendable {
        public var focusMinutes: Int
        public var restMinutes: Int
        public var playsSound: Bool

        public init(focusMinutes: Int = 25, restMinutes: Int = 5, playsSound: Bool = true) {
            self.focusMinutes = focusMinutes
            self.restMinutes = restMinutes
            self.playsSound = playsSound
        }

        private enum CodingKeys: String, CodingKey { case focusMinutes, restMinutes, playsSound }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            focusMinutes = container.value(.focusMinutes, default: 25)
            restMinutes = container.value(.restMinutes, default: 5)
            playsSound = container.value(.playsSound, default: true)
        }
    }

    public static let kind = "focusTimer"
    public static let displayName = "Focus Timer"
    public static let symbol = "timer"
    public static let color = Color.indigo
    public static let sizes: [WidgetSize] = [.small, .medium]
    public static let defaultOptions = Options()
    public static let category = WidgetCategory.time

    public static func variants(for size: WidgetSize) -> [WidgetVariant] {
        [WidgetVariant("ring", "Ring"), WidgetVariant("minimal", "Minimal")]
    }

    public static func makeView(options: Options, context: WidgetContext) -> some View {
        FocusTimerView(options: options, context: context)
    }
}

struct FocusTimerView: View {
    @Environment(FocusTimerState.self) private var timer
    @Environment(\.isWidgetMonochrome) private var isMonochrome
    let options: FocusTimerWidget.Options
    let context: WidgetContext

    var body: some View {
        let session = timer.session
        // Ticks every second only while it runs.
        TimelineView(.periodic(from: .now, by: session.isRunning ? 1 : 3600)) { timeline in
            let remaining = session.remaining(at: timeline.date)
            switch (context.size, context.variant) {
            case (.small, "minimal"): smallMinimal(session, remaining: remaining)
            case (.small, _): smallRing(session, remaining: remaining)
            case (_, "minimal"): mediumMinimal(session, remaining: remaining)
            default: mediumRing(session, remaining: remaining)
            }
        }
    }

    private func color(_ session: FocusSession) -> Color {
        .accent(session.phase == .focus ? .red : .green, monochrome: isMonochrome)
    }

    private func progress(_ session: FocusSession, remaining: TimeInterval) -> Double {
        session.length > 0 ? 1 - remaining / session.length : 0
    }

    private func phaseName(_ session: FocusSession) -> String {
        if session.isIdle { return "Ready to focus" }
        let name = session.phase == .focus ? "Focus" : "Break"
        return session.isRunning ? name : "\(name) · paused"
    }

    private func smallRing(_ session: FocusSession, remaining: TimeInterval) -> some View {
        VStack(spacing: 8) {
            ProgressRing(fraction: progress(session, remaining: remaining), color: color(session), lineWidth: 8) {
                VStack(spacing: 0) {
                    Text(Self.clock(remaining))
                        .widgetFont(size: 24, weight: .semibold, design: .rounded)
                        .monospacedDigit()
                    Text(session.phase == .focus ? "Focus" : "Break")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 96, height: 96)
            controls(session, size: 26)
        }
        .padding(12)
    }

    private func smallMinimal(_ session: FocusSession, remaining: TimeInterval) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Label(phaseName(session), systemImage: session.phase == .focus ? "target" : "cup.and.saucer.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(color(session))
                .lineLimit(1)
            Spacer(minLength: 0)
            Text(Self.clock(remaining))
                .widgetFont(size: 46, weight: .semibold, design: .rounded)
                .monospacedDigit()
                .minimumScaleFactor(0.6)
            ProgressCapsule(fraction: progress(session, remaining: remaining), color: color(session), height: 5)
            Spacer(minLength: 8)
            controls(session, size: 26)
        }
        .padding(16)
    }

    private func mediumRing(_ session: FocusSession, remaining: TimeInterval) -> some View {
        HStack(spacing: 20) {
            ProgressRing(fraction: progress(session, remaining: remaining), color: color(session), lineWidth: 10) {
                Text(Self.clock(remaining))
                    .widgetFont(size: 28, weight: .semibold, design: .rounded)
                    .monospacedDigit()
            }
            .frame(width: 128, height: 128)
            VStack(alignment: .leading, spacing: 10) {
                Text(phaseName(session))
                    .font(.system(size: 17, weight: .semibold))
                sessions(session)
                controls(session, size: 30)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
    }

    private func mediumMinimal(_ session: FocusSession, remaining: TimeInterval) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(phaseName(session)).font(.system(size: 15, weight: .semibold)).foregroundStyle(color(session))
                Spacer()
                sessions(session)
            }
            HStack(alignment: .lastTextBaseline) {
                Text(Self.clock(remaining))
                    .widgetFont(size: 56, weight: .semibold, design: .rounded)
                    .monospacedDigit()
                Spacer()
                controls(session, size: 30)
            }
            ProgressCapsule(fraction: progress(session, remaining: remaining), color: color(session), height: 6)
        }
        .padding(18)
    }

    /// A dot for each focus finished today.
    private func sessions(_ session: FocusSession) -> some View {
        let done = session.day == DayKey.string(for: .now) ? session.completedToday : 0
        return HStack(spacing: 4) {
            ForEach(0..<max(4, min(done, 8)), id: \.self) { index in
                Circle()
                    .fill(index < done ? color(session) : Color.primary.opacity(0.2))
                    .frame(width: 7, height: 7)
            }
        }
        .accessibilityLabel("\(done) focus sessions today")
    }

    private func controls(_ session: FocusSession, size: CGFloat) -> some View {
        HStack(spacing: 10) {
            button(session.isRunning ? "pause.fill" : "play.fill", size: size, prominent: true) {
                if session.isRunning {
                    timer.pause()
                } else {
                    timer.start(focusMinutes: options.focusMinutes, restMinutes: options.restMinutes, sound: options.playsSound)
                }
            }
            if !session.isIdle {
                button("forward.end.fill", size: size, prominent: false) { timer.skip() }
                button("arrow.counterclockwise", size: size, prominent: false) { timer.reset() }
            }
        }
    }

    private func button(_ symbol: String, size: CGFloat, prominent: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.42, weight: .bold))
                .frame(width: size, height: size)
                .background(prominent ? AnyShapeStyle(color(timer.session)) : AnyShapeStyle(.primary.opacity(0.15)), in: Circle())
                .foregroundStyle(prominent ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }

    /// "24:59", or "1:05:00" past an hour.
    nonisolated static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.up))
        let hours = total / 3600, minutes = total % 3600 / 60, rest = total % 60
        let twoDigits = { (value: Int) in value < 10 ? "0\(value)" : "\(value)" }
        return hours > 0 ? "\(hours):\(twoDigits(minutes)):\(twoDigits(rest))" : "\(twoDigits(minutes)):\(twoDigits(rest))"
    }
}
