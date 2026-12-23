package com.example.lab_monitoring_system

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    // Battery settings for the booking notifications (lib/data/phone_alerts.dart):
    // without them, many phones stop the app soon after the screen goes off.
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "laboratory/battery")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "isUnrestricted" -> {
                            val power = getSystemService(Context.POWER_SERVICE) as PowerManager
                            result.success(power.isIgnoringBatteryOptimizations(packageName))
                        }
                        "askUnrestricted" -> {
                            val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
                            intent.data = Uri.parse("package:$packageName")
                            startActivity(intent)
                            result.success(true)
                        }
                        "openAppSettings" -> {
                            val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                            intent.data = Uri.parse("package:$packageName")
                            startActivity(intent)
                            result.success(true)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("battery", e.message, null)
                }
            }
    }
}
