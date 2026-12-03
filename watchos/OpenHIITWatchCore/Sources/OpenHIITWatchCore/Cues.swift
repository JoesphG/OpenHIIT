import Foundation

/// A haptic the watch plays during a run.
public enum Cue: Equatable {
    /// 3, 2, 1 before an interval ends, with the phone's countdown beeps.
    case countdown
    /// A new interval began.
    case intervalStarts(rest: Bool)
    /// The run finished.
    case finished
}

/// Works out which cues to play as the screen changes.
///
/// The phone beeps at 3.5, 2.5 and 1.5s left, which is when the rounded
/// countdown turns to 3, 2 and 1, so the cues land with the beeps.
public struct CueTracker {
    private struct Seen: Equatable {
        var runId: String
        var index: Int
        var second: Int
    }

    private var seen: Seen?
    private var finished = false

    public init() {}

    public mutating func cues(for screen: WatchScreen) -> [Cue] {
        switch screen {
        case let .run(snapshot, position):
            let now = Seen(runId: snapshot.runId, index: position.index, second: position.remainingSeconds)
            defer {
                seen = now
                finished = false
            }
            // Nothing for the first look at a run, which may be mid-way.
            guard let last = seen, last.runId == now.runId, !snapshot.paused else {
                return []
            }
            if last.index != now.index {
                return [.intervalStarts(rest: snapshot.intervals[position.index].isRest)]
            }
            if last.second != now.second, (1...3).contains(now.second) {
                return [.countdown]
            }
            return []
        case .done:
            defer { finished = true }
            return seen != nil && !finished ? [.finished] : []
        case .timers, .waiting:
            seen = nil
            finished = false
            return []
        }
    }
}
