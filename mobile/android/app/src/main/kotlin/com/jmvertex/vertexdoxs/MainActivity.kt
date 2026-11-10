package com.jmvertex.vertexdoxs

import android.os.Environment
import android.os.StatFs
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private val CHANNEL = "com.jmvertex.vertexdoxs/device_storage"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "getDeviceStorage") {
                try {
                    val dataDir = Environment.getDataDirectory()
                    val stat = StatFs(dataDir.path)
                    val totalBytes = stat.totalBytes
                    val availableBytes = stat.availableBytes
                    val usedBytes = totalBytes - availableBytes

                    val data = mapOf(
                        "totalBytes" to totalBytes,
                        "availableBytes" to availableBytes,
                        "usedBytes" to usedBytes
                    )
                    result.success(data)
                } catch (e: Exception) {
                    result.error("STORAGE_ERROR", e.message, null)
                }
            } else {
                result.notImplemented()
            }
        }
    }
}
