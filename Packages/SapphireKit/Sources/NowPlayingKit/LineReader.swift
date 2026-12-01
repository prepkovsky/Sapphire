import Foundation

extension FileHandle {
    /// Everything written to the handle, chunk by chunk, until end of file.
    ///
    /// Not `bytes.lines`: its reads block, and with two of them running at once (stdout and stderr) a silent
    /// pipe can stall the other one until its writer blocks on a full pipe, a deadlock.
    var chunks: AsyncStream<Data> {
        AsyncStream { continuation in
            readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty {
                    handle.readabilityHandler = nil
                    continuation.finish()
                } else {
                    continuation.yield(data)
                }
            }
            continuation.onTermination = { [weak self] _ in self?.readabilityHandler = nil }
        }
    }
}

/// Splits chunks of output into lines. A line can span many chunks: artwork alone is often hundreds of kilobytes.
struct LineBuffer {
    private var pending = Data()

    /// The lines that this chunk completes, without their newlines. Empty lines are dropped.
    mutating func append(_ chunk: Data) -> [Data] {
        var lines: [Data] = []
        var rest = chunk[...]
        while let newline = rest.firstIndex(of: 0x0A) {
            pending.append(rest[..<newline])
            if !pending.isEmpty { lines.append(pending) }
            pending = Data()
            rest = rest[rest.index(after: newline)...]
        }
        pending.append(rest)
        return lines
    }
}
