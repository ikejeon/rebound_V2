package com.rebound.rebound_v2

import android.content.Intent
import android.net.Uri
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Opens this app's page in the phone's settings; see SettingsButton.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "rebound/settings")
            .setMethodCallHandler { call, result ->
                if (call.method == "open") {
                    val app = Uri.fromParts("package", packageName, null)
                    startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, app))
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
    }
}
