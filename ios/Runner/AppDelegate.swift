import UIKit
import Flutter
import WatchConnectivity

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let watchLink = WatchLink()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UIApplication.shared.beginReceivingRemoteControlEvents()
    // Early, so a message that woke the app from the watch is received.
    watchLink.activate()

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "WatchLink") {
      watchLink.attach(messenger: registrar.messenger())
    }
  }
}

/// Bridges the run timer to the Apple Watch app (see watchos/), as
/// MainActivity.kt does for Wear OS, over the same "openhiit/wear" channel.
///
/// Dart calls publish({path, json}) to share the run snapshot or timer list.
/// Both go in the WatchConnectivity application context, which the watch
/// gets whenever it next runs, and run updates are also messaged straight
/// away while the watch is reachable. Commands from the watch arrive as
/// messages, which wake this app if it isn't running, and are passed to Dart.
final class WatchLink: NSObject, WCSessionDelegate {
  private static let runPath = "/openhiit/run"
  private static let commandKey = "command"
  private static let ackKey = "ack"

  private var channel: FlutterMethodChannel?
  // Dart has called in, so it is listening for commands.
  private var dartReady = false
  // A start from the watch that arrived before Dart was listening.
  private var launchStart: String?
  // The latest JSON for each path, sent together as the context.
  private var latest: [String: String] = [:]

  func activate() {
    guard WCSession.isSupported() else {
      return
    }
    WCSession.default.delegate = self
    WCSession.default.activate()
  }

  func attach(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "openhiit/wear", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
    self.channel = channel
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    dartReady = true
    switch call.method {
    case "publish":
      if let args = call.arguments as? [String: Any],
        let path = args["path"] as? String,
        let json = args["json"] as? String
      {
        publish(path: path, json: json)
      }
      result(nil)
    case "takeLaunchStart":
      result(launchStart)
      launchStart = nil
    case "openOnWatch", "runEnded":
      // The watch app can't be opened from here without HealthKit, and the
      // phone doesn't show over the lock screen on iOS.
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func publish(path: String, json: String) {
    latest[path] = json
    let session = WCSession.default
    guard WCSession.isSupported(), session.activationState == .activated,
      session.isPaired, session.isWatchAppInstalled
    else {
      return
    }
    do {
      try session.updateApplicationContext(latest)
    } catch {
      NSLog("OpenHIIT: couldn't update the watch: \(error.localizedDescription)")
    }
    if path == WatchLink.runPath && session.isReachable {
      session.sendMessage([path: json], replyHandler: nil, errorHandler: nil)
    }
  }

  private func receive(command: String) {
    DispatchQueue.main.async {
      NSLog("OpenHIIT: watch command '\(command)' (Dart ready: \(self.dartReady))")
      if command.hasPrefix("start:") && !self.dartReady {
        self.launchStart = String(command.dropFirst("start:".count))
      } else {
        self.channel?.invokeMethod("command", arguments: command)
      }
    }
  }

  // MARK: WCSessionDelegate

  func session(
    _ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
    error: Error?
  ) {
    DispatchQueue.main.async {
      // Send anything Dart published before the session was up.
      if let (path, json) = self.latest.first {
        self.publish(path: path, json: json)
      }
    }
  }

  func sessionDidBecomeInactive(_ session: WCSession) {}

  func sessionDidDeactivate(_ session: WCSession) {
    // The user switched watches; start talking to the new one.
    session.activate()
  }

  func session(
    _ session: WCSession, didReceiveMessage message: [String: Any],
    replyHandler: @escaping ([String: Any]) -> Void
  ) {
    if let command = message[WatchLink.commandKey] as? String {
      receive(command: command)
    }
    // Receiving it means this app is running (the message woke it if not).
    replyHandler([WatchLink.ackKey: true])
  }

  func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
    if let command = message[WatchLink.commandKey] as? String {
      receive(command: command)
    }
  }
}
