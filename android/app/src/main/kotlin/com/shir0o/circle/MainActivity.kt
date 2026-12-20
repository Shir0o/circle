package com.shir0o.circle

import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    companion object {
        /** Opens Circle straight into quick add (shortcut, tile and widget). */
        const val ACTION_QUICK_ADD = "com.shir0o.circle.QUICK_ADD"
        private const val CHANNEL = "circle/launch"
    }

    private var channel: MethodChannel? = null
    private var quickAddPending = false

    override fun onCreate(savedInstanceState: Bundle?) {
        quickAddPending = savedInstanceState == null && intent?.action == ACTION_QUICK_ADD
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).also {
            it.setMethodCallHandler { call, result ->
                when (call.method) {
                    // Dart asks once its first screen is up.
                    "takeQuickAdd" -> {
                        result.success(quickAddPending)
                        quickAddPending = false
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.action == ACTION_QUICK_ADD) {
            channel?.invokeMethod("quickAdd", null)
        }
    }
}
