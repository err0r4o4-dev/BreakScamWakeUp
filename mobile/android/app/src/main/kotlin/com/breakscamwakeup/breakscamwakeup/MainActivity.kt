package com.breakscamwakeup.breakscamwakeup

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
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
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "breakscamwakeup/dialer")
            .setMethodCallHandler { call, result ->
                try {
                    if (call.method != "dial") return@setMethodCallHandler result.notImplemented()
                    dial(call.arguments as? String)
                    result.success(null)
                } catch (e: RuntimeException) {
                    result.error("dialer", e.javaClass.simpleName, null)
                }
            }
        val service = Intent(this, CallService::class.java)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "breakscamwakeup/background_call")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        // Not startForegroundService: hanging up before the service runs would then crash the app.
                        "hold" -> startService(service)
                        "release" -> {
                            vibrator.cancel()
                            stopService(service)
                        }
                        "warn" -> warn(urgent = call.arguments == true)
                        "calm" -> vibrator.cancel()
                        else -> return@setMethodCallHandler result.notImplemented()
                    }
                    result.success(null)
                } catch (e: RuntimeException) {
                    result.error("background_call", e.javaClass.simpleName, null)
                }
            }
    }

    /**
     * Opens the dialer with a hotline typed in. ACTION_DIAL needs no permission and never places the call: the user
     * presses it. Only these two numbers are accepted, whatever Dart sends.
     */
    private fun dial(number: String?) {
        require(number == "1441" || number == "191") { "not a hotline" }
        startActivity(Intent(Intent.ACTION_DIAL, Uri.fromParts("tel", number, null)))
    }

    @Suppress("DEPRECATION") // VibratorManager needs Android 12
    private val vibrator by lazy { getSystemService(VIBRATOR_SERVICE) as Vibrator }

    /** Alarm usage, because Android can drop ordinary vibration from an app that is off screen. */
    @Suppress("DEPRECATION")
    private fun warn(urgent: Boolean) {
        val pattern = longArrayOf(0, 600, 200, 600, 1000)
        val repeat = if (urgent) 0 else -1
        val alarm = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build()
        if (Build.VERSION.SDK_INT >= 33) {
            vibrator.vibrate(
                VibrationEffect.createWaveform(pattern, repeat),
                VibrationAttributes.createForUsage(VibrationAttributes.USAGE_ALARM),
            )
        } else if (Build.VERSION.SDK_INT >= 26) {
            vibrator.vibrate(VibrationEffect.createWaveform(pattern, repeat), alarm)
        } else {
            vibrator.vibrate(pattern, repeat, alarm)
        }
    }

    // The call lives in this engine, so nothing may claim a call is on after it is gone.
    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        vibrator.cancel()
        stopService(Intent(this, CallService::class.java))
        super.cleanUpFlutterEngine(flutterEngine)
    }

    // The same for Back before Android 13.
    override fun popSystemNavigator(): Boolean = moveTaskToBack(true)
}
