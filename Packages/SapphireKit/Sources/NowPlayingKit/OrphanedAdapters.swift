import Darwin
import Foundation

extension MediaRemoteAdapterSource {
    /// Stops adapters left running by an earlier Sapphire that was killed or crashed before it could stop them.
    ///
    /// launchd adopts them, so their parent is process 1, and they'd keep running until the next change in what's
    /// playing makes their output pipe fail. Only this user's perl processes running the adapter from an app named
    /// `appName` (such as `Sapphire.app`) are touched. Returns how many were stopped.
    @discardableResult
    public static func terminateOrphans(ofAppNamed appName: String) -> Int {
        let marker = "/\(appName)/Contents/Frameworks/MediaRemoteAdapter.framework"
        var stopped = 0
        for pid in allProcessIDs() {
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
                  info.pbi_ppid == 1, info.pbi_uid == getuid(),
                  let arguments = arguments(of: pid),
                  arguments.contains(where: { $0.hasSuffix("/mediaremote-adapter.pl") }),
                  arguments.contains(where: { $0.contains(marker) })
            else { continue }
            if kill(pid, SIGTERM) == 0 { stopped += 1 }
        }
        return stopped
    }

    private static func allProcessIDs() -> [pid_t] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        // Room for processes started between the two calls.
        var pids = [pid_t](repeating: 0, count: Int(count) + 64)
        let filled = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        return Array(pids.prefix(Int(max(filled, 0)))).filter { $0 > 0 }
    }

    /// A process's arguments, from `KERN_PROCARGS2`: the argument count, the executable path, padding, then the
    /// arguments, each ending in a NUL.
    static func arguments(of pid: pid_t) -> [String]? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
        let count = buffer.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        var index = MemoryLayout<Int32>.size
        while index < size, buffer[index] != 0 { index += 1 }
        while index < size, buffer[index] == 0 { index += 1 }
        var arguments: [String] = []
        while arguments.count < count, index < size {
            let start = index
            while index < size, buffer[index] != 0 { index += 1 }
            arguments.append(String(decoding: buffer[start..<index], as: UTF8.self))
            index += 1
        }
        return arguments
    }
}
