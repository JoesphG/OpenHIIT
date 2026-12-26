package com.codepup.openhiit_wear

import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.wear.remote.interactions.RemoteActivityHelper
import com.google.android.gms.wearable.DataClient
import com.google.android.gms.wearable.DataEvent
import com.google.android.gms.wearable.DataEventBuffer
import com.google.android.gms.wearable.MessageClient
import com.google.android.gms.wearable.MessageEvent
import com.google.android.gms.wearable.Wearable

/**
 * The open app's connection to the phone over the Wearable Data Layer (see
 * protocol/README.md). Run snapshots go to [RunStore]; [onPublished] gets the
 * timer list the phone publishes at [WearProtocol.TIMERS_PATH], on the main
 * thread.
 *
 * Starting a timer waits briefly for the phone to acknowledge it. Only a
 * running phone app can, so with no reply the watch opens the app on the
 * phone with an openhiit://start link to start the timer there.
 */
class PhoneLink(
    context: Context,
    private val onPublished: (path: String, json: String?) -> Unit,
) : DataClient.OnDataChangedListener, MessageClient.OnMessageReceivedListener {
    private val context = context.applicationContext
    private val main = Handler(Looper.getMainLooper())

    // Opens the phone app if the pending start isn't acknowledged in time.
    private var openPhoneIfUnanswered: Runnable? = null

    init {
        // For the phone's answer to a start, which may come while the app is
        // in the background, so listen until close().
        Wearable.getMessageClient(this.context).addListener(this)
    }

    /** Listens for what the phone publishes, and catches up on anything published meanwhile. */
    fun resume() {
        Wearable.getDataClient(context).addListener(this)
        fetch(WearProtocol.RUN_PATH)
        fetch(WearProtocol.TIMERS_PATH)
    }

    fun pause() {
        Wearable.getDataClient(context).removeListener(this)
    }

    fun close() {
        pause()
        Wearable.getMessageClient(context).removeListener(this)
        cancelOpenPhone()
    }

    /** Reads the latest JSON published at [path] by any connected phone. */
    private fun fetch(path: String) {
        Wearable.getDataClient(context)
            .getDataItems(WearProtocol.uri(path))
            .addOnSuccessListener { buffer ->
                val newest = buffer.maxByOrNull { WearProtocol.timestamp(it) }
                val json = newest?.let { WearProtocol.json(it) }
                val ts = newest?.let { WearProtocol.timestamp(it) } ?: Long.MIN_VALUE
                buffer.release()
                received(path, json, ts)
            }
            .addOnFailureListener { Log.w(TAG, "Couldn't read $path", it) }
    }

    override fun onDataChanged(events: DataEventBuffer) {
        // The buffer is only valid during this call, so read it straight away.
        val latest = events
            .filter { it.type == DataEvent.TYPE_CHANGED }
            .associate {
                it.dataItem.uri.path to (WearProtocol.json(it.dataItem) to WearProtocol.timestamp(it.dataItem))
            }
        latest.forEach { (path, item) -> if (path != null) received(path, item.first, item.second) }
    }

    private fun received(path: String, json: String?, ts: Long) {
        if (path == WearProtocol.RUN_PATH) {
            // Via the store, which keeps the newest of these and the ones the
            // background listener gets.
            RunStore.offer(json, ts)
        } else {
            main.post { onPublished(path, json) }
        }
    }

    override fun onMessageReceived(event: MessageEvent) {
        if (event.path == WearProtocol.START_ACK_PATH) {
            Log.i(TAG, "Phone app acknowledged '${String(event.data)}'")
            main.post { cancelOpenPhone() }
        }
    }

    /** Sends pause, resume, next, previous or stop to the phone. */
    fun send(command: String) {
        val messages = Wearable.getMessageClient(context)
        Wearable.getNodeClient(context).connectedNodes
            .addOnSuccessListener { nodes ->
                Log.i(TAG, "Sending '$command' to ${nodes.size} phone(s)")
                nodes.forEach { node ->
                    messages.sendMessage(node.id, WearProtocol.COMMAND_PATH, command.toByteArray())
                        .addOnFailureListener { Log.w(TAG, "Send to ${node.displayName} failed", it) }
                }
            }
            .addOnFailureListener { Log.w(TAG, "Couldn't list phones", it) }
    }

    /** Asks the phone to start a timer, opening its app if it isn't running. */
    fun startOnPhone(timerId: String) {
        cancelOpenPhone()
        val openPhone = Runnable {
            openPhoneIfUnanswered = null
            openOnPhone(timerId)
        }
        openPhoneIfUnanswered = openPhone
        main.postDelayed(openPhone, START_ACK_TIMEOUT_MS)
        send(START_PREFIX + timerId)
    }

    private fun cancelOpenPhone() {
        openPhoneIfUnanswered?.let { main.removeCallbacks(it) }
        openPhoneIfUnanswered = null
    }

    /**
     * Opens the phone app to start [timerId]. Apps can't open themselves from
     * the background, but the system will at the watch's request.
     */
    private fun openOnPhone(timerId: String) {
        Log.i(TAG, "No reply from the phone app; opening it to start $timerId")
        val intent = Intent(Intent.ACTION_VIEW)
            .addCategory(Intent.CATEGORY_BROWSABLE)
            .setData(WearProtocol.startUri(timerId))
        try {
            // With no node given, this opens it on the paired phone.
            val opened = RemoteActivityHelper(context).startRemoteActivity(intent)
            opened.addListener({
                try {
                    opened.get()
                } catch (e: Exception) {
                    Log.w(TAG, "Couldn't open the app on the phone", e)
                }
            }, Runnable::run)
        } catch (e: Exception) {
            Log.w(TAG, "Couldn't open the app on the phone", e)
        }
    }

    companion object {
        private const val TAG = "OpenHiitWear"
        private const val START_PREFIX = "start:"

        // How long a running phone app has to acknowledge a start.
        private const val START_ACK_TIMEOUT_MS = 1500L
    }
}
