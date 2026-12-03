import Foundation
import OpenHIITWatchCore
import WatchConnectivity

/// The watch's link to the phone app.
protocol PhoneConnection: AnyObject {
    /// Called on the main thread with (path, json) for what the phone publishes.
    var onPublish: ((String, String?) -> Void)? { get set }
    func connect()
    /// Sends a command; `acknowledged` says whether the phone app took it.
    func send(_ command: String, acknowledged: @escaping (Bool) -> Void)
}

/// The paired iPhone, over WatchConnectivity (see ios/Runner/AppDelegate.swift).
///
/// The phone keeps its latest run and timer list in the application context,
/// and also messages run updates straight away while the watch is reachable.
/// Messages from the watch wake the phone app if it isn't running.
final class WatchConnectivityPhone: NSObject, PhoneConnection, WCSessionDelegate {
    var onPublish: ((String, String?) -> Void)?

    func connect() {
        guard WCSession.isSupported() else {
            return
        }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func send(_ command: String, acknowledged: @escaping (Bool) -> Void) {
        let session = WCSession.default
        guard session.activationState == .activated else {
            acknowledged(false)
            return
        }
        session.sendMessage(
            [WatchProtocol.commandKey: command],
            replyHandler: { reply in
                let ack = reply[WatchProtocol.ackKey] as? Bool ?? false
                DispatchQueue.main.async { acknowledged(ack) }
            },
            errorHandler: { error in
                NSLog("OpenHIIT: couldn't send '%@': %@", command, error.localizedDescription)
                DispatchQueue.main.async { acknowledged(false) }
            })
    }

    func session(
        _ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        deliver(session.receivedApplicationContext)
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        deliver(applicationContext)
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        deliver(message)
    }

    /// Passes on every path the phone sent, e.g. ["/openhiit/run": json].
    private func deliver(_ items: [String: Any]) {
        let published = items.compactMapValues { $0 as? String }
        guard !published.isEmpty else {
            return
        }
        DispatchQueue.main.async {
            // Timers first, so a run that starts is shown over its list.
            for path in [WatchProtocol.timersPath, WatchProtocol.runPath] {
                if let json = published[path] {
                    self.onPublish?(path, json)
                }
            }
        }
    }
}

/// A pretend phone running inside the watch app, for the simulator and
/// anyone without an iPhone to pair. Launch with `-fakePhone`.
final class SimulatedPhone: PhoneConnection {
    let phone: FakePhone
    var onPublish: ((String, String?) -> Void)?
    private var ticker: Timer?

    init(clock: WatchClock) {
        phone = FakePhone(now: { clock.now() })
        phone.onPublish = { [weak self] path, json in self?.onPublish?(path, json) }
    }

    func connect() {
        phone.connect()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.phone.tick()
        }
    }

    func send(_ command: String, acknowledged: @escaping (Bool) -> Void) {
        // A little delay, like a real round trip.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            acknowledged(self?.phone.handle(command) ?? false)
        }
    }
}

/// The time the watch counts down by. Screenshot demos freeze it.
final class WatchClock {
    var frozenAt: Date?

    func now() -> Date { frozenAt ?? Date() }
}
