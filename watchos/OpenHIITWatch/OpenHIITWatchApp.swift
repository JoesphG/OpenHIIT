import Foundation
import OpenHIITWatchCore
import SwiftUI

/// OpenHIIT for Apple Watch: mirrors the timer running on the iPhone app and
/// starts its timers from the watch.
///
/// Launch arguments, for trying it without an iPhone (see watchos/README.md):
/// - `-fakePhone`: a pretend phone inside the app, with sample timers.
/// - `-demo <scene>`: a frozen scene for screenshots, one of `Demo.scenes`.
@main
struct OpenHIITWatchApp: App {
    @StateObject private var store: WatchStore

    init() {
        let arguments = ProcessInfo.processInfo.arguments
        let clock = WatchClock()
        let store: WatchStore
        if let index = arguments.firstIndex(of: "-demo"), index + 1 < arguments.count {
            store = Demo.store(scene: arguments[index + 1], clock: clock)
        } else if arguments.contains("-fakePhone") {
            store = WatchStore(phone: SimulatedPhone(clock: clock), clock: clock)
            store.connect()
        } else {
            store = WatchStore(phone: WatchConnectivityPhone(), clock: clock)
            store.connect()
        }
        _store = StateObject(wrappedValue: store)
    }

    var body: some Scene {
        WindowGroup {
            ContentView(store: store)
        }
    }
}

/// Frozen scenes on a pretend phone, for screenshots.
enum Demo {
    static let scenes = ["waiting", "timers", "starting", "hint", "run", "paused", "rest", "break", "done"]

    static func store(scene: String, clock: WatchClock) -> WatchStore {
        let start = Date()
        clock.frozenAt = start
        let simulated = SimulatedPhone(clock: clock)
        let phone = simulated.phone
        let store = WatchStore(phone: simulated, clock: clock)
        if scene == "waiting" {
            return store
        }
        phone.connect()
        let timers = FakePhone.sampleTimers

        // "Upper body sets": Get Ready 10s, then Work 40s / Rest 15s, three
        // per set, with 30s between sets.
        func runSets(at seconds: TimeInterval) {
            phone.handle("start:\(timers[1].id)")
            store.freeze(at: start.addingTimeInterval(seconds))
            // The phone publishes the interval it's on.
            phone.tick()
        }

        switch scene {
        case "starting":
            store.requestStartWithoutSending(timers[1])
        case "hint":
            store.requestStartWithoutSending(timers[0])
            store.freeze(at: start.addingTimeInterval(WatchState.startTimeout + 1))
        case "run":
            runSets(at: 72)  // Work, 2 of 3, set 1.
        case "paused":
            runSets(at: 72)
            store.pauseLocally()
            phone.handle("pause")
        case "rest":
            runSets(at: 55)
        case "break":
            runSets(at: 170)  // Rest between sets, before set 2.
        case "done":
            phone.handle("start:\(timers[0].id)")
            store.freeze(at: start.addingTimeInterval(241))
            phone.tick()
        default:
            break
        }
        return store
    }
}
