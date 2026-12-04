import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openhiit/core/models/timer_type.dart';
import 'package:openhiit/core/utils/interval_calculation.dart';
import 'package:openhiit/features/run_timer/wear_sync.dart';
import 'package:openhiit/features/run_timer/widgets/functions/functions.dart';

/// Checks the phone sends exactly the messages in protocol/fixtures, which
/// the watch apps' tests read, so a protocol change breaks every side's tests
/// together. See protocol/README.md.
///
/// After an intended change, regenerate the fixtures with
/// `UPDATE_PROTOCOL_FIXTURES=1 flutter test test/protocol_fixtures_test.dart`.
void main() {
  final update = Platform.environment['UPDATE_PROTOCOL_FIXTURES'] == '1';
  // 2026-10-21 12:00:00 UTC.
  final sentAt = DateTime.fromMillisecondsSinceEpoch(1792584000000);

  WearSync buildSync() {
    // Two sets of Push-ups and Squats: Get Ready 10s, then Work 10s / Rest 5s
    // with a 30s rest between sets.
    final timer = TimerType.empty()
      ..id = 'timer-sets'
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
      timerUpdates: const Stream.empty(),
      runId: 'run-1',
    );
  }

  TimerType summary(String id, String name, int color,
      {required int sets, required int work, required int rest}) {
    final timer = TimerType.empty()
      ..id = id
      ..name = name
      ..color = color
      ..activeIntervals = 8
      ..totalTime = 630;
    timer.timeSettings
      ..restarts = sets - 1
      ..workTime = work
      ..restTime = rest;
    return timer;
  }

  void matchesFixture(String name, Map<String, dynamic> message) {
    final file = File('protocol/fixtures/$name');
    // Round-trip, so the comparison is between plain JSON values.
    final actual = jsonDecode(jsonEncode(message));
    if (update) {
      file.writeAsStringSync(
          '${const JsonEncoder.withIndent('  ').convert(actual)}\n');
    }
    expect(actual, jsonDecode(file.readAsStringSync()),
        reason: 'the phone no longer sends protocol/fixtures/$name; if '
            'that is intended, regenerate the fixtures (see above)');
  }

  test('should send a run as in run_active.json', () {
    // 2.5s into the first Squats.
    matchesFixture(
      'run_active.json',
      buildSync().snapshot(
          index: 3,
          remainingMicroSeconds: 7500000,
          paused: false,
          active: true,
          at: sentAt),
    );
  });

  test('should send a paused run as in run_paused.json', () {
    // Paused 4s into the rest between sets.
    matchesFixture(
      'run_paused.json',
      buildSync().snapshot(
          index: 4,
          remainingMicroSeconds: 26000000,
          paused: true,
          active: true,
          at: sentAt),
    );
  });

  test('should send the end of a run as in run_ended.json', () {
    matchesFixture(
      'run_ended.json',
      buildSync().snapshot(
          index: 0,
          remainingMicroSeconds: 0,
          paused: false,
          active: false,
          at: sentAt),
    );
  });

  test('should send the timer list as in timers.json', () {
    matchesFixture(
      'timers.json',
      WearLink.timersMessage([
        summary('timer-tabata', 'Tabata', 0xFF4CAF50,
            sets: 1, work: 20, rest: 10),
        summary('timer-sets', '20/20 x 3', 0xFF2196F3,
            sets: 3, work: 20, rest: 20),
      ]),
    );
  });
}
