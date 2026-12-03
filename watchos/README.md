# OpenHIIT for Apple Watch

A native SwiftUI watchOS app (Flutter can't target watchOS) that mirrors the
timer running on the iPhone app and starts its timers from the watch, like the
Wear OS app in `wear/`.

- `OpenHIITWatchCore/`: the model, as a Swift package with unit tests: run
  snapshots and the local countdown, the timer list, screen state, haptic cues,
  and `FakePhone`, a pretend phone for testing without an iPhone.
- `OpenHIITWatch/`: the SwiftUI app and its WatchConnectivity link.
- `project.yml`: XcodeGen spec for the Xcode project (not checked in).
- The iPhone side is `WatchLink` in `ios/Runner/AppDelegate.swift`. It serves
  the same `openhiit/wear` channel as Wear OS's `MainActivity.kt`, so the Dart
  code (`lib/features/run_timer/wear_sync.dart`) is shared.

## How the watch and phone talk

| What | How |
| --- | --- |
| Run snapshot, timer list | Phone → watch: WatchConnectivity application context (latest of each), plus an immediate message for run updates while the watch is reachable. Same JSON as Wear OS. |
| Commands (`start:<id>`, `pause`, `resume`, `next`, `previous`, `stop`) | Watch → phone: `sendMessage`. This wakes the iPhone app if it isn't running, and the phone replies with an ack. |
| Countdown | The watch counts down locally from the last snapshot; its clock is set from the iPhone's, so no clock sync is needed. |

## Trying it without an Apple Watch

You need a Mac with Xcode 16 or later to run the simulator. Everything also runs
on GitHub Actions (`.github/workflows/watchos.yaml`): unit tests, a simulator
build, and a screenshot of every screen, uploaded as the `watch-screenshots`
artifact on each run.

On a Mac:

```sh
brew install xcodegen
xcodegen generate --spec watchos/project.yml
open watchos/OpenHIITWatch.xcodeproj
swift test --package-path watchos/OpenHIITWatchCore   # unit tests
```

Run the `OpenHIITWatch` scheme on an Apple Watch simulator. Launch arguments
(Product → Scheme → Edit Scheme → Arguments):

- `-fakePhone`: a pretend phone inside the app with three sample timers. Tap
  one to start it, then pause, skip and end it as you would with the iPhone.
  The countdown runs in real time.
- `-demo <scene>`: a frozen screen for screenshots. Scenes are `waiting`, `timers`,
  `starting`, `hint`, `run`, `paused`, `rest`, `break` and `done`.

With neither, it talks to the paired iPhone simulator running the Flutter app
(`flutter run` on an iPhone simulator paired with the watch simulator).

## Not done yet

- Embedding in the iPhone app for release: add the watch target to
  `ios/Runner.xcodeproj` with an "Embed Watch Content" phase, plus signing.
  Until then it installs on its own, which is enough for the simulator.
- Opening the watch app when the phone starts a run. This needs HealthKit's
  `startWatchApp` and a workout session on the watch.
- Heart rate and haptics while the wrist is down. Both need an `HKWorkoutSession`.
  Today the countdown stays right when the screen wakes, but cues only play while
  the app is on screen.
- Starting from the watch while the iPhone app is closed is untested on a real
  iPhone. The message wakes the app, but iOS may suspend it again before the
  run's audio starts.
