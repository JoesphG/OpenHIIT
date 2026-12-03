import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:openhiit/core/logs/logs.dart';
import 'package:openhiit/core/providers/timer_provider/timer_provider.dart';
import 'package:openhiit/core/utils/interval_calculation.dart';
import 'package:openhiit/features/run_timer/wear_sync.dart';
import 'package:openhiit/features/run_timer/workout.dart';
import 'package:openhiit/shared/globals.dart';
import 'package:provider/provider.dart';

/// Keeps the watch's timer list current and starts timers it picks.
///
/// Sits below the [TimerProvider] so it can follow changes to the list.
class WearTimerLink extends StatefulWidget {
  const WearTimerLink({super.key, required this.child});

  final Widget child;

  @override
  State<WearTimerLink> createState() => _WearTimerLinkState();
}

class _WearTimerLinkState extends State<WearTimerLink> {
  late final TimerProvider _timers;

  /// A timer the watch asked to start before the timers had loaded, as when
  /// it opens the app to start one, and when it asked.
  String? _waitingFor;
  DateTime? _waitingSince;

  /// How long to wait for the timers to load before dropping a request.
  static const _loadTimeout = Duration(seconds: 20);

  @override
  void initState() {
    super.initState();
    _timers = context.read<TimerProvider>();
    _timers.addListener(_publishTimers);
    WearLink.onStart = _start;
  }

  @override
  void dispose() {
    _timers.removeListener(_publishTimers);
    WearLink.onStart = null;
    super.dispose();
  }

  void _publishTimers() {
    WearLink.publishTimers(_timers.timers);
    final waitingFor = _waitingFor;
    if (waitingFor != null) {
      _start(waitingFor);
    }
  }

  void _start(String timerId) {
    final matches = _timers.timers.where((t) => t.id == timerId);
    final navigator = navigatorKey.currentState;
    if (matches.isEmpty || navigator == null) {
      // The timers may still be loading, e.g. when the watch just opened the
      // app; try again when they change.
      final since = _waitingFor == timerId ? _waitingSince : null;
      if (since != null && DateTime.now().difference(since) > _loadTimeout) {
        Log.warning("watch asked to start unknown timer $timerId");
        _waitingFor = null;
        _waitingSince = null;
      } else {
        _waitingFor = timerId;
        _waitingSince = since ?? DateTime.now();
      }
      return;
    }
    _waitingFor = null;
    _waitingSince = null;
    if (WearLink.runActive) {
      return;
    }
    final timer = matches.first;
    final intervals = generateIntervalsFromTimer(timer);
    if (intervals.isEmpty) {
      return;
    }
    Log.info("starting timer from watch: ${timer.name}");
    navigator.push(MaterialPageRoute(
      builder: (_) => RunTimer(timer: timer, intervals: intervals),
    ));
    // The phone is usually locked, when Flutter builds no frames, so build
    // the run screen now to start the timer.
    SchedulerBinding.instance.scheduleWarmUpFrame();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
