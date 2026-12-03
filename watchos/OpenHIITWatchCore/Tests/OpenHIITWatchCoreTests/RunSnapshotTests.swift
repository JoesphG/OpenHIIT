import Foundation
import XCTest

@testable import OpenHIITWatchCore

let t0 = Date(timeIntervalSince1970: 1_700_000_000)

func at(_ seconds: Double) -> Date { t0.addingTimeInterval(seconds) }

/// Work 10s, Rest 5s, Work 10s, Break 30s, Work 10s: 65s in all.
func sampleRun(paused: Bool = false, index: Int = 0, remainingMs: Int = 10000) -> RunSnapshot {
    RunSnapshot(
        runId: "run-1", active: true, name: "Sets", paused: paused, index: index,
        remainingMs: remainingMs, sentAt: t0,
        intervals: [
            WatchInterval(action: "Work", seconds: 10, interval: 1, total: 2, set: 1, totalSets: 2, kind: "Work"),
            WatchInterval(action: "Rest", seconds: 5, total: 2, set: 1, totalSets: 2, kind: "Rest"),
            WatchInterval(action: "Work", seconds: 10, interval: 2, total: 2, set: 1, totalSets: 2, kind: "Work"),
            WatchInterval(action: "Rest between sets", seconds: 30, total: 2, set: 2, totalSets: 2, kind: "Break"),
            WatchInterval(action: "Work", seconds: 10, interval: 1, total: 2, set: 2, totalSets: 2, kind: "Work"),
        ])
}

final class RunSnapshotTests: XCTestCase {
    func testCountsDownWithinTheCurrentInterval() {
        let p = sampleRun().position(at: at(3))
        XCTAssertEqual(p.index, 0)
        XCTAssertEqual(p.remainingSeconds, 7)
        XCTAssertEqual(p.elapsedTotalMs, 3000)
        XCTAssertEqual(p.totalMs, 65000)
    }

    func testMovesOnToLaterIntervalsWithoutANewSnapshot() {
        let p = sampleRun().position(at: at(19))
        XCTAssertEqual(p.index, 2)
        XCTAssertEqual(p.remainingSeconds, 6)
        XCTAssertFalse(p.done)
    }

    func testHoldsStillWhilePaused() {
        let p = sampleRun(paused: true, remainingMs: 4000).position(at: at(30))
        XCTAssertEqual(p.index, 0)
        XCTAssertEqual(p.remainingSeconds, 4)
    }

    func testFinishesAfterTheLastInterval() {
        let run = sampleRun()
        let p = run.position(at: at(70))
        XCTAssertTrue(p.done)
        XCTAssertEqual(p.elapsedTotalMs, p.totalMs)
        XCTAssertEqual(run.endsAt, at(65))
        XCTAssertNil(sampleRun(paused: true).endsAt)
    }

    func testFreezesAtTheCurrentPositionWhenPausedOnTheWatch() {
        let run = sampleRun()
        let paused = run.paused(at: run.position(at: at(12)), now: at(12))
        let later = paused.position(at: at(40))
        XCTAssertEqual(later.index, 1)
        XCTAssertEqual(later.remainingSeconds, 3)
    }

    func testTreatsARunAsLostWhenThePhoneGoesQuiet() {
        let run = sampleRun()
        XCTAssertFalse(run.isStale(run.position(at: at(12))), "one interval ahead is normal")
        XCTAssertTrue(run.isStale(run.position(at: at(16))), "two intervals ahead")
        let paused = sampleRun(paused: true)
        XCTAssertFalse(paused.isStale(paused.position(at: at(100))))
    }

    func testLabelsIntervalsAndSets() {
        let s = sampleRun()
        XCTAssertEqual(s.intervals[0].intervalLabel, "1 of 2")
        XCTAssertEqual(s.intervals[0].setLabel, "Set 1/2")
        XCTAssertEqual(s.intervals[1].intervalLabel, "")
        XCTAssertEqual(s.intervals[3].setLabel, "Next: Set 2/2")
        XCTAssertTrue(s.intervals[3].isRest)
        XCTAssertFalse(s.intervals[0].isRest)
    }

    func testParsesPublishedJSONAndIgnoresBadData() {
        XCTAssertNil(RunSnapshot.parse(nil))
        XCTAssertNil(RunSnapshot.parse("not json"))
        let s = RunSnapshot.parse(
            #"{"runId":"r","active":true,"name":"T","paused":false,"index":0,"remainingMs":5000,"#
                + #""sentAt":1700000000000,"intervals":[{"action":"Work","seconds":5,"kind":"Work","#
                + #""startSound":"beep"}]}"#)
        XCTAssertEqual(s?.intervals.single?.action, "Work")
        XCTAssertEqual(s?.sentAt, t0)
        XCTAssertEqual(s?.intervals.first?.totalSets, 1, "missing fields get defaults")
    }

    func testFormatsClocks() {
        XCTAssertEqual(formatClock(446_000), "7:26")
        XCTAssertEqual(formatClock(3_725_000), "1:02:05")
        XCTAssertEqual(formatClock(0), "0:00")
        XCTAssertEqual(formatCountdown(42), "42")
        XCTAssertEqual(formatCountdown(90), "1:30")
    }
}

extension Array {
    var single: Element? { count == 1 ? first : nil }
}
