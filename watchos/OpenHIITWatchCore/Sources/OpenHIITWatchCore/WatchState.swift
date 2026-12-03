import Foundation

/// What the watch shows.
public enum WatchScreen: Equatable {
    /// No timers from the phone yet.
    case waiting
    /// The phone's timers, to start one.
    case timers
    /// A run in progress.
    case run(RunSnapshot, RunPosition)
    /// A run that just finished on its own.
    case done(name: String, totalMs: Int)
}

/// The watch's state, fed by what the phone publishes and the user's taps.
///
/// Mirrors the Wear OS app (wear/lib/main.dart). The phone stays the source
/// of truth; the watch counts down locally from its last snapshot.
public struct WatchState {
    /// A start request waits this long for the phone's run before giving up.
    /// The phone app may have to launch first, so allow for a cold start.
    public static let startTimeout: TimeInterval = 15
    /// How long the "couldn't start" hint stays up.
    public static let hintDuration: TimeInterval = 6
    /// How long "Done!" shows after a run finishes.
    public static let doneShownFor: TimeInterval = 8

    public private(set) var snapshot: RunSnapshot?
    public private(set) var timers: [TimerSummary] = []
    public private(set) var startingId: String?
    private var startRequestedAt: Date?
    private var startFailedAt: Date?
    // A run ended from the watch, ignored until the phone confirms it's over.
    private var stoppedRunId: String?
    private var finished: (name: String, totalMs: Int, at: Date)?

    public init() {}

    /// Takes in something the phone published at `path`.
    public mutating func receive(path: String, json: String?, now: Date) {
        switch path {
        case WatchProtocol.timersPath:
            timers = TimerSummary.parseList(json)
        case WatchProtocol.runPath:
            receiveRun(RunSnapshot.parse(json), now: now)
        default:
            break
        }
    }

    private mutating func receiveRun(_ new: RunSnapshot?, now: Date) {
        if let new = new, new.active, new.runId == stoppedRunId {
            return
        }
        if let old = snapshot, old.active, let new = new, !new.active, new.runId == old.runId,
           old.runId != stoppedRunId
        {
            // The phone ended the run. If the countdown here had (nearly) run
            // out, it finished rather than being stopped, so say so.
            let position = old.position(at: now)
            let nearlyDone = position.index == old.intervals.count - 1 && position.remainingMs < 1500
            if position.done || nearlyDone {
                finished = (old.name, old.totalMs, now)
            }
        }
        snapshot = new
        if let new = new, new.active {
            startingId = nil
            startFailedAt = nil
            finished = nil
        }
    }

    /// Asks to start `timer`. Returns whether to send the start to the phone;
    /// only one start waits at a time.
    public mutating func requestStart(_ timer: TimerSummary, now: Date) -> Bool {
        if startingId != nil {
            return false
        }
        startingId = timer.id
        startRequestedAt = now
        startFailedAt = nil
        return true
    }

    /// Freezes the run at once when pausing; the phone's next snapshot
    /// confirms it.
    public mutating func pause(now: Date) {
        guard let snapshot = snapshot, !snapshot.paused else {
            return
        }
        self.snapshot = snapshot.paused(at: snapshot.position(at: now), now: now)
    }

    /// Ends the run, as the phone's back button does, and goes back to the
    /// timer list.
    public mutating func stop() {
        stoppedRunId = snapshot?.runId
        snapshot = nil
        finished = nil
    }

    /// Gives up on a start the phone never answered with a run.
    public mutating func tick(now: Date) {
        if startingId != nil, let at = startRequestedAt, now.timeIntervalSince(at) > Self.startTimeout {
            startingId = nil
            startFailedAt = now
        }
    }

    /// Whether to show that the last start didn't reach the phone.
    public func showsStartHint(now: Date) -> Bool {
        guard let at = startFailedAt else {
            return false
        }
        return now.timeIntervalSince(at) < Self.hintDuration
    }

    public func screen(now: Date) -> WatchScreen {
        if let snapshot = snapshot, snapshot.active {
            let position = snapshot.position(at: now)
            if position.done {
                let endedAt = snapshot.endsAt ?? now
                if now.timeIntervalSince(endedAt) < Self.doneShownFor {
                    return .done(name: snapshot.name, totalMs: snapshot.totalMs)
                }
                return timers.isEmpty ? .waiting : .timers
            }
            if !snapshot.isStale(position) {
                return .run(snapshot, position)
            }
        }
        if let finished = finished, now.timeIntervalSince(finished.at) < Self.doneShownFor {
            return .done(name: finished.name, totalMs: finished.totalMs)
        }
        return timers.isEmpty ? .waiting : .timers
    }
}
