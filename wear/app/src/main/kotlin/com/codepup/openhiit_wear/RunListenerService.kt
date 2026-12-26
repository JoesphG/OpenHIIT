package com.codepup.openhiit_wear

import android.util.Log
import com.codepup.openhiit_wear.model.RunSnapshot
import com.google.android.gms.wearable.DataEvent
import com.google.android.gms.wearable.DataEventBuffer
import com.google.android.gms.wearable.MessageEvent
import com.google.android.gms.wearable.WearableListenerService

/**
 * Receives every run snapshot from the phone, even while the app is closed,
 * and keeps the run's alerts and icon in step with it.
 */
class RunListenerService : WearableListenerService() {
    companion object {
        private const val TAG = "OpenHiitSync"
        private var lastSnapshot: RunSnapshot? = null
    }

    override fun onDataChanged(events: DataEventBuffer) {
        val changed = events.filter {
            it.type == DataEvent.TYPE_CHANGED &&
                it.dataItem.uri.path == WearProtocol.RUN_PATH
        }
        if (changed.isEmpty()) {
            return
        }
        val item = changed.last().dataItem
        val json = WearProtocol.json(item)
        RunStore.offer(json, WearProtocol.timestamp(item))
        logDrift(json)
        RunAlerts.sync(this, json)
    }

    // Diagnostics: how far the phone's timer is from what the last snapshot
    // predicted, i.e. how far out of step the watch's countdown had got.
    private fun logDrift(json: String?) {
        val snapshot = RunSnapshot.parse(json) ?: return
        val drift = lastSnapshot?.let { snapshot.driftFrom(it) }
        val position = snapshot.positionAt(snapshot.sentAt)
        Log.i(
            TAG,
            "Snapshot index=${snapshot.index} remaining=${snapshot.remainingMs}ms " +
                "paused=${snapshot.paused} active=${snapshot.active} " +
                "elapsed=${position.elapsedTotalMs}ms delay=${ClockSync.phoneNow(this) - snapshot.sentAt}ms " +
                "drift=${drift?.let { "${it}ms" } ?: "-"}",
        )
        lastSnapshot = snapshot
    }

    override fun onMessageReceived(event: MessageEvent) {
        if (event.path == WearProtocol.PONG_PATH) {
            ClockSync.onPong(this, event.data)
        }
    }
}
