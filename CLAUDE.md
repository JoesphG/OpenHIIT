# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

OpenHIIT is a Flutter interval timer app, with companion watch apps on this fork. Format changed files with `dart format`, and give UI features at least one integration test that asserts on text or semantics.

## Commands

```sh
flutter pub get
flutter analyze                 # CI fails only on "error •"; existing info-level lints are expected
flutter test test               # host unit/widget tests, no device needed; needs clang++ on Linux
flutter test test/wear_sync_test.dart --plain-name 'should share the timer list only when it changes'
flutter build apk --release     # needs JDK 17, and android/key.properties for signing
```

Integration tests need a device or emulator. Run one file the way CI does (this also writes `screenshots/`):

```sh
flutter build apk --debug --target integration_test/simple_test.dart
adb install build/app/outputs/flutter-apk/app-debug.apk
adb shell appops set com.codepup.workout_timer SCHEDULE_EXACT_ALARM allow
flutter drive --no-pub --driver=integration_test/driver.dart \
  --use-application-binary=build/app/outputs/flutter-apk/app-debug.apk
```

Each integration test file is a separate entry in the matrix in `.github/workflows/integration_tests.yaml`; a new file has to be added there to run in CI.

`flutter pub get` can rewrite `pubspec.lock`, `analysis_options.yaml` and the generated plugin registrants under `linux/`, `macos/` and `windows/`. Leave those out of unrelated commits.

## Branches

The remotes are `origin` (the fork) and `upstream` (a-mabe/OpenHIIT). The watch code differs by branch, so check which one you are on:

- **`main`** (fork): `wear/` is a native Kotlin/Compose Gradle project (`cd wear && ./gradlew testDebugUnitTest assembleRelease`). Wear OS support in the phone app is opt-in with `openhiit.wear=true` in `android/local.properties`. `protocol/` holds JSON fixtures that both the phone and watch tests check. There is no Apple Watch app.
- **`feat/apple-watch`**: an ancestor of fork `main` that still has the SwiftUI app in `watchos/`, plus an older Flutter version of `wear/` (`cd wear && flutter test`). Merging `main` into it deletes `watchos/`; revert `cb5931b` afterwards to bring it back.
- Upstream has no watch code. Fork `main` is ahead of it, so start upstream PR branches from `upstream/main`.

## Architecture

**Timers and intervals.** A `TimerType` (with its `TimerTimeSettings` and `TimerSoundSettings`) is the source of truth. `generateIntervalsFromTimer` in `lib/core/utils/interval_calculation.dart` expands it into the flat `IntervalType` list that actually runs, and is called again each time a run starts. Rows are also saved to `IntervalTable`, but running a timer doesn't read them back.

Intervals are identified by their name: "Get Ready", "Warmup", "Rest", "Break" and "Cooldown" are special, and anything else is a work interval (possibly a user's exercise name). That list is repeated in `interval_calculation.dart`, `run_timer/widgets/functions/functions.dart`, `run_timer/widgets/models/timer_list_tile_model.dart` and the background color switch in `run_timer/workout.dart`, so change them together. `restarts` counts extra sets: total sets = `restarts + 1`. The UI on `main` says "Sets" and "Rest between sets" where the code says `restarts` and `break`.

**State.** Providers are wired up in `lib/main.dart`. `TimerProvider` owns the saved list and writes through the repositories in `lib/core/db/repositories`; `TimerCreationProvider` holds the draft being edited. `navigatorKey` and `scaffoldMessengerKey` in `lib/shared/globals.dart` are for code without a `BuildContext`.

**Two kinds of migration.** Schema changes go in `lib/core/db/migrations`: bump `databaseVersion` in `database.dart`, register the migration in `migration_index.dart`, and update the create query in `tables.dart` for new installs. Data fixes go in `lib/core/providers/timer_provider/migrations`; they run from `TimerProvider.loadTimers()`, and the later ones are guarded by a SharedPreferences flag. On Linux and Windows the database is in memory, so nothing persists there.

**Running a timer.** `RunTimer` (`lib/features/run_timer/workout.dart`) wraps the `Countdown` widget from `background_hiit_timer`, a separate package that does the timing and audio in a background service. Changes to timing or sound playback usually belong in that package.

**Watch link.** `lib/features/run_timer/wear_sync.dart` talks to native code over the `openhiit/wear` method channel (`MainActivity.kt` on Android; `WatchLink` in `ios/Runner/AppDelegate.swift` on the Apple Watch branch).

- The phone owns the run. It publishes a JSON snapshot when the interval, pause or end state changes, and once shortly before each interval ends. The watch counts down locally and sends back commands (`pause`, `next`, `start:<id>`, ...).
- Snapshots follow the background service's `update` stream, not widget builds, because Flutter draws no frames while the phone is locked. For the same reason, watch-initiated navigation calls `scheduleWarmUpFrame()`.
- Watch cue times must match `background_hiit_timer`: countdown beeps at 3.5, 2.5 and 1.5s left, and the start sound at 0.7s.
- The Wear OS app must share the phone app's application ID and signing key, or the two can't connect.
- After an intended change to the messages, regenerate the fixtures with `UPDATE_PROTOCOL_FIXTURES=1 flutter test test/protocol_fixtures_test.dart` and update the watch parsers and tests. `protocol/README.md` describes the messages.

See `wear/README.md` (and `watchos/README.md` on `feat/apple-watch`) for building and trying the watch apps.

## Tests and releases

- Integration tests find widgets by `Key` strings (`'new-timer'`, `'work-time'`, `'start-save-button'`), so renaming a key breaks them. `docs/tests/test-coverage.md` lists what is automated and what is manual QA.
- Releases run from tags on a `release/X.Y.Z` branch: `X.Y.Z-beta` builds the artifacts, and `X.Y.Z` promotes the same ones without rebuilding. The version comes from `pubspec.yaml`. See `docs/releases.md`.
