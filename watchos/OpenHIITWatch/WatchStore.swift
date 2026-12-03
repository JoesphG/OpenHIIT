import Foundation
import OpenHIITWatchCore
import WatchKit

/// Holds the watch's state for the views, ticks the countdown and plays the
/// run's haptics. Everything here runs on the main thread.
final class WatchStore: ObservableObject {
    @Published private(set) var state = WatchState()
    @Published private(set) var now: Date

    let clock: WatchClock
    private let phone: PhoneConnection
    private var cues = CueTracker()
    private var ticker: Timer?

    init(phone: PhoneConnection, clock: WatchClock) {
        self.phone = phone
        self.clock = clock
        now = clock.now()
        phone.onPublish = { [weak self] path, json in
            self?.receive(path: path, json: json)
        }
    }

    var screen: WatchScreen { state.screen(now: now) }

    func connect() {
        phone.connect()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    func receive(path: String, json: String?) {
        state.receive(path: path, json: json, now: clock.now())
        tick()
    }

    func start(_ timer: TimerSummary) {
        guard state.requestStart(timer, now: clock.now()) else {
            return
        }
        WKInterfaceDevice.current().play(.click)
        phone.send("start:\(timer.id)") { acknowledged in
            if !acknowledged {
                NSLog("OpenHIIT: the phone didn't take the start; waiting for its run")
            }
        }
    }

    func togglePause() {
        guard case let .run(snapshot, _) = screen else {
            return
        }
        if snapshot.paused {
            send("resume")
        } else {
            // Freeze straight away; the phone's next snapshot confirms it.
            state.pause(now: clock.now())
            send("pause")
        }
    }

    func next() { send("next") }

    func previous() { send("previous") }

    /// Ends the run on the phone, as its back button does.
    func stop() {
        state.stop()
        WKInterfaceDevice.current().play(.click)
        send("stop")
    }

    func showsStartHint() -> Bool { state.showsStartHint(now: now) }

    /// For screenshot demos: moves the frozen clock and catches up.
    func freeze(at date: Date) {
        clock.frozenAt = date
        tick()
    }

    func requestStartWithoutSending(_ timer: TimerSummary) {
        _ = state.requestStart(timer, now: clock.now())
    }

    func pauseLocally() { state.pause(now: clock.now()) }

    private func send(_ command: String) {
        phone.send(command) { _ in }
    }

    private func tick() {
        now = clock.now()
        state.tick(now: now)
        for cue in cues.cues(for: screen) {
            play(cue)
        }
    }

    private func play(_ cue: Cue) {
        let device = WKInterfaceDevice.current()
        switch cue {
        case .countdown:
            device.play(.click)
        case let .intervalStarts(rest):
            device.play(rest ? .stop : .start)
        case .finished:
            device.play(.success)
        }
    }
}
