import Foundation
import Testing
@testable import SapphireCore

struct UndoCoalescingTests {
    /// Whether each change, with its key and time, starts a step of its own.
    private func steps(_ changes: [(key: String?, time: TimeInterval)], resettingBefore reset: Int? = nil) -> [Bool] {
        var coalescing = UndoCoalescing<String>(interval: 1.5)
        return changes.enumerated().map { index, change in
            if index == reset { coalescing.reset() }
            return coalescing.startsStep(for: change.key, at: change.time)
        }
    }

    @Test func aRunOfTheSameChangeIsOneStep() {
        // Each pause is measured from the change before it, so a long drag stays one step.
        #expect(steps([("corners", 10), ("corners", 10.2), ("corners", 11.5), ("corners", 12.9)])
                == [true, false, false, false])
    }

    @Test func aPauseOrAnotherChangeStartsAStep() {
        #expect(steps([("corners", 10), ("corners", 12), ("shadow", 12.1), ("corners", 12.2)])
                == [true, true, true, true])
    }

    @Test func changesWithoutAKeyAreAlwaysTheirOwn() {
        #expect(steps([(nil, 10), (nil, 10.1)]) == [true, true])
        // And they end a run.
        #expect(steps([("move", 10.2), (nil, 10.3), ("move", 10.4)]) == [true, true, true])
    }

    @Test func undoingEndsARun() {
        #expect(steps([("move", 10), ("move", 10.1)], resettingBefore: 1) == [true, true])
    }
}
