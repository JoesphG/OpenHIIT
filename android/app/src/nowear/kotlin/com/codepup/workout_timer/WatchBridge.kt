package com.codepup.workout_timer

import android.app.Activity
import android.content.Intent
import io.flutter.embedding.engine.FlutterEngine

/**
 * Built without Wear OS support (the default): does nothing, and leaves the
 * "openhiit/wear" channel unregistered, which Dart treats as no watch.
 * See src/wear for the real one.
 */
@Suppress("UNUSED_PARAMETER")
class WatchBridge(activity: Activity) {
    fun onCreate(intent: Intent?, firstLaunch: Boolean) {}

    fun onNewIntent(intent: Intent) {}

    fun attach(engine: FlutterEngine) {}

    fun detach() {}
}
