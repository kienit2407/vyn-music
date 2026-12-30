package dev.ytmrs.mobile;

import android.app.NativeActivity;
import android.content.ClipData;
import android.content.Intent;
import android.database.Cursor;
import android.provider.OpenableColumns;
import android.net.Uri;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.NetworkCapabilities;
import java.io.*;

public final class PlayerActivity extends NativeActivity {
    static { System.loadLibrary("ytm_mobile"); }
    // The SDK adapter exists only in the explicit Google-auth Gradle package.
    // Reflection keeps the existing plain javac/aapt build dependency-free.
    private static final class GoogleSdk {
        static final Class<?> TYPE = find();
        static Class<?> find() {
            try {
                Class<?> sdk = Class.forName("dev.ytmrs.mobile.GoogleIdentity");
                return sdk.getField("ABI").getInt(null) == 4 ? sdk : null;
            } catch (ReflectiveOperationException | LinkageError unavailable) { return null; }
        }
    }
    public boolean googleIdentityAvailable() { return GoogleSdk.TYPE != null; }
    public boolean googleIdentityStart(int operation, long generation) {
        try {
            Class<?> sdk = GoogleSdk.TYPE;
            if (sdk == null) return false;
            sdk.getMethod("start", PlayerActivity.class, int.class, long.class)
                .invoke(null, this, operation, generation);
            return true;
        } catch (ReflectiveOperationException | LinkageError unavailable) { return false; }
    }
    public byte[] linkVaultLoad(String peer) { return LinkVault.load(this, peer); }
    public boolean linkVaultSave(String peer, byte[] record) { return LinkVault.save(this, peer, record); }
    public boolean linkVaultRemove(String peer) { return LinkVault.remove(this, peer); }
    public static final int YOUTUBE_CONSENT = 0x7974;
    public int currentLauncherIcon() { return LauncherIcons.current(this); }
    public boolean setLauncherIcon(int index) { return LauncherIcons.set(this, index); }

    // Only the explicit verified update action calls this handoff.
    public String vynInstallVerifiedUpdate(String path, String sha256, String versionName) {
        return AndroidUpdate.open(this, path, sha256, versionName);
    }

    // NativeActivity normally reports drawing finished as soon as the render
    // thread is notified. Keep the system starting window until that thread presents.
    private boolean startupGateOpen;
    private final java.util.ArrayList<Runnable> startupDraws = new java.util.ArrayList<>();
    private final android.os.Handler mainThread = new android.os.Handler(android.os.Looper.getMainLooper());
    private final Runnable finishStartup = () -> {
        if (startupGateOpen) return;
        startupGateOpen = true;
        for (Runnable draw : startupDraws) draw.run();
        startupDraws.clear();
    };

    @Override public void surfaceRedrawNeededAsync(android.view.SurfaceHolder holder, Runnable finished) {
        super.surfaceRedrawNeeded(holder);
        if (startupGateOpen) {
            finished.run();
            return;
        }
        // Fail open on renderer/JNI failure. Healthy launches do not wait for this timeout.
        if (startupDraws.isEmpty()) mainThread.postDelayed(finishStartup, 3000);
        startupDraws.add(finished);
    }

    // Scoped to this Activity's visible window; no global/persistent wake lock.
    private static final java.util.concurrent.atomic.AtomicLong awakeClock = new java.util.concurrent.atomic.AtomicLong();
    private static native void nativeScreenAwakeState(long generation, boolean active);
    private long awakeGeneration;
    private boolean awakeActive;
    private void screenAwakeLifecycle(boolean active) {
        awakeActive = active;
        awakeGeneration = awakeClock.incrementAndGet();
        if (!active) getWindow().clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        nativeScreenAwakeState(awakeGeneration, active);
    }
    public void setKeepScreenOn(long generation, boolean on) {
        runOnUiThread(() -> {
            if (isDestroyed() || generation != awakeGeneration) return;
            if (on && awakeActive)
                getWindow().addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
            else
                getWindow().clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        });
    }
    @Override protected void onResume() {
        super.onResume();
        screenAwakeLifecycle(true);
    }
    @Override protected void onPause() {
        screenAwakeLifecycle(false);
        super.onPause();
    }

    public void seekHaptic() {
        runOnUiThread(() -> {
            if (!isDestroyed())
                getWindow().getDecorView().performHapticFeedback(android.view.HapticFeedbackConstants.LONG_PRESS);
        });
    }

    public void firstFramePresented() {
        runOnUiThread(() -> {
            mainThread.removeCallbacks(finishStartup);
            finishStartup.run();
        });
    }

    @Override public void surfaceDestroyed(android.view.SurfaceHolder holder) {
        mainThread.removeCallbacks(finishStartup);
        finishStartup.run();
        super.surfaceDestroyed(holder);
    }

    // OS-observed default path only. No DNS, HTTP or background probe.
    private static native void nativeNetworkPath(int status);
    private static native void nativeSystemTextScale(float ratio);
    private static native void nativeSystemReduceMotion(boolean enabled);
    private android.database.ContentObserver reduceMotionObserver;
    private void publishReduceMotion() {
        boolean reduce = false;
        try {
            float scale = android.provider.Settings.Global.getFloat(getContentResolver(),
                android.provider.Settings.Global.ANIMATOR_DURATION_SCALE, 1.0f);
            reduce = Float.isFinite(scale) && scale == 0.0f;
        } catch (SecurityException ignored) { /* OS setting unavailable */ }
        nativeSystemReduceMotion(reduce);
    }
    private void startReduceMotionObserver() {
        if (reduceMotionObserver != null) return;
        android.database.ContentObserver observer = new android.database.ContentObserver(mainThread) {
            @Override public void onChange(boolean selfChange) {
                if (reduceMotionObserver == this) publishReduceMotion();
            }
        };
        reduceMotionObserver = observer;
        try {
            getContentResolver().registerContentObserver(android.provider.Settings.Global.getUriFor(
                android.provider.Settings.Global.ANIMATOR_DURATION_SCALE), false, observer);
        } catch (SecurityException ignored) { reduceMotionObserver = null; }
        publishReduceMotion();
    }
    private void stopReduceMotionObserver() {
        android.database.ContentObserver observer = reduceMotionObserver;
        reduceMotionObserver = null;
        if (observer != null) {
            try { getContentResolver().unregisterContentObserver(observer); }
            catch (IllegalArgumentException ignored) { /* already unregistered */ }
        }
    }

    private float lastSystemTextScale = 0.0f;
    private void publishSystemTextScale() {
        android.content.res.Resources resources = getResources();
        android.util.DisplayMetrics display = resources.getDisplayMetrics();
        // SP conversion accounts for nonlinear font scaling on newer Android.
        // Compare body-style SP to the same DP value, not to screen pixels.
        float dp = android.util.TypedValue.applyDimension(
            android.util.TypedValue.COMPLEX_UNIT_DIP, 17.0f, display);
        float sp = android.util.TypedValue.applyDimension(
            android.util.TypedValue.COMPLEX_UNIT_SP, 17.0f, display);
        float ratio = dp > 0.0f ? sp / dp : resources.getConfiguration().fontScale;
        if (!Float.isFinite(ratio) || ratio <= 0.0f)
            ratio = resources.getConfiguration().fontScale;
        if (!Float.isFinite(ratio) || ratio <= 0.0f) ratio = 1.0f;
        ratio = Math.max(0.5f, Math.min(4.0f, ratio));
        if (Math.abs(ratio - lastSystemTextScale) >= 0.005f) {
            lastSystemTextScale = ratio;
            nativeSystemTextScale(ratio);
        }
    }
    @Override public void onConfigurationChanged(android.content.res.Configuration configuration) {
        super.onConfigurationChanged(configuration);
        publishSystemTextScale();
    }
    private ConnectivityManager connectivity;
    private ConnectivityManager.NetworkCallback networkCallback;
    private int lastNetworkPath = -1;
    private final Runnable networkSnapshot = () -> {
        if (networkCallback == null || connectivity == null) return;
        int next;
        try {
            Network active = connectivity.getActiveNetwork();
            NetworkCapabilities caps = active == null ? null :
                connectivity.getNetworkCapabilities(active);
            next = caps != null && caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                && caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) ? 2 : 1;
        } catch (SecurityException unavailable) { next = 0; }
        publishNetworkPath(next);
    };
    private void publishNetworkPath(int next) {
        if (lastNetworkPath == next) return;
        lastNetworkPath = next;
        nativeNetworkPath(next);
    }
    private void networkChanged(ConnectivityManager.NetworkCallback callback) {
        if (networkCallback != callback) return;
        // A network handover may emit several callbacks before its default
        // route and capabilities settle. Read the current default, not the
        // network named by an old onLost or onAvailable callback.
        mainThread.removeCallbacks(networkSnapshot);
        mainThread.postDelayed(networkSnapshot, 120);
    }
    private void startNetworkMonitor() {
        if (networkCallback != null) return;
        lastNetworkPath = -1;
        publishNetworkPath(0); // discard stale snapshot before a new observer
        connectivity = getSystemService(ConnectivityManager.class);
        if (connectivity == null) { publishNetworkPath(0); return; }
        ConnectivityManager.NetworkCallback callback = new ConnectivityManager.NetworkCallback() {
            @Override public void onAvailable(Network network) { networkChanged(this); }
            @Override public void onLost(Network network) { networkChanged(this); }
            @Override public void onCapabilitiesChanged(Network network, NetworkCapabilities capabilities) {
                networkChanged(this);
            }
        };
        networkCallback = callback;
        try {
            // API 26 (the application's existing minSdk); callbacks on main.
            connectivity.registerDefaultNetworkCallback(callback, mainThread);
            networkSnapshot.run(); // initial snapshot, even before any change
        } catch (SecurityException | IllegalArgumentException unavailable) {
            networkCallback = null;
            connectivity = null;
            publishNetworkPath(0);
        }
    }
    private void stopNetworkMonitor() {
        mainThread.removeCallbacks(networkSnapshot);
        ConnectivityManager.NetworkCallback callback = networkCallback;
        ConnectivityManager manager = connectivity;
        networkCallback = null;
        connectivity = null;
        publishNetworkPath(0);
        if (callback != null && manager != null) {
            try { manager.unregisterNetworkCallback(callback); }
            catch (IllegalArgumentException | SecurityException unavailable) { /* already unregistered */ }
        }
    }
    @Override protected void onStart() {
        super.onStart();
        startReduceMotionObserver();
        startNetworkMonitor();
        publishSystemTextScale();
    }
    @Override protected void onStop() {
        stopReduceMotionObserver();
        stopNetworkMonitor();
        super.onStop();
    }

    private static native void routeReceived(String url);

    // The native renderer and audio engine belong to the player task, not the
    // foreground service. Home, lock and surface loss leave this gate open.
    private static volatile boolean playbackTaskOpen;
    private static volatile boolean playbackTaskClosing;
    private static java.lang.ref.WeakReference<PlayerActivity> playbackOwner =
            new java.lang.ref.WeakReference<>(null);
    private static native void closeNativeTask();

    static boolean isPlaybackTaskOpen() {
        return playbackTaskOpen && !playbackTaskClosing;
    }

    static void closePlaybackTask() {
        if (playbackTaskClosing) return; // Activity/Service callbacks may arrive in either order
        playbackTaskClosing = true;
        playbackTaskOpen = false;
        closeNativeTask();
    }

    // A late Service callback must not close a newer, still-present player
    // task. getAppTasks exposes only this package's own tasks.
    static boolean closeRemovedPlayerTask(android.content.Context context) {
        PlayerActivity owner = playbackOwner.get();
        if (owner != null && !owner.isDestroyed() && !owner.isFinishing()) {
            int id = owner.getTaskId();
            try {
                for (android.app.ActivityManager.AppTask task :
                        context.getSystemService(android.app.ActivityManager.class).getAppTasks()) {
                    android.app.ActivityManager.RecentTaskInfo info = task.getTaskInfo();
                    int present = android.os.Build.VERSION.SDK_INT >= 29 ? info.taskId : info.id;
                    if (present == id) return false;
                }
            } catch (RuntimeException ambiguous) {
                return false; // ownership could not be established; wait for actual Destroy
            }
        }
        closePlaybackTask();
        if (owner != null && !owner.isDestroyed() && !owner.isFinishing()) owner.finish();
        return true;
    }

    @Override protected void onCreate(android.os.Bundle savedInstanceState) {
        playbackOwner = new java.lang.ref.WeakReference<>(this);
        playbackTaskOpen = true;
        // Queue the cold-start route before NativeActivity starts the Rust UI.
        deliverRoute(getIntent());
        super.onCreate(savedInstanceState);
        publishSystemTextScale();
    }

    @Override protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        deliverRoute(intent);
    }

    private void deliverRoute(Intent intent) {
        if (intent == null || !Intent.ACTION_VIEW.equals(intent.getAction())) return;
        Uri uri = intent.getData();
        if (uri == null || !"vyn".equals(uri.getScheme())) return;
        String url = uri.toString();
        if (url.length() <= 64) routeReceived(url);
    }

    private static native void backRequested();
    private Runnable removeBack;

    // Register only for a navigable screen. The OS retains root and IME back behavior.
    public void listenForBack(boolean enabled) {
        if (android.os.Build.VERSION.SDK_INT < 33) return;
        runOnUiThread(() -> {
            if (isDestroyed()) return;
            if (enabled && removeBack == null) removeBack = Api33.listen(this);
            else if (!enabled && removeBack != null) {
                removeBack.run();
                removeBack = null;
            }
        });
    }

    private static final class Api33 {
        static Runnable listen(PlayerActivity a) {
            android.window.OnBackInvokedDispatcher d = a.getOnBackInvokedDispatcher();
            android.window.OnBackInvokedCallback callback = () -> {
                android.view.View view = a.getWindow().getDecorView();
                android.view.WindowInsets insets = view.getRootWindowInsets();
                android.view.WindowInsetsController controller = view.getWindowInsetsController();
                if (controller != null && insets != null && insets.isVisible(android.view.WindowInsets.Type.ime()))
                    controller.hide(android.view.WindowInsets.Type.ime());
                else backRequested();
            };
            d.registerOnBackInvokedCallback(android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT, callback);
            return () -> d.unregisterOnBackInvokedCallback(callback);
        }
    }

    @Override protected void onDestroy() {
        // A native owner actually destroyed cannot keep the audio engine.
        // Ordinary Home/lock and handled configuration changes never reach here.
        // Only nonconfiguration teardown (or an explicit removed task) resets
        // the process; do not kill a pending Android configuration relaunch.
        boolean resetProcess = playbackTaskClosing || !isChangingConfigurations();
        closePlaybackTask();
        PlaybackService.stopForTask(this);
        if (playbackOwner.get() == this) playbackOwner.clear();
        stopReduceMotionObserver();
        screenAwakeLifecycle(false);
        stopNetworkMonitor();
        if (removeBack != null) { removeBack.run(); removeBack = null; }
        super.onDestroy(); // joins the Rust activity thread after its final save
        if (resetProcess) {
            // Native AndroidApp, wake and egui context are process-global.
            // A removed task must relaunch with fresh native ownership.
            android.os.Process.killProcess(android.os.Process.myPid());
        }
    }

    private static final int MICROPHONE = 102;
    private static native void microphoneDone(int allowed);

    public void microphone() {
        runOnUiThread(() -> {
            String permission = android.Manifest.permission.RECORD_AUDIO;
            if (checkSelfPermission(permission) == android.content.pm.PackageManager.PERMISSION_GRANTED) {
                microphoneDone(1);
            } else {
                requestPermissions(new String[]{permission}, MICROPHONE);
            }
        });
    }

    @Override public void onRequestPermissionsResult(int request, String[] permissions, int[] results) {
        super.onRequestPermissionsResult(request, permissions, results);
        if (request == MICROPHONE) {
            microphoneDone(results.length == 1 &&
                    results[0] == android.content.pm.PackageManager.PERMISSION_GRANTED ? 1 : 0);
        }
    }

    private static final int DOCUMENT = 101;
    private static native void documentDone(int result);
    private String operation;
    private File file;

    public void openLink(String url) {
        startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(url))
                .addCategory(Intent.CATEGORY_BROWSABLE));
    }

    public void playback(String title, String artist, long duration, long position, int state,
                         long artworkRevision, byte[] artwork) {
        // Rust publishes from its native thread. Recheck and perform all
        // service starts on the same main-thread queue as task removal.
        runOnUiThread(() -> {
            if (!isPlaybackTaskOpen() || isDestroyed() || playbackOwner.get() != this) return;
            Intent update = new Intent(this, PlaybackService.class);
            if (state < 0) {
                PlaybackService.clearArtwork();
                stopService(update);
                return;
            }
            // Only a revision travels through Binder. The bounded compressed
            // thumbnail remains process-local and is never fetched by Java.
            PlaybackService.cacheArtwork(artworkRevision, artwork);
            update.putExtra("title", title).putExtra("artist", artist).putExtra("duration", duration)
                  .putExtra("position", position).putExtra("playing", state == 1)
                  .putExtra("artworkRevision", artworkRevision);
            if (state == 1) PlaybackService.startPlaybackForeground(this, update);
            else if (PlaybackService.running) {
                try { startService(update); }
                catch (IllegalStateException | SecurityException unavailable) {
                    android.util.Log.w("Vyn", "Media service update unavailable");
                }
            }
        });
    }

    private static String exportType(String path) {
        String extension = path.substring(path.lastIndexOf('.') + 1).toLowerCase(java.util.Locale.ROOT);
        if (extension.equals("csv")) return "text/csv";
        if (extension.equals("json")) return "application/json";
        if (extension.equals("m4a")) return "audio/mp4";
        if (extension.equals("opus")) return "audio/ogg";
        String mime = android.webkit.MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension);
        return mime == null ? "application/octet-stream" : mime;
    }

    private static boolean isAudioDocument(String kind) {
        return kind.equals("audio") || kind.equals("audio-single");
    }

    public void document(String kind, String path) {
        runOnUiThread(() -> {
            boolean save = kind.equals("export");
            operation = kind;
            file = new File(path);
            Intent picker = new Intent(save ? Intent.ACTION_CREATE_DOCUMENT : Intent.ACTION_OPEN_DOCUMENT);
            picker.addCategory(Intent.CATEGORY_OPENABLE);
            if (save) picker.putExtra(Intent.EXTRA_TITLE, file.getName());
            picker.setType(save ? exportType(path)
                    : kind.equals("picture") ? "image/*" : isAudioDocument(kind) ? "audio/*" : "*/*");
            if (kind.equals("audio")) picker.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true);
            try {
                startActivityForResult(picker, DOCUMENT);
            } catch (RuntimeException e) {
                operation = null;
                documentDone(-1);
            }
        });
    }

    @Override protected void onActivityResult(int request, int result, Intent data) {
        super.onActivityResult(request, result, data);
        if (request == YOUTUBE_CONSENT && GoogleSdk.TYPE != null) {
            try {
                GoogleSdk.TYPE.getMethod("consentResult", PlayerActivity.class, int.class, Intent.class)
                    .invoke(null, this, result, data);
            } catch (ReflectiveOperationException | LinkageError unavailable) {
                // No SDK in the base package.
            }
            return;
        }
        if (request != DOCUMENT || operation == null) return;
        String kind = operation;
        File local = file;
        operation = null;
        if (result != RESULT_OK) { documentDone(0); return; }
        new Thread(() -> {
            try {
                if (data == null) throw new IOException();
                if (isAudioDocument(kind)) {
                    ClipData clips = data.getClipData();
                    int count = clips == null ? 1 : clips.getItemCount();
                    if (count == 0) throw new IOException();
                    for (int i = 0; i < count; ++i) {
                        Uri uri = clips == null ? data.getData() : clips.getItemAt(i).getUri();
                        copy(kind, uri, new File(local, Integer.toString(i)));
                    }
                } else {
                    copy(kind, data.getData(), local);
                }
            } catch (IOException | RuntimeException e) {
                documentDone(-1);
                return;
            }
            documentDone(1);
        }, "document").start();
    }

    private void copy(String kind, Uri uri, File local) throws IOException {
        if (uri == null || !"content".equals(uri.getScheme())) throw new IOException();
        boolean save = kind.equals("export");
        if (isAudioDocument(kind)) {
            String[] columns = {OpenableColumns.DISPLAY_NAME};
            try (Cursor cursor = getContentResolver().query(uri, columns, null, null, null)) {
                if (cursor == null || !cursor.moveToFirst()) throw new IOException();
                String name = cursor.getString(0);
                if (name == null || name.isEmpty() || name.equals(".") || name.equals("..")
                        || !new File(name).getName().equals(name) || !local.mkdir()) throw new IOException();
                local = new File(local, name);
            }
        }
        long limit = save ? Long.MAX_VALUE : (isAudioDocument(kind) ? 300 :
                kind.equals("picture") ? 24 : kind.equals("lyrics") ? 2 : 1) * 1024L * 1024;
        try (InputStream in = save ? new FileInputStream(local) : getContentResolver().openInputStream(uri);
             OutputStream out = save ? getContentResolver().openOutputStream(uri, "wt") : new FileOutputStream(local)) {
            if (in == null || out == null) throw new IOException();
            byte[] buf = new byte[65536];
            for (int n; (n = in.read(buf)) != -1;) {
                if ((limit -= n) < 0) throw new IOException();
                out.write(buf, 0, n);
            }
        }
    }
}
