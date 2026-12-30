package dev.ytmrs.mobile;

import android.content.ComponentName;
import android.content.Context;
import android.content.pm.PackageManager;
import android.os.Build;
import java.util.ArrayList;

final class LauncherIcons {
    private static final String[] IDS = {"vyn", "classic", "official", "smilering", "gear",
        "wave", "vinyl", "lyrics", "duet", "kawarp", "fluent",
        "retro_disc", "retro_tape", "retro_meter"};
    private static final int ENABLE = PackageManager.COMPONENT_ENABLED_STATE_ENABLED;
    private static final int DISABLE = PackageManager.COMPONENT_ENABLED_STATE_DISABLED;
    private static final int KEEP = PackageManager.DONT_KILL_APP;
    private static ComponentName component(Context context, int index) {
        return new ComponentName(context.getPackageName(),
            context.getPackageName() + ".Launcher_" + IDS[index]);
    }
    private static boolean isEnabled(PackageManager pm, ComponentName component, int index) {
        int state = pm.getComponentEnabledSetting(component);
        return state == ENABLE || (state == PackageManager.COMPONENT_ENABLED_STATE_DEFAULT && index == 0);
    }
    static int current(Context context) {
        PackageManager pm = context.getPackageManager();
        int selected = -1;
        for (int i = 0; i < IDS.length; ++i) {
            if (isEnabled(pm, component(context, i), i)) {
                if (selected >= 0) return -1; // inconsistent launcher state
                selected = i;
            }
        }
        return selected;
    }
    static synchronized boolean set(Context context, int index) {
        if (index < 0 || index >= IDS.length) return false;
        PackageManager pm = context.getPackageManager();
        int previous = current(context);
        try {
            if (Build.VERSION.SDK_INT >= 33) {
                ArrayList<PackageManager.ComponentEnabledSetting> changes = new ArrayList<>();
                for (int i = 0; i < IDS.length; ++i)
                    changes.add(new PackageManager.ComponentEnabledSetting(component(context, i),
                        i == index ? ENABLE : DISABLE, KEEP));
                pm.setComponentEnabledSettings(changes);
            } else {
                // Enable first, so a failure never removes the app's sole launcher.
                pm.setComponentEnabledSetting(component(context, index), ENABLE, KEEP);
                for (int i = 0; i < IDS.length; ++i)
                    if (i != index) pm.setComponentEnabledSetting(component(context, i), DISABLE, KEEP);
            }
            return current(context) == index;
        } catch (RuntimeException error) {
            android.util.Log.w("Vyn", "Launcher icon switch failed", error);
            if (Build.VERSION.SDK_INT < 33 && previous >= 0) {
                try {
                    pm.setComponentEnabledSetting(component(context, previous), ENABLE, KEEP);
                    for (int i = 0; i < IDS.length; ++i)
                        if (i != previous) pm.setComponentEnabledSetting(component(context, i), DISABLE, KEEP);
                } catch (RuntimeException rollback) {
                    android.util.Log.w("Vyn", "Launcher icon rollback failed", rollback);
                }
            }
            return false;
        }
    }
}
