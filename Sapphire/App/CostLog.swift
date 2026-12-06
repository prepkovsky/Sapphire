import AppKit
import OSLog

/// Writes what Sapphire cost while the Mac was in each state (unlocked, locked, or with nothing on screen) to the
/// log, each time the state changes: CPU and memory, Sapphire's own and its helpers' (the now-playing adapter, and
/// `system_profiler` for accessory batteries). It only reads the
/// clock and the kernel's counters at those changes, so it runs no timer. `swift scripts/cost-report.swift` adds
/// the entries up.
final class CostLog {
    /// The widgets shown at the end of a period, which are those shown during it. Set once the hosts exist.
    var shownWidgets: () -> (lockScreen: Int, desktop: Int) = { (0, 0) }
    /// Whether the Now Playing island was on screen at the end of a period.
    var islandShown: () -> Bool = { false }

    private let lockState: LockStateMonitor
    private let helperProcesses: () -> [pid_t]
    private var period: Sample
    private var state: String
    private var terminationObserver: NSObjectProtocol?
    private let log = Logger(subsystem: "dev.patrikrepkovsky.sapphire", category: "Cost")

    /// Create it before anything else listens to `lockState`, so each period ends before the next state's widgets
    /// are shown, and showing them counts towards the state they're shown for.
    init(lockState: LockStateMonitor, helperProcesses: @escaping () -> [pid_t]) {
        self.lockState = lockState
        self.helperProcesses = helperProcesses
        period = Sample.now(helpers: helperProcesses())
        state = Self.state(of: lockState)
        lockState.addHandler { [weak self] in self?.stateChanged() }
        terminationObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                                                     object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.write() }
        }
    }

    private func stateChanged() {
        let next = Self.state(of: lockState)
        guard next != state else { return }
        write()
        state = next
    }

    /// Logs the period that just ended and starts the next.
    private func write() {
        let end = Sample.now(helpers: helperProcesses())
        let seconds = end.time - period.time
        defer { period = end }
        guard seconds >= 1 else { return }
        let appCPU = (end.appCPU - period.appCPU) / seconds * 100
        let helperCPU = (end.helperCPU - period.helperCPU) / seconds * 100
        let widgets = shownWidgets()
        log.notice("""
            cost state=\(self.state, privacy: .public) seconds=\(seconds, format: .fixed(precision: 1), privacy: .public) \
            cpu=\(appCPU, format: .fixed(precision: 3), privacy: .public) \
            memory=\(end.appFootprint, format: .fixed(precision: 1), privacy: .public) \
            helperCPU=\(helperCPU, format: .fixed(precision: 3), privacy: .public) \
            helperMemory=\(end.helperFootprint, format: .fixed(precision: 1), privacy: .public) \
            lockScreenWidgets=\(widgets.lockScreen, privacy: .public) desktopWidgets=\(widgets.desktop, privacy: .public) \
            island=\(self.islandShown() ? 1 : 0, privacy: .public)
            """)
    }

    private static func state(of lockState: LockStateMonitor) -> String {
        guard lockState.isScreenVisible else { return "off" }
        return lockState.isLocked ? "locked" : "unlocked"
    }

    /// The counters at one moment. CPU in seconds since each process started, memory as Activity Monitor counts
    /// it, in MB.
    private struct Sample {
        var time: TimeInterval
        var appCPU: Double
        var appFootprint: Double
        var helperCPU: Double
        var helperFootprint: Double

        static func now(helpers: [pid_t]) -> Sample {
            let app = usage(of: getpid())
            let running = helpers.compactMap(usage)
            // Helpers that have finished count here, once collected; those still running, from their own counters.
            var finished = rusage()
            getrusage(RUSAGE_CHILDREN, &finished)
            return Sample(time: ProcessInfo.processInfo.systemUptime,
                          appCPU: app?.cpu ?? 0,
                          appFootprint: app?.footprint ?? 0,
                          helperCPU: seconds(finished.ru_utime) + seconds(finished.ru_stime) + running.map(\.cpu).reduce(0, +),
                          helperFootprint: running.map(\.footprint).reduce(0, +))
        }

        private static func usage(of pid: pid_t) -> (cpu: Double, footprint: Double)? {
            var info = rusage_info_v2()
            let result = withUnsafeMutablePointer(to: &info) { pointer in
                pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) }
            }
            guard result == 0 else { return nil }
            // In Mach time units, which are nanoseconds only on Intel.
            let ticks = Double(info.ri_user_time + info.ri_system_time)
            return (ticks * timebase / 1_000_000_000, Double(info.ri_phys_footprint) / 1_048_576)
        }

        private static let timebase: Double = {
            var info = mach_timebase_info_data_t()
            mach_timebase_info(&info)
            return info.denom == 0 ? 1 : Double(info.numer) / Double(info.denom)
        }()

        private static func seconds(_ time: timeval) -> Double {
            Double(time.tv_sec) + Double(time.tv_usec) / 1_000_000
        }
    }
}
