package com.codepup.openhiit_wear

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.codepup.openhiit_wear.model.RunSnapshot
import com.codepup.openhiit_wear.model.TimerSummary
import com.codepup.openhiit_wear.model.WatchScreen
import com.codepup.openhiit_wear.model.WatchState

/**
 * Mirrors the timer running on the phone, and lists the phone's timers to
 * start one from the watch when nothing is running.
 *
 * The phone owns the run; [WatchState] counts down locally from its last
 * snapshot, redrawn every [TICK_MS]. Alerts and the watch-face icon carry on
 * while the app is closed, in [RunAlertService].
 */
class MainActivity : ComponentActivity(), WatchActions {
    private val state = WatchState()
    private lateinit var link: PhoneLink
    private lateinit var heartRate: HeartRateMonitor
    private val main = Handler(Looper.getMainLooper())

    // What's on screen, recomputed on every tick and change.
    private var ui by mutableStateOf(WatchUi(WatchScreen.Waiting))

    private var bpm: Int? = null
    private var bpmAt = 0L

    private var screenKeptOn = false

    // Whether a run (or its "Done!") is on screen.
    private var runShowing = false

    private val ticker = object : Runnable {
        override fun run() {
            refresh()
            main.postDelayed(this, TICK_MS)
        }
    }

    private val permissionRequest =
        registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) {
            if (isForeground) {
                startHeartRate()
            }
        }

    private val heartRatePermission =
        if (Build.VERSION.SDK_INT >= 36) {
            "android.permission.health.READ_HEART_RATE"
        } else {
            Manifest.permission.BODY_SENSORS
        }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        link = PhoneLink(this, ::onPublished)
        heartRate = HeartRateMonitor(this) { reading ->
            main.post {
                bpm = Math.round(reading).toInt()
                bpmAt = System.currentTimeMillis()
            }
        }

        setContent {
            // Back (a swipe on most watches) ends the run, like the phone's
            // back button and the end button. Closing the app mid-run also
            // ends it (see onPause).
            BackHandler(enabled = ui.screen is WatchScreen.Run) { stop() }
            WatchApp(ui, this)
        }

        val missing = listOfNotNull(
            heartRatePermission,
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                Manifest.permission.POST_NOTIFICATIONS
            } else {
                null
            },
        ).filter { checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }
        if (missing.isNotEmpty()) {
            permissionRequest.launch(missing.toTypedArray())
        }
    }

    private fun startHeartRate() {
        if (checkSelfPermission(heartRatePermission) == PackageManager.PERMISSION_GRANTED) {
            heartRate.start()
        }
    }

    override fun onResume() {
        super.onResume()
        isForeground = true
        ClockSync.onOffsetChanged = { main.post { refresh() } }
        ClockSync.measure(this)
        startHeartRate()
        link.start()
        main.post(ticker)
    }

    override fun onPause() {
        // Swiping the app away mid-run ends the run, like the phone's back
        // button. Leaving any other way (the crown, the screen timing out)
        // doesn't finish the activity, so the run carries on.
        if (isFinishing && runShowing) {
            runShowing = false
            link.send("stop")
        }
        isForeground = false
        main.removeCallbacks(ticker)
        ClockSync.onOffsetChanged = null
        heartRate.stop()
        link.stop()
        super.onPause()
    }

    /** Snapshots carry the phone's timestamps, so count on its clock. */
    private fun now() = ClockSync.phoneNow(this)

    private fun onPublished(path: String, json: String?) {
        when (path) {
            WearProtocol.RUN_PATH -> {
                state.receiveRun(json, now())
                // Opening the app may start the run alerts, in case Android
                // refused while it was closed.
                RunAlerts.sync(this, json)
            }
            WearProtocol.TIMERS_PATH -> state.receiveTimers(json)
        }
        refresh()
    }

    private fun refresh() {
        val now = now()
        state.tick(now)
        val screen = state.screen(now)
        val freshBpm = bpm?.takeIf { System.currentTimeMillis() - bpmAt < BPM_STALE_AFTER_MS }
        ui = WatchUi(
            screen = screen,
            timers = state.timers,
            startingId = state.startingId,
            showStartHint = state.showsStartHint(now),
            bpm = freshBpm,
        )

        // Keep the screen on while counting down, as on the phone.
        val live = screen is WatchScreen.Run
        if (live != screenKeptOn) {
            screenKeptOn = live
            if (live) {
                window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            } else {
                window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            }
        }
        runShowing = screen is WatchScreen.Run || screen is WatchScreen.Done
    }

    override fun start(timer: TimerSummary) {
        if (state.requestStart(timer, now())) {
            Haptics.vibrate(this, "tick")
            link.startOnPhone(timer.id)
            refresh()
        }
    }

    override fun togglePause(snapshot: RunSnapshot) {
        if (snapshot.paused) {
            link.send("resume")
        } else {
            // Freeze straight away; the phone's next snapshot confirms it.
            state.pause(now())
            link.send("pause")
            refresh()
        }
    }

    override fun next() = link.send("next")

    override fun previous() = link.send("previous")

    /** Ends the run on the phone, as its back button does, and goes back to the timer list. */
    override fun stop() {
        state.stop()
        Haptics.vibrate(this, "tick")
        link.send("stop")
        refresh()
    }

    companion object {
        private const val TICK_MS = 200L

        // Hide the heart rate if the sensor stops reporting, e.g. a loose strap.
        private const val BPM_STALE_AFTER_MS = 10_000L

        /** Read by [OngoingRun] to skip the alert when the app is visible. */
        @Volatile
        var isForeground = false
    }
}
