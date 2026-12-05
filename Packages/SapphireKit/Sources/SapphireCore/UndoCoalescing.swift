import Foundation

/// Decides which changes undo takes back together: a run of changes with the same key, each soon after the last,
/// such as a slider being dragged, a note being typed or a widget being nudged with the arrow keys. Changes without
/// a key are always a step of their own.
public struct UndoCoalescing<Key: Hashable> {
    /// The longest pause, in seconds, between two changes taken back together.
    public var interval: TimeInterval
    private var last: (key: Key, time: TimeInterval)?

    public init(interval: TimeInterval = 1.5) {
        self.interval = interval
    }

    /// Whether a change made at `time` (in seconds, from a clock that only goes forward) is a new step to undo,
    /// rather than part of the one before.
    public mutating func startsStep(for key: Key?, at time: TimeInterval) -> Bool {
        defer { last = key.map { ($0, time) } }
        guard let key, let last else { return true }
        return last.key != key || time - last.time > interval
    }

    /// After an undo or a redo, the next change starts a step of its own.
    public mutating func reset() {
        last = nil
    }
}
