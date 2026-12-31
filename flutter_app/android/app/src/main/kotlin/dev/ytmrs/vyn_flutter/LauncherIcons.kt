package dev.ytmrs.vyn_flutter

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log

/**
 * Switches the active Android launcher activity-alias for the 14 catalog IDs.
 * Mirrors `mobile/android/LauncherIcons.java`, using the manifest namespace for
 * component class names while addressing the installed package via
 * `context.packageName` (which is the applicationId, not the namespace).
 */
object LauncherIcons {
    val ids = arrayOf(
        "vyn", "classic", "official", "smilering", "gear",
        "wave", "vinyl", "lyrics", "duet", "kawarp", "fluent",
        "retro_disc", "retro_tape", "retro_meter",
    )

    /** Namespace declared in `android/app/build.gradle.kts` / AndroidManifest. */
    private const val NAMESPACE = "dev.ytmrs.vyn_flutter"
    private const val ENABLE = PackageManager.COMPONENT_ENABLED_STATE_ENABLED
    private const val DISABLE = PackageManager.COMPONENT_ENABLED_STATE_DISABLED
    private const val KEEP = PackageManager.DONT_KILL_APP

    private fun component(context: Context, index: Int): ComponentName =
        ComponentName(context.packageName, "$NAMESPACE.Launcher_${ids[index]}")

    private fun isEnabled(
        pm: PackageManager,
        component: ComponentName,
        index: Int,
    ): Boolean {
        val state = pm.getComponentEnabledSetting(component)
        return state == ENABLE ||
            (state == PackageManager.COMPONENT_ENABLED_STATE_DEFAULT && index == 0)
    }

    fun indexOf(id: String?): Int = ids.indexOf(id)

    fun currentId(context: Context): String? {
        val index = current(context)
        return if (index >= 0) ids[index] else null
    }

    private fun current(context: Context): Int {
        val pm = context.packageManager
        var selected = -1
        for (i in ids.indices) {
            if (isEnabled(pm, component(context, i), i)) {
                if (selected >= 0) return -1 // inconsistent launcher state
                selected = i
            }
        }
        return selected
    }

    @Synchronized
    fun set(context: Context, index: Int): Boolean {
        if (index !in ids.indices) return false
        val app = context.applicationContext
        val pm = app.packageManager
        val previous = current(app)
        try {
            if (Build.VERSION.SDK_INT >= 33) {
                val changes = ArrayList<PackageManager.ComponentEnabledSetting>(ids.size)
                for (i in ids.indices) {
                    changes.add(
                        PackageManager.ComponentEnabledSetting(
                            component(app, i),
                            if (i == index) ENABLE else DISABLE,
                            KEEP,
                        ),
                    )
                }
                pm.setComponentEnabledSettings(changes)
            } else {
                // Enable first so a failure never removes the sole launcher entry.
                pm.setComponentEnabledSetting(component(app, index), ENABLE, KEEP)
                for (i in ids.indices) {
                    if (i != index) {
                        pm.setComponentEnabledSetting(component(app, i), DISABLE, KEEP)
                    }
                }
            }
            return current(app) == index
        } catch (error: RuntimeException) {
            Log.w("Vyn", "Launcher icon switch failed", error)
            if (Build.VERSION.SDK_INT < 33 && previous >= 0) {
                try {
                    pm.setComponentEnabledSetting(component(app, previous), ENABLE, KEEP)
                    for (i in ids.indices) {
                        if (i != previous) {
                            pm.setComponentEnabledSetting(component(app, i), DISABLE, KEEP)
                        }
                    }
                } catch (rollback: RuntimeException) {
                    Log.w("Vyn", "Launcher icon rollback failed", rollback)
                }
            }
            return false
        }
    }
}
