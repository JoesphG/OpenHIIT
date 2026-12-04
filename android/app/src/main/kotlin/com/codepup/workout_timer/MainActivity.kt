package com.codepup.workout_timer

import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

/**
 * Hosts the app. Wear OS support lives in [WatchBridge], which is only built
 * in when enabled (see android/app/build.gradle), so the app builds without
 * Google Play services by default.
 */
class MainActivity : FlutterActivity() {
    private val watch = WatchBridge(this)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        watch.onCreate(intent, firstLaunch = savedInstanceState == null)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        watch.onNewIntent(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        watch.attach(flutterEngine)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        watch.detach()
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
