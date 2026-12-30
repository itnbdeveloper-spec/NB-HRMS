package com.nbdeveloper.nb_crm_flutter

import android.content.Intent
import android.net.Uri
import android.os.Build
import io.flutter.embedding.android.FlutterActivityLaunchConfigs
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Transparent overlay activity launched when the user taps "Punch In Now" /
 * "Punch Out Now" on the Android home-screen widget.
 *
 * Hosts BiometricPrompt / PIN authentication and GPS verification directly over
 * the launcher without opening the full CRM app, then closes itself.
 */
class WidgetPunchActivity : FlutterFragmentActivity() {
    private val channelName = "nb_crm/widget_punch"

    override fun getBackgroundMode(): FlutterActivityLaunchConfigs.BackgroundMode {
        return FlutterActivityLaunchConfigs.BackgroundMode.transparent
    }

    override fun getInitialRoute(): String {
        return "/widget-punch"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "close" -> {
                        closeOverlay()
                        result.success(true)
                    }
                    "openApp" -> {
                        val action = call.argument<String>("action") ?: "view"
                        val launchIntent = Intent(
                            Intent.ACTION_VIEW,
                            Uri.parse("nbhrms://attendance?action=$action&source=widget"),
                            this,
                            MainActivity::class.java
                        ).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                        }
                        startActivity(launchIntent)
                        closeOverlay()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun closeOverlay() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
            finishAndRemoveTask()
        } else {
            finish()
        }
        overridePendingTransition(0, 0)
    }
}
