# OpenHIIT for Wear OS

A companion watch app that mirrors timers running on the phone app. Start a
timer on the phone and the watch shows the current interval, set, countdown,
overall elapsed / total time and live heart rate, and buzzes on each interval
change. The watch's pause, previous and next buttons control the phone.

## How it works

A native Kotlin app with Compose for Wear OS, in `app/src/main/kotlin`:

- The phone stays the source of truth. `lib/features/run_timer/wear_sync.dart`
  publishes a snapshot (intervals, labels, current interval, time remaining)
  as a Wearable Data Layer item whenever the interval or pause state changes.
  The messages are described in [`protocol/README.md`](../protocol/README.md).
- The watch counts down locally from the latest snapshot
  (`model/RunSnapshot.kt`), so nothing is sent on every tick. `model/` is plain
  Kotlin, and `model/WatchState.kt` decides what's on screen.
- `PhoneLink.kt` talks to the phone; `MainActivity.kt` and `WatchApp.kt` are
  the screens. Watch buttons send messages back to the phone, which applies
  them to the real timer and publishes a fresh snapshot.
- While a run is active, `RunAlertService` plays the cues in time with the
  phone, and `OngoingRun` keeps an Ongoing Activity up, so the OpenHIIT icon
  sits on the watch face and in recents to get back into the run. Both run
  while the app is closed, started by `RunListenerService`.
- When nothing is running, the watch lists the phone's timers. Tapping one
  starts it on the phone, opening the phone app first if it isn't running.
- Heart rate comes from Wear OS Health Services and is only measured while
  the app is on screen.

The Data Layer only connects apps with the **same application ID and signing
key**, so this app uses `com.codepup.workout_timer` and signs release builds
with `../android/key.properties`, like the phone app. It needs Google Play
Services on both devices.

The phone app leaves out Wear OS support, and with it Google Play Services,
unless it's turned on. Add `openhiit.wear=true` to `android/local.properties`,
or build with `flutter build apk --release --android-project-arg=openhiit.wear=true`.
The build prints `OpenHIIT Wear OS support: on` when it's included.

## Build and test

Needs JDK 17 and the Android SDK (set `sdk.dir` in `local.properties`, or
`ANDROID_HOME`). Open the `wear/` folder in Android Studio, or:

```sh
cd wear
./gradlew testDebugUnitTest   # tests against protocol/fixtures
./gradlew assembleRelease     # app/build/outputs/apk/release/app-release.apk
```

The unit tests read the phone's real messages from `protocol/fixtures`, so
they fail if the phone's side changes; see `protocol/README.md`. Previews of
each screen are in `WatchApp.kt`.

Requires Wear OS 3 or later (API 30+).

### Without a phone

Debug builds can show the phone's messages from `protocol/fixtures` instead,
on a watch or the Wear OS emulator:

```sh
./gradlew installDebug
./demo.sh timers       # the timer list
./demo.sh run 12       # the two-set run, 12s after the phone sent it
./demo.sh paused       # the same run, paused
```

## Sideload onto a Pixel Watch

1. On the watch: Settings > System > About > Versions, tap **Build number**
   seven times. Then in Settings > Developer options turn on **ADB debugging**
   and **Wireless debugging**. Keep the watch on the same Wi-Fi as the computer.
2. Wireless debugging > **Pair new device** shows an IP, port and code:

   ```sh
   adb pair <ip>:<pairing-port>     # enter the code
   adb connect <ip>:<debug-port>    # port shown on the Wireless debugging screen
   adb install app/build/outputs/apk/release/app-release.apk
   ```

3. Open OpenHIIT on the watch once and allow the heart rate and notification
   permissions.

On WSL2, `adb` often can't reach devices on the local network. Either run the
Windows `adb.exe` from Android platform-tools, or enable mirrored networking
by adding `networkingMode=mirrored` under `[wsl2]` in `%UserProfile%\.wslconfig`.
