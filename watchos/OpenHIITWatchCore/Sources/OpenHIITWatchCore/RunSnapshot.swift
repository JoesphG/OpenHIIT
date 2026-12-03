import Foundation

/// Paths and keys shared with the phone app (lib/features/run_timer/wear_sync.dart
/// and ios/Runner/AppDelegate.swift).
public enum WatchProtocol {
    /// The phone's current run snapshot, as JSON.
    public static let runPath = "/openhiit/run"
    /// The phone's saved timers, as JSON, for starting one from the watch.
    public static let timersPath = "/openhiit/timers"
    /// Message key for a command sent from the watch to the phone.
    public static let commandKey = "command"
    /// Reply key the phone sets when its app took the command.
    public static let ackKey = "ack"
}

/// One interval of a run, with labels precomputed by the phone.
public struct WatchInterval: Equatable, Decodable {
    public var action: String
    public var seconds: Int
    /// Position among the active intervals in a set, or 0 for rests.
    public var interval: Int
    public var total: Int
    public var set: Int
    public var totalSets: Int
    /// The phone's interval name ("Rest", "Break", "Warmup", ...), for colour.
    public var kind: String

    public init(
        action: String, seconds: Int, interval: Int = 0, total: Int = 0,
        set: Int = 1, totalSets: Int = 1, kind: String
    ) {
        self.action = action
        self.seconds = seconds
        self.interval = interval
        self.total = total
        self.set = set
        self.totalSets = totalSets
        self.kind = kind
    }

    enum CodingKeys: String, CodingKey {
        case action, seconds, interval, total, set, totalSets, kind
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        action = try c.decodeIfPresent(String.self, forKey: .action) ?? ""
        seconds = try c.decodeIfPresent(Int.self, forKey: .seconds) ?? 0
        interval = try c.decodeIfPresent(Int.self, forKey: .interval) ?? 0
        total = try c.decodeIfPresent(Int.self, forKey: .total) ?? 0
        set = try c.decodeIfPresent(Int.self, forKey: .set) ?? 1
        totalSets = try c.decodeIfPresent(Int.self, forKey: .totalSets) ?? 1
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? ""
    }

    public var isRestBetweenSets: Bool { action == "Rest between sets" }

    /// Whether this is a rest of any kind, rather than an exercise.
    public var isRest: Bool {
        ["get ready", "warmup", "rest", "cooldown", "break"].contains(kind.lowercased())
    }

    /// "2 of 3", or empty for rests.
    public var intervalLabel: String { interval > 0 ? "\(interval) of \(total)" : "" }

    /// "Set 2/4", "Next: Set 3/4" on the rest between sets, or empty for one set.
    public var setLabel: String {
        if totalSets <= 1 {
            return ""
        }
        return isRestBetweenSets ? "Next: Set \(set)/\(totalSets)" : "Set \(set)/\(totalSets)"
    }
}

/// Where a run is at a given moment.
public struct RunPosition: Equatable {
    public var index: Int
    public var remainingMs: Int
    public var elapsedTotalMs: Int
    public var totalMs: Int
    public var done: Bool

    /// Whole seconds left in the interval, rounded to the nearest second
    /// like the phone's display so the two show the same number.
    public var remainingSeconds: Int { Int((Double(remainingMs) / 1000).rounded()) }
}

/// A run published by the phone: the intervals plus where it was when sent.
///
/// The watch counts down locally from `sentAt`, so the phone only needs to
/// publish when the interval or pause state changes.
public struct RunSnapshot: Equatable, Decodable {
    public var runId: String
    public var active: Bool
    public var name: String
    public var paused: Bool
    public var index: Int
    public var remainingMs: Int
    public var sentAt: Date
    public var intervals: [WatchInterval]

    public init(
        runId: String, active: Bool, name: String, paused: Bool, index: Int,
        remainingMs: Int, sentAt: Date, intervals: [WatchInterval]
    ) {
        self.runId = runId
        self.active = active
        self.name = name
        self.paused = paused
        self.index = index
        self.remainingMs = remainingMs
        self.sentAt = sentAt
        self.intervals = intervals
    }

    enum CodingKeys: String, CodingKey {
        case runId, active, name, paused, index, remainingMs, sentAt, intervals
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        runId = try c.decodeIfPresent(String.self, forKey: .runId) ?? ""
        active = try c.decodeIfPresent(Bool.self, forKey: .active) ?? false
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        paused = try c.decodeIfPresent(Bool.self, forKey: .paused) ?? false
        index = try c.decodeIfPresent(Int.self, forKey: .index) ?? 0
        remainingMs = try c.decodeIfPresent(Int.self, forKey: .remainingMs) ?? 0
        let sentAtMs = try c.decodeIfPresent(Int.self, forKey: .sentAt) ?? 0
        sentAt = Date(timeIntervalSince1970: Double(sentAtMs) / 1000)
        intervals = try c.decodeIfPresent([WatchInterval].self, forKey: .intervals) ?? []
    }

    /// Parses a published snapshot, returning nil for missing or bad data.
    public static func parse(_ json: String?) -> RunSnapshot? {
        guard let data = json?.data(using: .utf8), !data.isEmpty else {
            return nil
        }
        return try? JSONDecoder().decode(RunSnapshot.self, from: data)
    }

    /// A copy frozen at `position`, used to pause immediately on the watch
    /// before the phone confirms.
    public func paused(at position: RunPosition, now: Date) -> RunSnapshot {
        var copy = self
        copy.paused = true
        copy.index = position.index
        copy.remainingMs = position.remainingMs
        copy.sentAt = now
        return copy
    }

    /// Whether the phone has gone quiet. It publishes on every interval
    /// change, so if the local countdown gets two intervals ahead of the last
    /// snapshot, the phone app has most likely closed mid-run.
    public func isStale(_ position: RunPosition) -> Bool {
        !paused && !position.done && position.index >= index + 2
    }

    public var totalMs: Int { intervals.reduce(0) { $0 + $1.seconds * 1000 } }

    /// When the run will finish if left running, or nil while paused.
    public var endsAt: Date? {
        if paused || !active || index >= intervals.count {
            return nil
        }
        let later = intervals.dropFirst(index + 1).reduce(0) { $0 + $1.seconds * 1000 }
        return sentAt.addingTimeInterval(Double(remainingMs + later) / 1000)
    }

    /// Works out the current interval and time left at `now`.
    public func position(at now: Date) -> RunPosition {
        let totalMs = self.totalMs
        if !active || intervals.isEmpty || index >= intervals.count {
            return RunPosition(
                index: intervals.isEmpty ? 0 : intervals.count - 1,
                remainingMs: 0, elapsedTotalMs: totalMs, totalMs: totalMs, done: true)
        }

        var current = max(index, 0)
        var remaining = remainingMs
        if !paused {
            let elapsed = Int((now.timeIntervalSince(sentAt) * 1000).rounded())
            remaining -= max(elapsed, 0)
            while remaining <= 0 && current < intervals.count - 1 {
                current += 1
                remaining += intervals[current].seconds * 1000
            }
        }

        let done = remaining <= 0
        if done {
            remaining = 0
        }
        let later = intervals.dropFirst(current + 1).reduce(0) { $0 + $1.seconds * 1000 }
        let elapsedTotal = min(max(totalMs - remaining - later, 0), totalMs)
        return RunPosition(
            index: current, remainingMs: remaining, elapsedTotalMs: elapsedTotal,
            totalMs: totalMs, done: done)
    }
}

/// Formats milliseconds as m:ss, or h:mm:ss when an hour or longer.
public func formatClock(_ ms: Int) -> String {
    let totalSeconds = Int((Double(ms) / 1000).rounded(.up))
    let hours = totalSeconds / 3600
    let minutes = (totalSeconds % 3600) / 60
    let seconds = totalSeconds % 60
    if hours > 0 {
        return String(format: "%d:%02d:%02d", hours, minutes, seconds)
    }
    return String(format: "%d:%02d", minutes, seconds)
}

/// The big countdown: plain seconds under a minute, m:ss above.
public func formatCountdown(_ seconds: Int) -> String {
    seconds < 60 ? "\(seconds)" : formatClock(seconds * 1000)
}
