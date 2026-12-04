import OpenHIITWatchCore
import SwiftUI

struct ContentView: View {
    @ObservedObject var store: WatchStore

    var body: some View {
        switch store.screen {
        case .waiting:
            WaitingView()
        case .timers:
            TimerListView(store: store)
        case let .run(snapshot, position):
            RunView(store: store, snapshot: snapshot, position: position)
        case let .done(name, totalMs):
            DoneView(name: name, totalMs: totalMs)
        }
    }
}

/// Matches the phone's run screen colours.
func intervalColor(_ kind: String) -> Color {
    switch kind.lowercased() {
    case "get ready": return .black
    case "warmup": return .orange
    case "rest": return .red
    case "cooldown": return .blue
    case "break": return .teal
    default: return .green
    }
}

struct RunView: View {
    @ObservedObject var store: WatchStore
    let snapshot: RunSnapshot
    let position: RunPosition

    var body: some View {
        let interval = snapshot.intervals[position.index]
        let detail = [interval.intervalLabel, interval.setLabel]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
        let elapsed = position.elapsedTotalMs / 1000 * 1000

        NavigationStack {
            VStack(spacing: 2) {
                Text(interval.action)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityIdentifier("watch-action")
                Text(snapshot.paused ? "Paused" : detail)
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .accessibilityIdentifier("watch-detail")
                Text(formatCountdown(position.remainingSeconds))
                    .font(.system(size: 120, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.2)
                    .opacity(snapshot.paused ? 0.55 : 1)
                    .frame(maxHeight: .infinity)
                    .accessibilityIdentifier("watch-countdown")
                Text("\(formatClock(elapsed)) / \(formatClock(position.totalMs))")
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .accessibilityIdentifier("watch-total")
                HStack(spacing: 10) {
                    RoundButton(systemImage: "backward.end.fill", label: "Previous", size: 34) {
                        store.previous()
                    }
                    RoundButton(
                        systemImage: snapshot.paused ? "play.fill" : "pause.fill",
                        label: snapshot.paused ? "Resume" : "Pause", size: 44
                    ) {
                        store.togglePause()
                    }
                    RoundButton(systemImage: "forward.end.fill", label: "Next", size: 34) {
                        store.next()
                    }
                }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(intervalColor(interval.kind).gradient)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        store.stop()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("End run")
                }
            }
        }
    }
}

struct RoundButton: View {
    let systemImage: String
    let label: String
    let size: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size * 0.45, weight: .bold))
                .frame(width: size, height: size)
                .background(Circle().fill(.black.opacity(0.3)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

struct TimerListView: View {
    @ObservedObject var store: WatchStore

    var body: some View {
        NavigationStack {
            List {
                if store.showsStartHint() {
                    Text("Couldn't start it on your phone. Check it's nearby and try again")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.yellow)
                        .listRowBackground(Color.clear)
                        .accessibilityIdentifier("watch-start-hint")
                }
                ForEach(store.state.timers) { timer in
                    TimerRow(
                        timer: timer, starting: store.state.startingId == timer.id
                    ) {
                        store.start(timer)
                    }
                }
            }
            .navigationTitle("OpenHIIT")
        }
    }
}

struct TimerRow: View {
    let timer: TimerSummary
    let starting: Bool
    let onStart: () -> Void

    var body: some View {
        let rgb = timer.rgb
        Button(action: onStart) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(timer.name)
                        .font(.headline)
                        .lineLimit(2)
                    Text(starting ? "Starting on phone…" : timer.details)
                        .font(.footnote)
                        .opacity(0.85)
                }
                Spacer(minLength: 4)
                if starting {
                    ProgressView()
                        .frame(width: 24)
                } else {
                    Image(systemName: "play.fill")
                }
            }
            .foregroundStyle(.white)
        }
        .listRowBackground(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(red: rgb.red, green: rgb.green, blue: rgb.blue)))
        .accessibilityIdentifier("watch-timer-\(timer.id)")
    }
}

struct WaitingView: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "timer")
                .font(.system(size: 36))
                .foregroundStyle(.green)
            Text("Start a timer\non your phone")
                .font(.headline)
                .multilineTextAlignment(.center)
            Text("It will appear here")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

struct DoneView: View {
    let name: String
    let totalMs: Int

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 40))
                .foregroundStyle(.green)
            Text("Done!")
                .font(.title2.bold())
            Text("\(name) · \(formatClock(totalMs))")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }
}
