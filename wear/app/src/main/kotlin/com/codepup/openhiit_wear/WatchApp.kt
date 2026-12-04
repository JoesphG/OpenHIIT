package com.codepup.openhiit_wear

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.tooling.preview.Preview
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.wear.compose.foundation.lazy.ScalingLazyColumn
import androidx.wear.compose.foundation.lazy.items
import androidx.wear.compose.foundation.lazy.rememberScalingLazyListState
import androidx.wear.compose.material.Button
import androidx.wear.compose.material.ButtonDefaults
import androidx.wear.compose.material.Chip
import androidx.wear.compose.material.ChipDefaults
import androidx.wear.compose.material.CircularProgressIndicator
import androidx.wear.compose.material.Icon
import androidx.wear.compose.material.ListHeader
import androidx.wear.compose.material.MaterialTheme
import androidx.wear.compose.material.PositionIndicator
import androidx.wear.compose.material.Scaffold
import androidx.wear.compose.material.Text
import androidx.wear.compose.material.TimeText
import androidx.wear.tooling.preview.devices.WearDevices
import com.codepup.openhiit_wear.model.RunPosition
import com.codepup.openhiit_wear.model.RunSnapshot
import com.codepup.openhiit_wear.model.TimerSummary
import com.codepup.openhiit_wear.model.WatchScreen
import com.codepup.openhiit_wear.model.WearInterval
import com.codepup.openhiit_wear.model.formatClock
import com.codepup.openhiit_wear.model.formatCountdown

/** The user's taps, passed up to [MainActivity]. */
interface WatchActions {
    fun start(timer: TimerSummary)
    fun togglePause(snapshot: RunSnapshot)
    fun next()
    fun previous()
    fun stop()
}

/** Everything the watch shows, for one moment. */
data class WatchUi(
    val screen: WatchScreen,
    val timers: List<TimerSummary> = emptyList(),
    val startingId: String? = null,
    val showStartHint: Boolean = false,
    val bpm: Int? = null,
)

@Composable
fun WatchApp(ui: WatchUi, actions: WatchActions) {
    MaterialTheme {
        when (val screen = ui.screen) {
            WatchScreen.Waiting -> WaitingScreen()
            WatchScreen.Timers -> TimerListScreen(ui, actions)
            is WatchScreen.Run -> RunScreen(screen.snapshot, screen.position, ui.bpm, actions)
            is WatchScreen.Done -> DoneScreen(screen.name, screen.totalMs)
        }
    }
}

/** Matches the phone's run screen colours. */
fun intervalColor(kind: String): Color = when (kind.lowercase()) {
    "get ready" -> Color.Black
    "warmup" -> Color(0xFFFF9800)
    "rest" -> Color(0xFFF44336)
    "cooldown" -> Color(0xFF2196F3)
    "break" -> Color(0xFF009688)
    else -> Color(0xFF4CAF50)
}

/**
 * Lays out [content] inside the circle of a round watch face, given the
 * screen's shorter side.
 *
 * The usable square inside a circle is about 70% of its diameter; 82% keeps
 * the corners just inside. On square watches the extra margin is harmless.
 */
@Composable
private fun RoundSafeArea(color: Color, content: @Composable (size: Dp) -> Unit) {
    BoxWithConstraints(
        modifier = Modifier
            .fillMaxSize()
            .background(color),
        contentAlignment = Alignment.Center,
    ) {
        val size = minOf(maxWidth, maxHeight)
        Box(modifier = Modifier.size(size * 0.82f), contentAlignment = Alignment.Center) {
            content(size)
        }
    }
}

/** A font size that's [fraction] of the screen, ignoring the user's font scale. */
@Composable
private fun screenFont(size: Dp, fraction: Float): TextUnit =
    with(LocalDensity.current) { (size * fraction).toSp() }

@Composable
fun RunScreen(snapshot: RunSnapshot, position: RunPosition, bpm: Int?, actions: WatchActions) {
    val interval = snapshot.intervals[position.index]
    // Whole seconds, so the total ticks over with the countdown.
    val elapsed = position.elapsedTotalMs / 1000 * 1000
    val countdown = formatCountdown(position.remainingSeconds)

    RoundSafeArea(intervalColor(interval.kind)) { size ->
        val small = TextStyle(
            color = Color.White.copy(alpha = 0.9f),
            fontSize = screenFont(size, 0.062f),
            fontWeight = FontWeight.SemiBold,
            fontFeatureSettings = "tnum",
        )
        Column(
            modifier = Modifier.fillMaxSize(),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            // The circle is narrowest at the top, so keep the end button and
            // name within the visible width and truncate long names.
            Row(
                modifier = Modifier
                    .width(size * 0.72f)
                    .height(size * 0.12f),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                RoundButton(R.drawable.ic_close, "End run", size * 0.12f, actions::stop)
                Text(
                    interval.action,
                    modifier = Modifier
                        .weight(1f)
                        .testTag("action"),
                    color = Color.White,
                    fontSize = screenFont(size, 0.08f),
                    fontWeight = FontWeight.Bold,
                    textAlign = TextAlign.Center,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                // Balances the end button so the name stays centred.
                Spacer(Modifier.width(size * 0.12f))
            }
            Text(
                if (snapshot.paused) "Paused" else interval.detail,
                modifier = Modifier.testTag("detail"),
                style = small,
                maxLines = 1,
            )
            Box(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxWidth(),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    countdown,
                    modifier = Modifier.testTag("countdown"),
                    style = TextStyle(
                        color = Color.White.copy(alpha = if (snapshot.paused) 0.55f else 1f),
                        // Seconds fill the middle; m:ss needs a smaller size to fit.
                        fontSize = screenFont(size, if (countdown.length <= 2) 0.36f else 0.24f),
                        fontWeight = FontWeight.Medium,
                        fontFeatureSettings = "tnum",
                    ),
                    maxLines = 1,
                )
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    "${formatClock(elapsed)} / ${formatClock(position.totalMs)}",
                    modifier = Modifier.testTag("total"),
                    style = small,
                )
                if (bpm != null) {
                    Spacer(Modifier.width(size * 0.04f))
                    Icon(
                        painterResource(R.drawable.ic_favorite),
                        contentDescription = "Heart rate",
                        tint = Color.White,
                        modifier = Modifier.size(size * 0.06f),
                    )
                    Spacer(Modifier.width(size * 0.012f))
                    Text("$bpm", modifier = Modifier.testTag("bpm"), style = small)
                }
            }
            Spacer(Modifier.height(size * 0.02f))
            Row(
                horizontalArrangement = Arrangement.spacedBy(size * 0.04f),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                RoundButton(R.drawable.ic_skip_previous, "Previous", size * 0.15f, actions::previous)
                RoundButton(
                    if (snapshot.paused) R.drawable.ic_play else R.drawable.ic_pause,
                    if (snapshot.paused) "Resume" else "Pause",
                    size * 0.19f,
                ) { actions.togglePause(snapshot) }
                RoundButton(R.drawable.ic_skip_next, "Next", size * 0.15f, actions::next)
            }
        }
    }
}

@Composable
private fun RoundButton(
    @DrawableRes icon: Int,
    label: String,
    diameter: Dp,
    onClick: () -> Unit,
) {
    Button(
        onClick = onClick,
        modifier = Modifier.size(diameter),
        colors = ButtonDefaults.buttonColors(
            backgroundColor = Color.Black.copy(alpha = 0.27f),
            contentColor = Color.White,
        ),
    ) {
        Icon(
            painterResource(icon),
            contentDescription = label,
            modifier = Modifier.size(diameter * 0.62f),
        )
    }
}

@Composable
fun WaitingScreen() {
    RoundSafeArea(Color.Black) { size ->
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Icon(
                painterResource(R.drawable.ic_timer),
                contentDescription = null,
                tint = Color(0xFF4CAF50),
                modifier = Modifier.size(size * 0.2f),
            )
            Spacer(Modifier.height(size * 0.04f))
            Text(
                "Start a timer\non your phone",
                modifier = Modifier.testTag("waiting"),
                color = Color.White,
                fontSize = screenFont(size, 0.075f),
                textAlign = TextAlign.Center,
            )
            Spacer(Modifier.height(size * 0.02f))
            Text(
                "It will appear here",
                color = Color.White.copy(alpha = 0.7f),
                fontSize = screenFont(size, 0.06f),
                textAlign = TextAlign.Center,
            )
        }
    }
}

@Composable
fun DoneScreen(name: String, totalMs: Long) {
    RoundSafeArea(Color.Black) { size ->
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Icon(
                painterResource(R.drawable.ic_check_circle),
                contentDescription = null,
                tint = Color(0xFF4CAF50),
                modifier = Modifier.size(size * 0.2f),
            )
            Spacer(Modifier.height(size * 0.04f))
            Text(
                "Done!",
                modifier = Modifier.testTag("done"),
                color = Color.White,
                fontSize = screenFont(size, 0.1f),
                fontWeight = FontWeight.Bold,
            )
            Spacer(Modifier.height(size * 0.02f))
            Text(
                "$name · ${formatClock(totalMs)}",
                color = Color.White.copy(alpha = 0.7f),
                fontSize = screenFont(size, 0.06f),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

/** The phone's timers, to start one from the watch. Scrolls with the crown. */
@Composable
fun TimerListScreen(ui: WatchUi, actions: WatchActions) {
    val listState = rememberScalingLazyListState()
    Scaffold(
        timeText = { TimeText() },
        positionIndicator = { PositionIndicator(scalingLazyListState = listState) },
    ) {
        ScalingLazyColumn(
            modifier = Modifier
                .fillMaxSize()
                .background(Color.Black)
                .testTag("timers"),
            state = listState,
        ) {
            item {
                ListHeader { Text("Start a timer") }
            }
            if (ui.showStartHint) {
                item {
                    Text(
                        "Couldn't start it on your phone. Check it's nearby and try again",
                        modifier = Modifier
                            .padding(bottom = 4.dp)
                            .testTag("start-hint"),
                        color = Color(0xFFFFC107),
                        style = MaterialTheme.typography.caption1,
                        textAlign = TextAlign.Center,
                    )
                }
            }
            items(ui.timers, key = { it.id }) { timer ->
                TimerChip(timer, starting = timer.id == ui.startingId) { actions.start(timer) }
            }
        }
    }
}

@Composable
private fun TimerChip(timer: TimerSummary, starting: Boolean, onClick: () -> Unit) {
    Chip(
        onClick = onClick,
        modifier = Modifier.fillMaxWidth(),
        label = { Text(timer.name, maxLines = 1, overflow = TextOverflow.Ellipsis) },
        secondaryLabel = {
            Text(
                if (starting) "Starting on phone…" else timer.details,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        },
        icon = {
            if (starting) {
                CircularProgressIndicator(
                    modifier = Modifier.size(ChipDefaults.IconSize),
                    indicatorColor = Color.White,
                    strokeWidth = 2.dp,
                )
            } else {
                Icon(
                    painterResource(R.drawable.ic_play),
                    contentDescription = null,
                    modifier = Modifier.size(ChipDefaults.IconSize),
                )
            }
        },
        colors = ChipDefaults.chipColors(
            backgroundColor = Color(timer.color),
            contentColor = Color.White,
            secondaryContentColor = Color.White.copy(alpha = 0.85f),
            iconColor = Color.White,
        ),
    )
}

// Previews, for Android Studio.

private object NoActions : WatchActions {
    override fun start(timer: TimerSummary) {}
    override fun togglePause(snapshot: RunSnapshot) {}
    override fun next() {}
    override fun previous() {}
    override fun stop() {}
}

private val previewTimers = listOf(
    TimerSummary("tabata", "Tabata", 0xFF4CAF50.toInt(), 630, 8, 1, 20, 10),
    TimerSummary("sets", "20/20 x 3", 0xFF2196F3.toInt(), 630, 8, 3, 20, 20),
)

private fun previewRun(paused: Boolean = false) = RunSnapshot(
    runId = "preview",
    active = true,
    name = "Upper body",
    paused = paused,
    index = 1,
    remainingMs = 23_000,
    sentAt = 0,
    intervals = listOf(
        WearInterval("Get Ready", 10, 0, 3, 1, 2, "Get Ready"),
        WearInterval("Push-ups", 40, 2, 3, 1, 2, "Push-ups"),
        WearInterval("Rest", 15, 0, 3, 1, 2, "Rest"),
    ),
)

@Preview(device = WearDevices.LARGE_ROUND, showSystemUi = true)
@Composable
private fun RunPreview() {
    val run = previewRun()
    WatchApp(WatchUi(WatchScreen.Run(run, run.positionAt(0)), bpm = 142), NoActions)
}

@Preview(device = WearDevices.LARGE_ROUND, showSystemUi = true)
@Composable
private fun PausedPreview() {
    val run = previewRun(paused = true)
    WatchApp(WatchUi(WatchScreen.Run(run, run.positionAt(0))), NoActions)
}

@Preview(device = WearDevices.LARGE_ROUND, showSystemUi = true)
@Composable
private fun TimersPreview() {
    WatchApp(
        WatchUi(WatchScreen.Timers, previewTimers, startingId = "sets", showStartHint = true),
        NoActions,
    )
}

@Preview(device = WearDevices.LARGE_ROUND, showSystemUi = true)
@Composable
private fun WaitingPreview() {
    WatchApp(WatchUi(WatchScreen.Waiting), NoActions)
}

@Preview(device = WearDevices.LARGE_ROUND, showSystemUi = true)
@Composable
private fun DonePreview() {
    WatchApp(WatchUi(WatchScreen.Done("Tabata", 240_000)), NoActions)
}
