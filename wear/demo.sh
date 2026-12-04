#!/usr/bin/env bash
# Shows the phone's messages from protocol/fixtures on a watch or emulator
# running a debug build, to try the screens without a phone.
#
#   ./demo.sh timers         the timer list
#   ./demo.sh run [seconds]  the fixture run, as if sent that many seconds ago
#   ./demo.sh paused         the fixture run, paused
#
# Uses the adb on your PATH (set ADB to use another). See README.md.
set -euo pipefail
cd "$(dirname "$0")"
adb=${ADB:-adb}
fixtures=../protocol/fixtures
activity=com.codepup.workout_timer/com.codepup.openhiit_wear.MainActivity

# Moves a fixture's sentAt to now, less an optional number of seconds.
fresh() {
  local now
  now=$(( $(date +%s%3N) - ${2:-0} * 1000 ))
  sed -E "s/\"sentAt\": [0-9]+/\"sentAt\": $now/" "$fixtures/$1"
}

encode() { base64 -w0; }

timers=$(encode < "$fixtures/timers.json")
case "${1:-}" in
  timers) extras=(--es demoTimers "$timers") ;;
  run) extras=(--es demoTimers "$timers" --es demoRun "$(fresh run_active.json "${2:-0}" | encode)") ;;
  paused) extras=(--es demoTimers "$timers" --es demoRun "$(fresh run_paused.json | encode)") ;;
  *) sed -n '2,8p' "$0"; exit 1 ;;
esac
"$adb" shell am start -n "$activity" "${extras[@]}"
