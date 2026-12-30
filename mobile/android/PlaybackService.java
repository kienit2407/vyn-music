package dev.ytmrs.mobile;

import android.app.*;
import android.content.Intent;
import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.media.MediaMetadata;
import android.media.session.MediaSession;
import android.media.session.PlaybackState;
import android.os.IBinder;

/** Rust remains the source of truth for metadata and transport. */
public final class PlaybackService extends Service {
    static volatile boolean running;
    // Activity and Service lifecycle callbacks run on the Android main thread.
    private static PlaybackService instance;
    private static int pendingForegroundStarts;
    private static final String FOREGROUND_REQUEST = "foregroundRequest";
    private static final String CHANNEL = "playback";
    private static final int ID = 1;
    private static final int MAX_BYTES = 2 * 1024 * 1024;
    private static final int MAX_EDGE = 256;
    private static final String CONTROL = "dev.ytmrs.mobile.MEDIA_CONTROL";
    private Intent lastUpdate;
    private static native boolean control(int action, long at);
    private MediaSession session;
    private Bitmap artwork;
    private long artworkRevision = Long.MIN_VALUE;
    private static long cachedRevision = Long.MIN_VALUE;
    private static byte[] cachedArtwork;

    static synchronized void cacheArtwork(long revision, byte[] bytes) {
        if (revision <= cachedRevision) return;
        cachedRevision = revision;
        cachedArtwork = bytes != null && bytes.length > 0 && bytes.length <= MAX_BYTES ? bytes : null;
    }

    static synchronized void clearArtwork() {
        cachedRevision = Long.MIN_VALUE;
        cachedArtwork = null;
    }

    private static synchronized byte[] artworkFor(long revision) {
        return cachedRevision == revision ? cachedArtwork : null;
    }

    // Size-query before allocation; bound both decoded size and Binder metadata.
    private static Bitmap decodeArtwork(byte[] bytes) {
        if (bytes == null) return null;
        try {
            BitmapFactory.Options options = new BitmapFactory.Options();
            options.inJustDecodeBounds = true;
            BitmapFactory.decodeByteArray(bytes, 0, bytes.length, options);
            if (options.outWidth <= 0 || options.outHeight <= 0
                    || options.outWidth > 8192 || options.outHeight > 8192) return null;
            int edge = Math.max(options.outWidth, options.outHeight);
            options.inJustDecodeBounds = false;
            options.inSampleSize = 1;
            while (edge / options.inSampleSize > MAX_EDGE * 2) options.inSampleSize *= 2;
            Bitmap decoded = BitmapFactory.decodeByteArray(bytes, 0, bytes.length, options);
            if (decoded == null) return null;
            int w = decoded.getWidth(), h = decoded.getHeight();
            int largest = Math.max(w,h);
            if (largest <= MAX_EDGE) return decoded;
            Bitmap resized = Bitmap.createScaledBitmap(decoded,
                    Math.max(1,w*MAX_EDGE/largest),Math.max(1,h*MAX_EDGE/largest),true);
            if (resized != decoded) decoded.recycle();
            return resized;
        } catch (RuntimeException | OutOfMemoryError malformed) {
            return null;
        }
    }

    @Override public IBinder onBind(Intent intent) { return null; }

    static void startPlaybackForeground(Context context, Intent update) {
        pendingForegroundStarts++;
        try {
            context.startForegroundService(update.putExtra(FOREGROUND_REQUEST, true));
        } catch (IllegalStateException | SecurityException unavailable) {
            pendingForegroundStarts--;
            android.util.Log.w("Vyn", "Media service start unavailable");
        }
    }

    private void makeChannel() {
        getSystemService(NotificationManager.class).createNotificationChannel(
                new NotificationChannel(CHANNEL, getApplicationInfo().loadLabel(getPackageManager()),
                        NotificationManager.IMPORTANCE_LOW));
    }

    // A foreground start accepted by the OS before the close must still
    // meet the foreground-service contract, even if the task has since gone.
    // Do not expose old track metadata, actions or a MediaSession.
    private void acknowledgeClosingForegroundStart() {
        makeChannel();
        int small = getResources().getIdentifier("ic_stat_vyn","drawable",getPackageName());
        Notification notification = new Notification.Builder(this, CHANNEL)
                .setSmallIcon(small != 0 ? small : android.R.drawable.ic_media_play)
                .setContentTitle(getApplicationInfo().loadLabel(getPackageManager()))
                .setOnlyAlertOnce(true).setLocalOnly(true).build();
        try { startForeground(ID, notification); }
        catch (IllegalStateException | SecurityException unavailable) {
            android.util.Log.w("Vyn", "Closing media service foreground start unavailable");
        }
    }

    @Override public void onCreate() {
        super.onCreate();
        instance = this;
        if (!PlayerActivity.isPlaybackTaskOpen()) return;
        makeChannel();
        session = new MediaSession(this, CHANNEL);
        session.setCallback(new MediaSession.Callback() {
            @Override public void onPlay() { transport(true); }
            @Override public void onPause() { transport(false); }
            @Override public void onSkipToNext() { dispatch(3, 0); }
            @Override public void onSkipToPrevious() { dispatch(4, 0); }
            @Override public void onSeekTo(long at) { dispatch(5, at); }
        });
        session.setSessionActivity(openPlayer());
        running = true;
    }

    @Override public int onStartCommand(Intent intent, int flags, int startId) {
        boolean foregroundRequest = intent != null && intent.getBooleanExtra(FOREGROUND_REQUEST, false);
        if (foregroundRequest && pendingForegroundStarts > 0) pendingForegroundStarts--;
        if (!PlayerActivity.isPlaybackTaskOpen() || session == null || intent == null) {
            if (foregroundRequest) acknowledgeClosingForegroundStart();
            dismiss();
            stopSelf(startId);
            return START_NOT_STICKY;
        }
        if (CONTROL.equals(intent.getAction())) {
            if (lastUpdate != null) {
                int action = intent.getIntExtra("action",0);
                if (action == 1 || action == 2) transport(action == 1);
                else if (action == 3 || action == 4) dispatch(action,0);
            }
        } else if (intent.hasExtra("playing")) {
            publish(intent);
        }
        return START_NOT_STICKY;
    }

    // Reject callbacks already queued when the player task was removed.
    private boolean dispatch(int action, long at) {
        return PlayerActivity.isPlaybackTaskOpen() && session != null && lastUpdate != null
                && control(action, at);
    }

    // Only mirror commands acknowledged by the direct Rust audio path.
    private void transport(boolean play) {
        if (!dispatch(play ? 1 : 2, 0)) return;
        PlaybackState state = session.getController().getPlaybackState();
        if (state == null) return;
        long position = state.getPosition();
        if (state.getState() == PlaybackState.STATE_PLAYING) {
            position += android.os.SystemClock.elapsedRealtime() - state.getLastPositionUpdateTime();
        }
        long duration = lastUpdate.getLongExtra("duration",-1);
        if (duration >= 0) position = Math.min(position,duration);
        publish(lastUpdate.putExtra("playing", play).putExtra("position", Math.max(0,position)));
    }

    private PendingIntent openPlayer() {
        return PendingIntent.getActivity(this,0,new Intent(this,PlayerActivity.class),
                PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
    }

    private Notification.Action transportAction(int action,int icon,String label) {
        Intent command = new Intent(this,PlaybackService.class).setAction(CONTROL)
                .putExtra("action",action);
        PendingIntent pending=PendingIntent.getService(this,action,command,
                PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
        return new Notification.Action.Builder(icon,label,pending).build();
    }

    private void publish(Intent intent) {
        if (!PlayerActivity.isPlaybackTaskOpen() || session == null) return;
        long revision = intent.getLongExtra("artworkRevision",Long.MIN_VALUE);
        if (revision < artworkRevision) return; // older queued track update
        if (revision != artworkRevision) {
            artworkRevision = revision;
            artwork = decodeArtwork(artworkFor(revision)); // null clears old art
        }
        lastUpdate = intent;
        boolean playing = intent.getBooleanExtra("playing", false);
        String title = intent.getStringExtra("title");
        String artist = intent.getStringExtra("artist");
        MediaMetadata.Builder metadata = new MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE,title)
                .putString(MediaMetadata.METADATA_KEY_ARTIST,artist)
                .putLong(MediaMetadata.METADATA_KEY_DURATION,intent.getLongExtra("duration",-1));
        if (artwork != null) {
            metadata.putBitmap(MediaMetadata.METADATA_KEY_ART, artwork)
                    .putBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART, artwork);
        }
        session.setMetadata(metadata.build());
        session.setPlaybackState(new PlaybackState.Builder()
                .setActions(PlaybackState.ACTION_PLAY_PAUSE | PlaybackState.ACTION_PLAY |
                        PlaybackState.ACTION_PAUSE | PlaybackState.ACTION_SKIP_TO_NEXT |
                        PlaybackState.ACTION_SKIP_TO_PREVIOUS | PlaybackState.ACTION_SEEK_TO)
                .setState(playing ? PlaybackState.STATE_PLAYING : PlaybackState.STATE_PAUSED,
                        intent.getLongExtra("position",0),playing ? 1f : 0f).build());
        session.setActive(true);
        boolean vi = "vi".equals(getResources().getConfiguration().getLocales().get(0).getLanguage());
        int small = getResources().getIdentifier("ic_stat_vyn","drawable",getPackageName());
        Notification.Builder builder = new Notification.Builder(this,CHANNEL)
                .setContentTitle(title).setContentText(artist)
                .setSmallIcon(small != 0 ? small : android.R.drawable.ic_media_play)
                .setContentIntent(openPlayer()).setOnlyAlertOnce(true)
                .setOngoing(playing)
                .addAction(transportAction(4,android.R.drawable.ic_media_previous,vi?"Bài trước":"Previous"))
                .addAction(transportAction(playing?2:1,
                        playing?android.R.drawable.ic_media_pause:android.R.drawable.ic_media_play,
                        playing?(vi?"Tạm dừng":"Pause"):(vi?"Phát":"Play")))
                .addAction(transportAction(3,android.R.drawable.ic_media_next,vi?"Bài tiếp theo":"Next"))
                .setStyle(new Notification.MediaStyle().setMediaSession(session.getSessionToken())
                        .setShowActionsInCompactView(0,1,2));
        if (artwork != null) builder.setLargeIcon(artwork);
        Notification notification = builder.build();
        if (playing) {
            startForeground(ID,notification);
        } else {
            // A paused existing session remains visible and resumable instead
            // of disappearing from Quick Settings' media carousel.
            stopForeground(STOP_FOREGROUND_DETACH);
            getSystemService(NotificationManager.class).notify(ID,notification);
        }
    }

    // A swipe removes the real player task, not the no-history launcher
    // trampoline. This is independent of Home/lock and normal Service stop.
    @Override public void onTaskRemoved(Intent rootIntent) {
        if (rootIntent != null && rootIntent.getComponent() != null
                && PlayerActivity.class.getName().equals(rootIntent.getComponent().getClassName())) {
            if (PlayerActivity.closeRemovedPlayerTask(this)) stopForTask(this);
        }
        super.onTaskRemoved(rootIntent);
    }

    static void stopForTask(Context context) {
        clearArtwork();
        if (instance != null) instance.dismiss();
        // Do not cancel a pending accepted foreground start before it can
        // acknowledge the OS contract; its onStartCommand dismisses and stops.
        if (pendingForegroundStarts == 0)
            context.stopService(new Intent(context, PlaybackService.class));
        context.getSystemService(NotificationManager.class).cancel(ID);
    }

    private void dismiss() {
        running = false;
        lastUpdate = null;
        artwork = null;
        if (session != null) {
            session.setPlaybackState(new PlaybackState.Builder()
                    .setState(PlaybackState.STATE_STOPPED, 0, 0f).build());
            session.setActive(false);
            session.release();
            session = null;
        }
        stopForeground(STOP_FOREGROUND_REMOVE);
        getSystemService(NotificationManager.class).cancel(ID);
        // Old notification PendingIntents must not resurrect a closed session.
        for (int action = 1; action <= 4; action++) {
            PendingIntent pending = PendingIntent.getService(this, action,
                    new Intent(this, PlaybackService.class).setAction(CONTROL),
                    PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_NO_CREATE);
            if (pending != null) pending.cancel();
        }
    }

    @Override public void onDestroy() {
        dismiss();
        if (instance == this) instance = null;
        super.onDestroy();
    }
}
