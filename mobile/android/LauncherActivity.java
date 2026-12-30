package dev.ytmrs.mobile;

import android.app.Activity;
import android.content.Intent;
import android.os.Bundle;

/** Keep the native player component stable when a launcher alias is enabled/disabled. */
public final class LauncherActivity extends Activity {
    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        Intent player = new Intent(this, PlayerActivity.class)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        startActivity(player);
        finish();
    }
}
