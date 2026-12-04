import Foundation

/// Stands in for the phone app when there's no iPhone, e.g. in the watch
/// simulator: it answers the watch's commands and publishes the same JSON
/// as the real phone (lib/features/run_timer/wear_sync.dart), so the watch
/// runs exactly as it would against a phone.
public final class FakePhone {
    public static let sampleTimers = [
        TimerSummary(
            id: "sample-tabata", name: "Tabata", color: 0xFF4CAF50, totalTime: 240,
            activeIntervals: 8, sets: 1, workTime: 20, restTime: 10),
        TimerSummary(
            id: "sample-sets", name: "Upper body sets", color: 0xFF2196F3, totalTime: 700,
            activeIntervals: 3, sets: 4, workTime: 40, restTime: 15),
        TimerSummary(
            id: "sample-long", name: "Long run intervals", color: 0xFFFF9800, totalTime: 1750,
            activeIntervals: 6, sets: 1, workTime: 240, restTime: 60),
    ]

    /// Get Ready before the first interval and the rest between sets, as the
    /// phone's defaults.
    static let getReadySeconds = 10
    static let breakSeconds = 30

    public let timers: [TimerSummary]

    /// Called with (path, json) for everything the phone would publish.
    public var onPublish: ((String, String) -> Void)?

    private let now: () -> Date
    private var run: RunSnapshot?
    private var runCount = 0

    public init(timers: [TimerSummary] = FakePhone.sampleTimers, now: @escaping () -> Date = Date.init) {
        self.timers = timers
        self.now = now
    }

    /// Publishes the timer list and that nothing is running, as the phone
    /// does when its app starts.
    public func connect() {
        publishTimers()
        publish(RunSnapshot(
            runId: "none", active: false, name: "", paused: false, index: 0,
            remainingMs: 0, sentAt: now(), intervals: []))
    }

    /// Handles a command from the watch. Returns whether it was taken, as
    /// the phone acknowledges a start.
    @discardableResult
    public func handle(_ command: String) -> Bool {
        if command.hasPrefix("start:") {
            return start(String(command.dropFirst("start:".count)))
        }
        guard var run = run, run.active else {
            return false
        }
        let position = run.position(at: now())
        switch command {
        case "pause":
            run = run.paused(at: position, now: now())
        case "resume":
            run.paused = false
            run.sentAt = now()
        case "next":
            if position.index >= run.intervals.count - 1 {
                run.active = false
            } else {
                run = moved(run, to: position.index + 1)
            }
        case "previous":
            run = moved(run, to: max(position.index - 1, 0))
        case "stop":
            run.active = false
        default:
            return false
        }
        self.run = run
        publish(run)
        return true
    }

    /// Publishes the run when it moves to a new interval and when it ends,
    /// as the phone does; the watch counts down on its own in between.
    public func tick() {
        guard var run = run, run.active else {
            return
        }
        let position = run.position(at: now())
        if position.done {
            run.active = false
        } else if position.index != run.index {
            run.index = position.index
            run.remainingMs = position.remainingMs
            run.sentAt = now()
        } else {
            return
        }
        self.run = run
        publish(run)
    }

    private func start(_ timerId: String) -> Bool {
        if let run = run, run.active {
            return false
        }
        guard let timer = timers.first(where: { $0.id == timerId }) else {
            return false
        }
        let intervals = FakePhone.intervals(for: timer)
        runCount += 1
        let run = RunSnapshot(
            runId: "fake-\(runCount)", active: true, name: timer.name, paused: false,
            index: 0, remainingMs: (intervals.first?.seconds ?? 0) * 1000, sentAt: now(),
            intervals: intervals)
        self.run = run
        publish(run)
        return true
    }

    private func moved(_ run: RunSnapshot, to index: Int) -> RunSnapshot {
        var copy = run
        copy.index = index
        copy.remainingMs = run.intervals[index].seconds * 1000
        copy.sentAt = now()
        return copy
    }

    /// Builds a timer's intervals the way the phone does: Get Ready, then
    /// each set's work and rest, with a rest between sets.
    static func intervals(for timer: TimerSummary) -> [WatchInterval] {
        let sets = max(timer.sets, 1)
        let active = max(timer.activeIntervals, 1)
        var intervals = [
            WatchInterval(
                action: "Get Ready", seconds: getReadySeconds, total: active,
                set: 1, totalSets: sets, kind: "Get Ready"),
        ]
        for set in 1...sets {
            for number in 1...active {
                intervals.append(WatchInterval(
                    action: "Work", seconds: timer.workTime, interval: number, total: active,
                    set: set, totalSets: sets, kind: "Work"))
                if number < active {
                    intervals.append(WatchInterval(
                        action: "Rest", seconds: timer.restTime, total: active,
                        set: set, totalSets: sets, kind: "Rest"))
                } else if set < sets {
                    intervals.append(WatchInterval(
                        action: "Rest between sets", seconds: breakSeconds, total: active,
                        set: set + 1, totalSets: sets, kind: "Break"))
                }
            }
        }
        return intervals
    }

    private func publishTimers() {
        let list: [[String: Any]] = timers.map {
            [
                "id": $0.id, "name": $0.name, "color": $0.color, "totalTime": $0.totalTime,
                "activeIntervals": $0.activeIntervals, "sets": $0.sets,
                "workTime": $0.workTime, "restTime": $0.restTime,
            ]
        }
        send(WatchProtocol.timersPath, ["timers": list])
    }

    private func publish(_ run: RunSnapshot) {
        send(WatchProtocol.runPath, [
            "runId": run.runId, "active": run.active, "name": run.name, "paused": run.paused,
            "index": run.index, "remainingMs": run.remainingMs,
            "sentAt": Int((run.sentAt.timeIntervalSince1970 * 1000).rounded()),
            "intervals": run.intervals.map {
                [
                    "action": $0.action, "seconds": $0.seconds, "interval": $0.interval,
                    "total": $0.total, "set": $0.set, "totalSets": $0.totalSets,
                    "kind": $0.kind,
                ] as [String: Any]
            },
        ])
    }

    private func send(_ path: String, _ object: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let json = String(data: data, encoding: .utf8)
        else {
            return
        }
        onPublish?(path, json)
    }
}
