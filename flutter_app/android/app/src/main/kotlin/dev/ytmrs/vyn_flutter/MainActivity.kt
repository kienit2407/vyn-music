package dev.ytmrs.vyn_flutter

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var nativeHost: VynNativeHost? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        nativeHost = VynNativeHost(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "vyn/app_icon",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "getIcon" -> result.success(LauncherIcons.currentId(applicationContext))
                "setIcon" -> {
                    val id = call.argument<String>("id")
                    val index = LauncherIcons.indexOf(id)
                    if (index < 0) {
                        result.error("INVALID_ICON", "Unknown app icon id: $id", null)
                    } else {
                        result.success(LauncherIcons.set(applicationContext, index))
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (nativeHost?.onActivityResult(requestCode, resultCode, data) == true) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (nativeHost?.onRequestPermissionsResult(requestCode, grantResults) == true) return
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    override fun onDestroy() {
        nativeHost?.dispose()
        nativeHost = null
        super.onDestroy()
    }
}
