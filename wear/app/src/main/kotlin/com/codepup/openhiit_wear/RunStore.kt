package com.codepup.openhiit_wear

import android.os.Handler
import android.os.Looper

/**
 * The newest run snapshot the watch has, from wherever it arrived: the
 * background listener ([RunListenerService]) while the app is closed or
 * asleep, or the open app's own reads. So the app starts from the freshest
 * one when it wakes, not whatever it last showed.
 *
 * Snapshots are ordered by the phone's publish time ([WearProtocol.KEY_TS]),
 * so an older one read late never replaces a newer one.
 */
object RunStore {
    private val main = Handler(Looper.getMainLooper())
    private val listeners = mutableSetOf<(String?) -> Unit>()

    @Volatile
    var json: String? = null
        private set

    @Volatile
    private var ts = Long.MIN_VALUE

    /** Keeps [json] if it is newer than what's held, and tells the listeners on the main thread. */
    fun offer(json: String?, ts: Long) {
        synchronized(this) {
            if (ts < this.ts) {
                return
            }
            this.ts = ts
            this.json = json
        }
        main.post { listeners.toList().forEach { it(json) } }
    }

    /** Call on the main thread. */
    fun listen(listener: (String?) -> Unit) {
        listeners += listener
    }

    /** Call on the main thread. */
    fun unlisten(listener: (String?) -> Unit) {
        listeners -= listener
    }
}
