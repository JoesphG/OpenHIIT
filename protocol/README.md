# Phone ⇄ watch protocol

How the phone app (`lib/features/run_timer/wear_sync.dart`) talks to the watch
apps: Wear OS in `wear/`, and Apple Watch on the `feat/apple-watch` branch.

The phone owns the timer. It publishes a **run snapshot** when the interval,
pause or end state changes, plus once shortly before each interval ends, and
again whenever its timer drifts more than 0.3 s from where the last snapshot
says it should be. The watch counts down locally from the latest snapshot, so
nothing is sent every second.

A watch that was out of reach when the run started gets the newest snapshot
when it reconnects, and counts on from that snapshot's `sentAt`. It keeps only
the newest snapshot, by the data item's `ts`, so an older one delivered late
can't roll it back.

## Shared fixtures

`fixtures/` holds real messages from the phone. Each side tests against them,
so a protocol change breaks the phone's and the watches' tests together:

- **Phone** (`test/protocol_fixtures_test.dart`) checks that it sends exactly
  these. After an intended change, regenerate them with
  `UPDATE_PROTOCOL_FIXTURES=1 flutter test test/protocol_fixtures_test.dart`,
  then update the watch tests to match.
- **Wear OS** (`wear/app/src/test`) parses them and checks the values below.

| Fixture | What it is |
| --- | --- |
| `run_active.json` | A two-set run, 2.5s into the first Squats (index 3, 7.5s left). |
| `run_paused.json` | The same run, paused 4s into the rest between sets (index 4, 26s left). |
| `run_ended.json` | The run over (`active: false`), as sent when it finishes or is stopped. |
| `timers.json` | The phone's timer list, for starting one from the watch. |

Checked by the watch tests:

- The run has 8 intervals and lasts 90s: Get Ready 10s, Push-ups 10s, Rest 5s,
  Squats 10s, Rest between sets 30s, then Push-ups, Rest and Squats again.
- `run_active` at `sentAt`: index 3 ("Squats", "2 of 2", "Set 1/2"), 8s
  showing (7.5s rounds up), 27.5s elapsed. At `sentAt + 10s`: index 4 ("Rest
  between sets", "Next: Set 2/2"), 27.5s left.
- `run_paused` stays at index 4 with 26s left however much time passes.
- `timers.json`: "Tabata" shows as "20/10s · 11 min" and "20/20 x 3" as
  "3 sets · 20/20s · 11 min".

## Messages

On Wear OS these travel over the Wearable Data Layer. Both apps must have the
same application ID and signing key.

### Phone → watch: data items

Each is a data item with `json` (the message) and `ts` (send time, so repeats
still notify the watch).

| Path | JSON |
| --- | --- |
| `/openhiit/run` | Run snapshot: see `run_*.json`. |
| `/openhiit/timers` | Timer list: see `timers.json`. |

Run snapshot fields:

| Field | Meaning |
| --- | --- |
| `runId` | Changes for each run. `"none"` when the app starts with nothing running. |
| `active` | `false` once the run has finished or been stopped. |
| `name` | The timer's name. |
| `paused` | Whether the run is paused. If so, `remainingMs` doesn't count down. |
| `index`, `remainingMs` | The current interval, and the time left in it when sent. |
| `sentAt` | When the snapshot was taken, in milliseconds since the epoch on the phone's clock. |
| `intervals[]` | Every interval: `action` (label), `seconds`, `interval` / `total` (position among the set's exercises, 0 for rests), `set` / `totalSets` (for a rest between sets, `set` is the set that follows), `kind` (the phone's interval name: "Rest", "Break", "Get Ready", "Warmup", "Cooldown", or the exercise for work, which sets the colour), and `startSound` / `countdownSound` / `endSound` (sound names, played by the watch in time with the phone). |

### Watch → phone: messages

| Path | Data |
| --- | --- |
| `/openhiit/command` | `start:<timerId>`, `pause`, `resume`, `next`, `previous` or `stop` (UTF-8). |
| `/openhiit/ping` | The watch's send time; the phone answers on `/openhiit/pong` with `<watch time>:<phone time>`, for clock sync. |

The phone acknowledges `start:` on `/openhiit/start-ack` (echoing the data)
while its app is running. With no acknowledgement within 1.5s, the watch opens
the app on the phone with `openhiit://start?timer=<timerId>`.

### Opening apps

Apps can't open themselves from the background, so each asks the system to
open the other: the phone opens `openhiit://run` on the watch when a run
starts, and the watch opens `openhiit://start?timer=<id>` on the phone as above.
