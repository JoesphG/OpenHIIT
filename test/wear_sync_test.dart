import 'dart:async';
import 'dart:convert';

import 'package:background_hiit_timer/models/timer_state.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openhiit/core/models/timer_type.dart';
import 'package:openhiit/core/utils/interval_calculation.dart';
import 'package:openhiit/features/run_timer/wear_sync.dart';
import 'package:openhiit/features/run_timer/widgets/functions/functions.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('openhiit/wear');
  final published = <Map<String, dynamic>>[];
  final publishedTimers = <Map<String, dynamic>>[];

  setUp(() {
    published.clear();
    publishedTimers.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'publish') {
        final args = call.arguments as Map;
        final json = jsonDecode(args['json'] as String);
        (args['path'] == WearLink.runPath ? published : publishedTimers)
            .add(json);
      }
      return null;
    });
  });

  /// Delivers [command] as if the watch had sent it.
  Future<void> fromWatch(String command) async {
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
      channel.name,
      const StandardMethodCodec()
          .encodeMethodCall(MethodCall('command', command)),
      (_) {},
    );
  }

  WearSync buildSync({Stream<Map<String, dynamic>?>? updates}) {
    final timer = TimerType.empty()
      ..name = 'Sets Tester'
      ..activeIntervals = 2
      ..activities = ['Push-ups', 'Squats'];
    timer.timeSettings
      ..getReadyTime = 10
      ..workTime = 10
      ..restTime = 5
      ..breakTime = 30
      ..restarts = 1;
    final intervals = generateIntervalsFromTimer(timer);
    return WearSync(
        name: timer.name,
        intervals: intervals,
        tiles: listItems(timer, intervals),
        timerUpdates: updates ?? const Stream.empty());
  }

  // When the run started, for timing updates as the background timer would.
  final start = DateTime(2026, 10, 21, 12);

  /// [seconds] after [start].
  DateTime after(double seconds) =>
      start.add(Duration(microseconds: (seconds * 1000000).round()));

  test('should publish only when the interval or pause state changes', () {
    final sync = buildSync();
    sync.update(
        index: 0,
        remainingMicroSeconds: 10000000,
        paused: false,
        ended: false,
        at: after(0));
    sync.update(
        index: 0,
        remainingMicroSeconds: 9000000,
        paused: false,
        ended: false,
        at: after(1));
    sync.update(
        index: 0,
        remainingMicroSeconds: 8000000,
        paused: true,
        ended: false,
        at: after(2));
    sync.update(
        index: 1,
        remainingMicroSeconds: 10000000,
        paused: true,
        ended: false,
        at: after(5));

    expect(published.map((s) => [s['index'], s['paused']]).toList(), [
      [0, false],
      [0, true],
      [1, true],
    ]);
    expect(published[1]['remainingMs'], 8000);
  });

  test('should resync once shortly before each interval ends', () {
    final sync = buildSync();
    sync.update(
        index: 1,
        remainingMicroSeconds: 10000000,
        paused: false,
        ended: false,
        at: after(0));
    sync.update(
        index: 1,
        remainingMicroSeconds: 5100000,
        paused: false,
        ended: false,
        at: after(4.9));
    sync.update(
        index: 1,
        remainingMicroSeconds: 5000000,
        paused: false,
        ended: false,
        at: after(5));
    sync.update(
        index: 1,
        remainingMicroSeconds: 4000000,
        paused: false,
        ended: false,
        at: after(6));
    // A 5s rest starts inside the window, so its start snapshot is enough.
    sync.update(
        index: 2,
        remainingMicroSeconds: 5000000,
        paused: false,
        ended: false,
        at: after(10));
    sync.update(
        index: 2,
        remainingMicroSeconds: 3000000,
        paused: false,
        ended: false,
        at: after(12));

    expect(published.map((s) => [s['index'], s['remainingMs']]).toList(), [
      [1, 10000],
      [1, 5000],
      [2, 5000],
    ]);
    expect(published[1]['sentAt'], after(5).millisecondsSinceEpoch);
  });

  test('should resync when the timer falls behind the clock', () {
    final sync = buildSync();
    // The 30s rest between sets, with the timer losing 10% to late ticks.
    for (var tick = 0; tick <= 100; tick++) {
      sync.update(
          index: 4,
          remainingMicroSeconds: 30000000 - tick * 100000,
          paused: false,
          ended: false,
          at: after(tick * 0.11));
    }

    // It's 300ms out after 3.3s of clock time, then every 3.3s after that.
    expect(published.map((s) => s['remainingMs']).toList(),
        [30000, 26900, 23800, 20700]);
    expect(published[1]['sentAt'], after(3.41).millisecondsSinceEpoch);
  });

  test('should resync when the timer gets ahead of the clock', () {
    final sync = buildSync();
    sync.update(
        index: 4,
        remainingMicroSeconds: 30000000,
        paused: false,
        ended: false,
        at: after(0));
    sync.update(
        index: 4,
        remainingMicroSeconds: 29700000,
        paused: false,
        ended: false,
        at: after(0));
    sync.update(
        index: 4,
        remainingMicroSeconds: 29600000,
        paused: false,
        ended: false,
        at: after(0));

    expect(published.map((s) => s['remainingMs']).toList(), [30000, 29600]);
  });

  test('should not resync a paused run', () {
    final sync = buildSync();
    sync.update(
        index: 4,
        remainingMicroSeconds: 20000000,
        paused: true,
        ended: false,
        at: after(0));
    sync.update(
        index: 4,
        remainingMicroSeconds: 20000000,
        paused: true,
        ended: false,
        at: after(60));

    expect(published, hasLength(1));
  });

  test('should publish from the background timer updates', () async {
    final updates = StreamController<Map<String, dynamic>?>.broadcast();
    final sync = buildSync(updates: updates.stream)..listen((_) {});

    updates.add(TimerState(false, 'Get Ready', 0, 8000000, 10000000, 80, false)
        .toMap());
    updates.add(TimerState(false, 'Get Ready', 0, 7900000, 10000000, 80, false)
        .toMap());
    updates.add(
        TimerState(true, 'Get Ready', 0, 7800000, 10000000, 80, false).toMap());
    await Future<void>.delayed(Duration.zero);

    expect(published.map((s) => [s['index'], s['remainingMs'], s['paused']]), [
      [0, 8000, false],
      [0, 7800, true],
    ]);
    sync.stop();
    await updates.close();
  });

  test('should ignore the last run\'s timer until this one starts', () async {
    final updates = StreamController<Map<String, dynamic>?>.broadcast();
    final sync = buildSync(updates: updates.stream)..listen((_) {});

    // The last run's service, finished, then still mid-run.
    updates.add(TimerState(false, 'End', 7, 0, 10000000, 80, false).toMap());
    updates.add(
        TimerState(false, 'Work', 3, 4000000, 10000000, 80, false).toMap());
    // This run's service starts.
    updates.add(TimerState(false, 'Get Ready', 0, 9900000, 10000000, 80, false)
        .toMap());
    updates.add(
        TimerState(false, 'Work', 1, 10000000, 10000000, 80, false).toMap());
    await Future<void>.delayed(Duration.zero);

    expect(published.map((s) => [s['index'], s['active']]), [
      [0, true],
      [1, true],
    ]);
    sync.stop();
    await updates.close();
  });

  test('should send interval labels and set numbers for the watch', () {
    final sync = buildSync();
    sync.update(
        index: 0, remainingMicroSeconds: 10000000, paused: false, ended: false);

    final intervals = published.single['intervals'] as List;
    expect(published.single['name'], 'Sets Tester');
    expect(intervals.map((i) => i['action']), [
      'Get Ready', 'Push-ups', 'Rest', 'Squats', 'Rest between sets', //
      'Push-ups', 'Rest', 'Squats',
    ]);
    expect(intervals[4]['set'], 2);
    expect(intervals[4]['kind'], 'Break');
    expect(intervals[1]['interval'], 1);
  });

  test('should mark the run inactive when it ends or is closed', () {
    final sync = buildSync();
    sync.update(index: 7, remainingMicroSeconds: 0, paused: false, ended: true);
    sync.stop();
    expect(published.map((s) => s['active']), [false, false]);
  });

  test('should tell the watch only once when stopped twice', () {
    final sync = buildSync();
    // A watch stop ends the run, then the run screen's dispose stops again.
    sync.stop();
    sync.stop();
    expect(published.map((s) => s['active']), [false]);
  });

  group('WearLink', () {
    setUp(WearLink.init);

    test('should start the timer the watch picks when nothing is running',
        () async {
      final started = <String>[];
      WearLink.onStart = started.add;

      await fromWatch('start:timer-1');
      expect(started, ['timer-1']);
    });

    test('should hold a start until something can start it', () async {
      // As when the watch opens the app: its request comes before the
      // timer list is ready to start it.
      WearLink.onStart = null;
      await fromWatch('start:timer-3');

      final started = <String>[];
      WearLink.onStart = started.add;
      expect(started, ['timer-3']);

      WearLink.onStart = null;
      WearLink.onStart = started.add;
      expect(started, ['timer-3'], reason: 'the request is passed on once');
    });

    test('should start the timer the watch opened the app for', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        return call.method == 'takeLaunchStart' ? 'timer-4' : null;
      });
      final started = <String>[];
      WearLink.onStart = started.add;

      WearLink.init();
      await pumpEventQueue();
      expect(started, ['timer-4']);
    });

    test('should send run controls to the active run only', () async {
      final started = <String>[];
      final commands = <String>[];
      WearLink.onStart = started.add;
      final sync = buildSync()..listen(commands.add);

      await fromWatch('pause');
      await fromWatch('start:timer-2');
      expect(commands, ['pause']);
      expect(started, isEmpty, reason: 'a run is already on screen');

      sync.stop();
      await fromWatch('next');
      expect(commands, ['pause']);
    });

    test('should close a finished run to start the next from the watch',
        () async {
      final started = <String>[];
      final commands = <String>[];
      WearLink.onStart = started.add;
      late WearSync sync;
      // The run screen stops the sync when told to stop, as it closes.
      sync = buildSync()
        ..listen((command) {
          commands.add(command);
          if (command == 'stop') sync.stop();
        });
      sync.update(
          index: 7,
          remainingMicroSeconds: 0,
          paused: false,
          ended: true,
          at: DateTime(2026, 10, 21, 12));

      await fromWatch('start:timer-2');
      expect(commands, ['stop']);
      expect(started, ['timer-2']);
    });

    test('should share the timer list only when it changes', () async {
      final timer = TimerType.empty()
        ..id = 'timer-1'
        ..name = '20/20'
        ..activeIntervals = 4
        ..totalTime = 630;
      timer.timeSettings
        ..workTime = 20
        ..restTime = 20
        ..restarts = 3;

      await WearLink.publishTimers([timer]);
      await WearLink.publishTimers([timer]);
      timer.name = '20/20 hard';
      await WearLink.publishTimers([timer]);

      expect(publishedTimers.length, 2);
      final shared = (publishedTimers.last['timers'] as List).single;
      expect(shared['name'], '20/20 hard');
      expect(shared['sets'], 4);
      expect(shared['totalTime'], 630);
    });
  });
}
