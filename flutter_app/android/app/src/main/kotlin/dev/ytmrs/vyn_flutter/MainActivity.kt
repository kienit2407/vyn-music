package dev.ytmrs.vyn_flutter

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
}
