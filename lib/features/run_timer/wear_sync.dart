import 'dart:async';
import 'dart:convert';

import 'package:background_hiit_timer/models/interval_type.dart';
import 'package:background_hiit_timer/models/timer_state.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter/services.dart';
import 'package:openhiit/core/logs/logs.dart';
import 'package:openhiit/core/models/timer_type.dart';
import 'package:openhiit/features/run_timer/widgets/models/timer_list_tile_model.dart';

/// App-wide link to the Wear OS app (see wear/), via MainActivity.kt.
///
/// Owns the platform channel so commands reach the right place: run controls
/// go to the active [WearSync], and `start:<timerId>` goes to [onStart].
class WearLink {
  static const _channel = MethodChannel('openhiit/wear');
  static const runPath = '/openhiit/run';
  static const timersPath = '/openhiit/timers';

  /// Starts the timer with the given id when the watch asks for it.
  ///
  /// A request that arrives before this is set, e.g. when the watch opened
  /// the app to start a timer, is passed on as soon as it is.
  static void Function(String timerId)? get onStart => _onStart;
  static set onStart(void Function(String timerId)? handler) {
    _onStart = handler;
    final pending = _pendingStart;
    if (handler != null && pending != null) {
      _pendingStart = null;
      _requestStart(pending);
    }
  }

  static void Function(String timerId)? _onStart;
  static String? _pendingStart;

  static void Function(String command)? _runCommands;
  static bool _runFinished = false;
  static String? _lastTimersJson;

  /// Whether a run is going on screen; the watch can't start a second one.
  /// A finished one doesn't count: it's closed to start the next.
  static bool get runActive => _runCommands != null && !_runFinished;

  static void init() {
    // Clear any run the watch still shows from before the app last closed,
    // e.g. after a crash or update mid-workout.
    publish(runPath, jsonEncode({'runId': 'none', 'active': false}));
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'command') {
        return;
      }
      final command = call.arguments as String;
      Log.debug("watch command: $command");
      if (command.startsWith('start:')) {
        _requestStart(command.substring('start:'.length));
      } else {
        _runCommands?.call(command);
      }
    });
    _takeLaunchStart();
  }

  static void _requestStart(String timerId) {
    if (runActive) {
      return;
    }
    // A finished run stays on screen until it's closed, which the watch
    // can't see. Close it, as its back button would.
    final finished = _runCommands;
    if (finished != null && _runFinished) {
      Log.info("closing the finished run to start $timerId from the watch");
      finished('stop');
    }
    final handler = _onStart;
    if (handler == null) {
      _pendingStart = timerId;
    } else {
      handler(timerId);
    }
  }

  /// Picks up a start request the watch made by opening the app, while it
  /// wasn't running (an openhiit://start link, see MainActivity.kt).
  static Future<void> _takeLaunchStart() async {
    try {
      final timerId = await _channel.invokeMethod<String>('takeLaunchStart');
      if (timerId != null) {
        Log.info("app opened by the watch to start timer $timerId");
        _requestStart(timerId);
      }
    } on MissingPluginException {
      // No watch support on this platform (e.g. iOS).
    } on PlatformException catch (e) {
      Log.debug("Wear takeLaunchStart failed: $e");
    }
  }

  /// Shares the timer list so the watch can offer them to start.
  static Future<void> publishTimers(List<TimerType> timers) async {
    final json = jsonEncode(timersMessage(timers));
    if (json == _lastTimersJson) {
      return;
    }
    _lastTimersJson = json;
    await publish(timersPath, json);
  }

  /// The timer list as published at [timersPath] (see protocol/README.md).
  static Map<String, dynamic> timersMessage(List<TimerType> timers) => {
        'timers': [
          for (final timer in timers)
            {
              'id': timer.id,
              'name': timer.name,
              'color': timer.color,
              'totalTime': timer.totalTime,
              'activeIntervals': timer.activeIntervals,
              'sets': timer.timeSettings.restarts + 1,
              'workTime': timer.timeSettings.workTime,
              'restTime': timer.timeSettings.restTime,
            },
        ],
      };

  /// Opens the run screen on the watch, which can't open itself.
  static Future<void> _openOnWatch() async {
    try {
      await _channel.invokeMethod('openOnWatch');
    } on MissingPluginException {
      // No watch support on this platform (e.g. iOS).
    } on PlatformException catch (e) {
      Log.debug("Wear openOnWatch failed: $e");
    }
  }

  /// Lets the phone lock screen hide the app again after a watch-started run.
  static Future<void> _runEnded() async {
    try {
      await _channel.invokeMethod('runEnded');
    } on MissingPluginException {
      // No watch support on this platform (e.g. iOS).
    } on PlatformException catch (e) {
      Log.debug("Wear runEnded failed: $e");
    }
  }

  static Future<void> publish(String path, String json) async {
    try {
      await _channel.invokeMethod('publish', {'path': path, 'json': json});
    } on MissingPluginException {
      // No watch support on this platform (e.g. iOS).
    } on PlatformException catch (e) {
      Log.debug("Wear publish failed: $e");
    }
  }
}

/// Mirrors a running timer to the watch.
///
/// The phone stays the source of truth. It publishes a snapshot whenever the
/// interval or pause state changes, or its timer drifts from the clock, and
/// the watch counts down locally from it, so nothing is sent on every tick.
class WearSync {
  WearSync({
    required this.name,
    required this.intervals,
    required this.tiles,
    this.timerUpdates,
    String? runId,
  }) : runId = runId ?? DateTime.now().microsecondsSinceEpoch.toString();

  final String runId;
  final String name;
  final List<IntervalType> intervals;

  /// Labels for every interval, in the same order as [intervals].
  final List<TimerListTileModel> tiles;

  /// The background timer's state updates; defaults to the real service.
  final Stream<Map<String, dynamic>?>? timerUpdates;

  /// How long before an interval ends to send a fresh snapshot, so the
  /// watch's countdown cues follow the phone's actual pace.
  static const resyncBefore = 5000000;

  /// How far the timer may get from where the last snapshot tells the watch
  /// it is before a fresh one is sent, in microseconds.
  ///
  /// The background timer counts down 100ms per tick rather than by the
  /// clock, so it falls behind when ticks come late, e.g. while the phone is
  /// locked or busy. The watch counts on the clock, so without this it runs
  /// ahead until the next interval.
  static const maxDrift = 300000;

  /// How long after a run starts to ignore updates that aren't at its start,
  /// which come from the last run's timer service.
  static const staleUpdatesFor = Duration(seconds: 2);

  int? _lastIndex;
  // Where the run was, in microseconds from its start, and when, as last
  // published.
  int? _publishedElapsed;
  DateTime? _publishedAt;
  bool? _lastPaused;
  bool? _lastEnded;
  int? _resyncedIndex;
  bool _stopped = false;
  StreamSubscription<Map<String, dynamic>?>? _updates;

  /// Calls [onCommand] with "pause", "resume", "next", "previous" or "stop"
  /// when the watch's buttons are pressed, and starts following the timer.
  void listen(void Function(String command) onCommand) {
    WearLink._runCommands = onCommand;
    WearLink._runFinished = false;
    // Follow the background timer's own updates rather than the run screen's
    // builds: they arrive every 100ms even while the phone is locked, so each
    // snapshot is stamped with when the timer was actually at that point.
    final updates = timerUpdates ?? FlutterBackgroundService().on('update');
    final listenedAt = DateTime.now();
    var started = false;
    _updates = updates.listen((data) {
      if (data == null) {
        return;
      }
      final state = TimerState.fromMap(data);
      // The last run's timer service can still be sending for a moment after
      // a new run starts, so wait for this run's start before following.
      if (!started) {
        final atStart = state.currentInterval == 0 && state.status != 'End';
        if (!atStart &&
            DateTime.now().difference(listenedAt) < staleUpdatesFor) {
          return;
        }
        started = true;
      }
      update(
        index: state.currentInterval,
        remainingMicroSeconds: state.currentMicroSeconds,
        paused: state.paused,
        ended: state.status == 'End',
      );
    });
  }

  /// Publishes the run when the interval, pause or end state changes, once
  /// more shortly before each interval ends, and whenever the timer drifts
  /// more than [maxDrift] from where the last snapshot said it would be.
  void update({
    required int index,
    required int remainingMicroSeconds,
    required bool paused,
    required bool ended,
    DateTime? at,
  }) {
    final now = at ?? DateTime.now();
    final elapsed = _elapsed(index, remainingMicroSeconds);
    final changed =
        index != _lastIndex || paused != _lastPaused || ended != _lastEnded;
    final running = !changed && !paused && !ended;
    final resync = running &&
        _resyncedIndex != index &&
        remainingMicroSeconds <= resyncBefore;
    final drifted = running && _drift(elapsed, now).abs() > maxDrift;
    if (!changed && !resync && !drifted) {
      return;
    }
    if (_lastIndex == null && !ended) {
      // First update of a new run: bring the watch's run screen up.
      WearLink._openOnWatch();
    }
    if (changed) {
      // An interval that starts inside the resync window needs no resync.
      _resyncedIndex = remainingMicroSeconds <= resyncBefore ? index : null;
    } else if (remainingMicroSeconds <= resyncBefore) {
      // Any snapshot inside the window does for the resync.
      _resyncedIndex = index;
    }
    _lastIndex = index;
    _lastPaused = paused;
    _lastEnded = ended;
    if (ended && !_stopped && _updates != null) {
      WearLink._runFinished = true;
    }
    _publishedElapsed = elapsed;
    _publishedAt = now;
    _publish(snapshot(
      index: index,
      remainingMicroSeconds: remainingMicroSeconds,
      paused: paused,
      active: !ended,
      at: now,
    ));
  }

  /// Microseconds of the run done at [index] with [remainingMicroSeconds] left.
  int _elapsed(int index, int remainingMicroSeconds) {
    var elapsed = 0;
    for (var i = 0; i < index && i < intervals.length; i++) {
      elapsed += intervals[i].time * 1000000;
    }
    if (index < intervals.length) {
      elapsed += intervals[index].time * 1000000 - remainingMicroSeconds;
    }
    return elapsed;
  }

  /// How far [elapsed] at [now] is from where the watch, counting on from the
  /// last snapshot, thinks the run is: negative when the timer is behind.
  int _drift(int elapsed, DateTime now) {
    final publishedElapsed = _publishedElapsed;
    final publishedAt = _publishedAt;
    if (publishedElapsed == null || publishedAt == null) {
      return 0;
    }
    final expected =
        publishedElapsed + now.difference(publishedAt).inMicroseconds;
    return elapsed - expected;
  }

  /// Tells the watch the run is over and stops taking its commands.
  ///
  /// Safe to call more than once.
  void stop() {
    if (_stopped) {
      return;
    }
    _stopped = true;
    _updates?.cancel();
    WearLink._runCommands = null;
    WearLink._runFinished = false;
    WearLink._runEnded();
    _publish(snapshot(
        index: 0, remainingMicroSeconds: 0, paused: false, active: false));
  }

  Map<String, dynamic> snapshot({
    required int index,
    required int remainingMicroSeconds,
    required bool paused,
    required bool active,
    DateTime? at,
  }) {
    return {
      'runId': runId,
      'active': active,
      'name': name,
      'paused': paused,
      'index': index,
      'remainingMs': remainingMicroSeconds ~/ 1000,
      'sentAt': (at ?? DateTime.now()).millisecondsSinceEpoch,
      'intervals': [
        for (var i = 0; i < intervals.length && i < tiles.length; i++)
          {
            'action': tiles[i].action,
            'seconds': intervals[i].time,
            'interval': tiles[i].interval,
            'total': tiles[i].total,
            'set': tiles[i].set,
            'totalSets': tiles[i].totalSets,
            'kind': intervals[i].name,
            // Sound names, so the watch can play the same alerts.
            'startSound': intervals[i].startSound,
            'countdownSound': intervals[i].countdownSound,
            'endSound': intervals[i].endSound,
          },
      ],
    };
  }

  Future<void> _publish(Map<String, dynamic> snapshot) =>
      WearLink.publish(WearLink.runPath, jsonEncode(snapshot));
}
