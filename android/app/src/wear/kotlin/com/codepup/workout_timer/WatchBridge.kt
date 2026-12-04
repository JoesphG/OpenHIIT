package com.codepup.workout_timer

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.util.Log
import android.view.WindowManager
import androidx.wear.remote.interactions.RemoteActivityHelper
import com.google.android.gms.wearable.MessageClient
import com.google.android.gms.wearable.MessageEvent
import com.google.android.gms.wearable.PutDataMapRequest
import com.google.android.gms.wearable.Wearable
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Bridges the run timer to the Wear OS app (see wear/) over the Wearable Data
 * Layer. Only built in when Wear OS support is enabled, as it needs Google
 * Play services (see android/app/build.gradle).
 *
 * Dart calls publish({path, json}) to share the run snapshot or timer list as
 * Data Layer items, and runEnded when a run closes; commands from the watch
 * arrive as messages and are passed to Dart. The protocol is described in
 * protocol/README.md.
 *
 * Starting a timer from the watch: while the app is running, the watch's
 * start message is acknowledged so it knows the phone got it. When it isn't,
 * there is no one to answer, so the watch opens the app with an
 * openhiit://start?timer=<id> link instead, which Dart picks up with
 * takeLaunchStart once it has started.
 */
class WatchBridge(private val activity: Activity) : MessageClient.OnMessageReceivedListener {
    private var channel: MethodChannel? = null

    // Timer the watch opened the app to start, until Dart takes it.
    private var launchStart: String? = null

    fun onCreate(intent: Intent?, firstLaunch: Boolean) {
        if (firstLaunch) {
            launchStart = startRequest(intent)
        }
    }

    fun onNewIntent(intent: Intent) {
        // Already running: Dart is listening, so pass the request on now.
        startRequest(intent)?.let { channel?.invokeMethod("command", "start:$it") }
    }

    fun attach(engine: FlutterEngine) {
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "publish" -> {
                        publish(call.argument<String>("path")!!, call.argument<String>("json")!!)
                        result.success(null)
                    }
                    "openOnWatch" -> {
                        openOnWatch()
                        result.success(null)
                    }
                    "takeLaunchStart" -> {
                        result.success(launchStart)
                        launchStart = null
                    }
                    "runEnded" -> {
                        showOverLockScreen(false)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
        // Registered for the engine's lifetime so commands still arrive while
        // the phone screen is off mid-workout.
        Wearable.getMessageClient(activity).addListener(this)
    }

    fun detach() {
        Wearable.getMessageClient(activity).removeListener(this)
        channel?.setMethodCallHandler(null)
        channel = null
    }

    /** The timer id from an openhiit://start link the watch opened. */
    private fun startRequest(intent: Intent?): String? {
        val data = intent?.data ?: return null
        val fromHistory = intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (intent.action != Intent.ACTION_VIEW || data.scheme != "openhiit" ||
            data.host != START_HOST || fromHistory
        ) {
            return null
        }
        val timerId = data.getQueryParameter("timer") ?: return null
        Log.i(TAG, "Opened by the watch to start timer $timerId")
        // As for a start message: show the run over the lock screen.
        showOverLockScreen(true)
        return timerId
    }

    override fun onMessageReceived(event: MessageEvent) {
        if (event.path == PING_PATH) {
            // Clock sync: echo the watch's send time with ours, straight away.
            val reply = "${String(event.data)}:${System.currentTimeMillis()}"
            Wearable.getMessageClient(activity)
                .sendMessage(event.sourceNodeId, PONG_PATH, reply.toByteArray())
            return
        }
        if (event.path != COMMAND_PATH) {
            return
        }
        val command = String(event.data)
        Log.i(TAG, "Watch command '$command' (engine attached: ${channel != null})")
        if (command.startsWith("start:")) {
            // Tell the watch the app is running, so it needn't open it.
            Wearable.getMessageClient(activity)
                .sendMessage(event.sourceNodeId, START_ACK_PATH, event.data)
        }
        activity.runOnUiThread {
            // Let a run started from the watch show over the lock screen when
            // the phone is woken mid-workout; the phone stays locked.
            if (command.startsWith("start:")) {
                showOverLockScreen(true)
            }
            channel?.invokeMethod("command", command)
        }
    }

    /**
     * Opens the run screen on the watch. The watch app can't open itself from
     * the background, but the system will open it at the phone's request.
     */
    private fun openOnWatch() {
        val intent = Intent(Intent.ACTION_VIEW)
            .addCategory(Intent.CATEGORY_BROWSABLE)
            .setData(Uri.parse(WATCH_RUN_URI))
        try {
            RemoteActivityHelper(activity).startRemoteActivity(intent)
        } catch (e: Exception) {
            Log.d(TAG, "Couldn't open the run on the watch", e)
        }
    }

    private fun showOverLockScreen(show: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            activity.setShowWhenLocked(show)
            activity.setTurnScreenOn(show)
        } else {
            @Suppress("DEPRECATION")
            val flags = WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            if (show) activity.window.addFlags(flags) else activity.window.clearFlags(flags)
        }
    }

    private fun publish(path: String, json: String) {
        val request = PutDataMapRequest.create(path).apply {
            dataMap.putString("json", json)
            // Always changes, so the watch is notified even for repeat snapshots.
            dataMap.putLong("ts", System.currentTimeMillis())
        }.asPutDataRequest().setUrgent()
        Wearable.getDataClient(activity).putDataItem(request)
            .addOnSuccessListener { Log.i(TAG, "Published $path") }
            .addOnFailureListener { Log.d(TAG, "No watch to publish to", it) }
    }

    companion object {
        private const val TAG = "WearSync"
        private const val CHANNEL = "openhiit/wear"
        private const val COMMAND_PATH = "/openhiit/command"
        private const val PING_PATH = "/openhiit/ping"
        private const val PONG_PATH = "/openhiit/pong"
        private const val START_ACK_PATH = "/openhiit/start-ack"
        private const val START_HOST = "start"
        private const val WATCH_RUN_URI = "openhiit://run"
    }
}
