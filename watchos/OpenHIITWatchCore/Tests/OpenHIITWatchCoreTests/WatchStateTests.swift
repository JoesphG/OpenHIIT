import Foundation
import XCTest

@testable import OpenHIITWatchCore

final class TimerSummaryTests: XCTestCase {
    func testParsesTheTimerList() {
        let timers = TimerSummary.parseList(
            #"{"timers":[{"id":"a","name":"20/20","color":4283215696,"totalTime":630,"#
                + #""activeIntervals":4,"sets":3,"workTime":20,"restTime":20}]}"#)
        XCTAssertEqual(timers.count, 1)
        XCTAssertEqual(timers[0].details, "3 sets · 20/20s · 11 min")
        XCTAssertEqual(timers[0].rgb.green, Double(0xAF) / 255, accuracy: 0.0001)
        XCTAssertEqual(TimerSummary.parseList("nope"), [])
        XCTAssertEqual(TimerSummary.parseList(nil), [])
    }

    func testShowsShortTimersInSeconds() {
        let timer = TimerSummary(id: "b", name: "Quick", totalTime: 45, activeIntervals: 3, workTime: 10, restTime: 5)
        XCTAssertEqual(timer.details, "10/5s · 45s")
    }
}

final class WatchStateTests: XCTestCase {
    /// A watch connected to a simulated phone, with a clock the test moves.
    final class Rig {
        var now = t0
        var state = WatchState()
        lazy var phone: FakePhone = {
            let phone = FakePhone(now: { [unowned self] in self.now })
            phone.onPublish = { [unowned self] path, json in
                self.state.receive(path: path, json: json, now: self.now)
            }
            return phone
        }()

        func start(_ id: String) {
            let timer = state.timers.first { $0.id == id }!
            if state.requestStart(timer, now: now) {
                phone.handle("start:\(id)")
            }
        }

        func advance(_ seconds: Double) {
            now = now.addingTimeInterval(seconds)
            phone.tick()
            state.tick(now: now)
        }
    }

    func testWaitsForThePhoneThenListsItsTimers() {
        let rig = Rig()
        XCTAssertEqual(rig.state.screen(now: rig.now), .waiting)
        rig.phone.connect()
        XCTAssertEqual(rig.state.screen(now: rig.now), .timers)
        XCTAssertEqual(rig.state.timers.map(\.id), FakePhone.sampleTimers.map(\.id))
    }

    func testRunsATimerStartedFromTheWatch() {
        let rig = Rig()
        rig.phone.connect()
        rig.start("sample-sets")
        XCTAssertNil(rig.state.startingId, "the phone's run clears the pending start")

        rig.advance(12)  // Get Ready 10s, then 2s into the first Work.
        guard case let .run(snapshot, position) = rig.state.screen(now: rig.now) else {
            return XCTFail("expected the run")
        }
        XCTAssertEqual(snapshot.name, "Upper body sets")
        XCTAssertEqual(snapshot.intervals[position.index].action, "Work")
        XCTAssertEqual(snapshot.intervals[position.index].setLabel, "Set 1/4")
        XCTAssertEqual(position.remainingSeconds, 38)
    }

    func testKeepsShowingALongRunAsThePhonePublishesEachInterval() {
        let rig = Rig()
        rig.phone.connect()
        rig.start("sample-sets")
        for _ in 0..<170 {
            rig.advance(1)
        }
        // 170s in: the rest between sets, many intervals after the start.
        guard case let .run(snapshot, position) = rig.state.screen(now: rig.now) else {
            return XCTFail("expected the run, not a stale one")
        }
        XCTAssertEqual(snapshot.intervals[position.index].setLabel, "Next: Set 2/4")
        XCTAssertEqual(position.remainingSeconds, 20)
    }

    func testFollowsPauseResumeAndSkipping() {
        let rig = Rig()
        rig.phone.connect()
        rig.start("sample-tabata")
        rig.advance(4)

        rig.state.pause(now: rig.now)
        rig.phone.handle("pause")
        rig.advance(30)
        guard case let .run(paused, position) = rig.state.screen(now: rig.now) else {
            return XCTFail("expected the run")
        }
        XCTAssertTrue(paused.paused)
        XCTAssertEqual(position.remainingSeconds, 6, "held at 6s of Get Ready")

        rig.phone.handle("resume")
        rig.phone.handle("next")
        guard case let .run(_, skipped) = rig.state.screen(now: rig.now) else {
            return XCTFail("expected the run")
        }
        XCTAssertEqual(skipped.index, 1)
        XCTAssertEqual(skipped.remainingSeconds, 20)
    }

    func testShowsDoneWhenARunFinishesThenTheTimers() {
        let rig = Rig()
        rig.phone.connect()
        rig.start("sample-tabata")
        rig.advance(250)  // Past the 240s timer; the phone publishes the end.
        XCTAssertEqual(rig.state.screen(now: rig.now), .done(name: "Tabata", totalMs: 240_000))
        rig.advance(WatchState.doneShownFor + 1)
        XCTAssertEqual(rig.state.screen(now: rig.now), .timers)
    }

    func testGoesBackToTheTimersWhenStoppedFromTheWatch() {
        let rig = Rig()
        rig.phone.connect()
        rig.start("sample-tabata")
        rig.advance(3)
        rig.state.stop()
        XCTAssertEqual(rig.state.screen(now: rig.now), .timers)
        rig.phone.handle("stop")
        XCTAssertEqual(rig.state.screen(now: rig.now), .timers, "stopping isn't finishing")
    }

    func testSaysSoWhenThePhoneNeverStartsTheRun() {
        let rig = Rig()
        rig.phone.connect()
        let timer = rig.state.timers[0]
        XCTAssertTrue(rig.state.requestStart(timer, now: rig.now))
        XCTAssertFalse(rig.state.requestStart(timer, now: rig.now), "one start at a time")

        rig.advance(WatchState.startTimeout + 1)
        XCTAssertNil(rig.state.startingId)
        XCTAssertTrue(rig.state.showsStartHint(now: rig.now))
        rig.advance(WatchState.hintDuration)
        XCTAssertFalse(rig.state.showsStartHint(now: rig.now))
    }

    func testBuildsSetsWithARestBetweenThem() {
        let intervals = FakePhone.intervals(for: FakePhone.sampleTimers[1])
        // Get Ready + 4 sets of (3 work + 2 rest) + 3 rests between sets.
        XCTAssertEqual(intervals.count, 1 + 4 * 5 + 3)
        XCTAssertEqual(intervals[6].action, "Rest between sets")
        XCTAssertEqual(intervals[6].setLabel, "Next: Set 2/4")
        XCTAssertEqual(intervals.last?.set, 4)
    }
}

final class CueTrackerTests: XCTestCase {
    func testCuesTheCountdownNewIntervalsAndTheFinish() {
        var tracker = CueTracker()
        let run = sampleRun()
        func cues(_ seconds: Double) -> [Cue] {
            tracker.cues(for: .run(run, run.position(at: at(seconds))))
        }

        XCTAssertEqual(cues(5), [], "nothing on first seeing a run")
        XCTAssertEqual(cues(6), [])
        XCTAssertEqual(cues(6.6), [.countdown], "3.4s left shows 3")
        XCTAssertEqual(cues(6.7), [], "once per second")
        XCTAssertEqual(cues(7.6), [.countdown])
        XCTAssertEqual(cues(8.6), [.countdown])
        XCTAssertEqual(cues(10.1), [.intervalStarts(rest: true)])
        XCTAssertEqual(cues(15.1), [.intervalStarts(rest: false)])

        XCTAssertEqual(tracker.cues(for: .done(name: "Sets", totalMs: 65000)), [.finished])
        XCTAssertEqual(tracker.cues(for: .done(name: "Sets", totalMs: 65000)), [])
    }

    func testStaysQuietWhilePaused() {
        var tracker = CueTracker()
        let paused = sampleRun(paused: true, remainingMs: 3400)
        XCTAssertEqual(tracker.cues(for: .run(paused, paused.position(at: at(0)))), [])
        let other = sampleRun(paused: true, index: 1, remainingMs: 2000)
        XCTAssertEqual(tracker.cues(for: .run(other, other.position(at: at(0)))), [])
    }
}
