package com.breakscamwakeup.breakscamwakeup

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.window.OnBackInvokedDispatcher
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Back leaves the app running, as Home does. Closing it would cut the call.
        if (Build.VERSION.SDK_INT >= 33) {
            onBackInvokedDispatcher.registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_DEFAULT) {
                moveTaskToBack(true)
            }
        }
        // Asked here until onboarding exists, so it does not cover a call. Calls still work when refused.
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val service = Intent(this, CallService::class.java)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "breakscamwakeup/background_call")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        // Not startForegroundService: hanging up before the service runs would then crash the app.
                        "hold" -> startService(service)
                        "release" -> stopService(service)
                        else -> return@setMethodCallHandler result.notImplemented()
                    }
                    result.success(null)
                } catch (e: RuntimeException) {
                    result.error("background_call", e.javaClass.simpleName, null)
                }
            }
    }

    // The call lives in this engine, so nothing may claim a call is on after it is gone.
    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        stopService(Intent(this, CallService::class.java))
        super.cleanUpFlutterEngine(flutterEngine)
    }

    // The same for Back before Android 13.
    override fun popSystemNavigator(): Boolean = moveTaskToBack(true)
}
