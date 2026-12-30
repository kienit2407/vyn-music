package dev.ytmrs.mobile;

import android.app.*;
import android.content.Intent;
import android.media.MediaMetadata;
import android.media.session.MediaSession;
import android.media.session.PlaybackState;
import android.os.IBinder;

/** The Rust player remains the source of truth for metadata and transport. */
public final class PlaybackService extends Service {
    static volatile boolean running;
    private static final String CHANNEL = "playback";
    private static final int ID = 1;
    private Intent lastUpdate;
    private static native boolean control(int action, long at);
    private MediaSession session;

    @Override public IBinder onBind(Intent intent) { return null; }

    @Override public void onCreate() {
        super.onCreate();
        getSystemService(NotificationManager.class).createNotificationChannel(
                new NotificationChannel(CHANNEL, getApplicationInfo().loadLabel(getPackageManager()),
                        NotificationManager.IMPORTANCE_LOW));
        session = new MediaSession(this, CHANNEL);
        session.setCallback(new MediaSession.Callback() {
            @Override public void onPlay() { transport(true); }
            @Override public void onPause() { transport(false); }
            @Override public void onSkipToNext() { control(3, 0); }
            @Override public void onSkipToPrevious() { control(4, 0); }
            @Override public void onSeekTo(long at) { control(5, at); }
        });
        running = true;
    }

    @Override public int onStartCommand(Intent intent, int flags, int startId) {
        publish(intent);
        return START_NOT_STICKY;
    }

    // Only mirror commands acknowledged by the direct Rust audio path. Queued
    // commands (including a Jam guest's) must wait for the shared app to reply.
    private void transport(boolean play) {
        if (!control(play ? 1 : 2, 0) || lastUpdate == null) return;
        PlaybackState state = session.getController().getPlaybackState();
        if (state == null) return;
        long position = state.getPosition();
        if (state.getState() == PlaybackState.STATE_PLAYING) {
            position += android.os.SystemClock.elapsedRealtime() - state.getLastPositionUpdateTime();
        }
        publish(lastUpdate.putExtra("playing", play).putExtra("position", position));
    }

    private void publish(Intent intent) {
        lastUpdate = intent;
        boolean playing = intent.getBooleanExtra("playing", false);
        String title = intent.getStringExtra("title");
        String artist = intent.getStringExtra("artist");
        session.setMetadata(new MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE, title)
                .putString(MediaMetadata.METADATA_KEY_ARTIST, artist)
                .putLong(MediaMetadata.METADATA_KEY_DURATION, intent.getLongExtra("duration", -1))
                .build());
        session.setPlaybackState(new PlaybackState.Builder()
                .setActions(PlaybackState.ACTION_PLAY_PAUSE | PlaybackState.ACTION_PLAY |
                        PlaybackState.ACTION_PAUSE | PlaybackState.ACTION_SKIP_TO_NEXT |
                        PlaybackState.ACTION_SKIP_TO_PREVIOUS | PlaybackState.ACTION_SEEK_TO)
                .setState(playing ? PlaybackState.STATE_PLAYING : PlaybackState.STATE_PAUSED,
                        intent.getLongExtra("position", 0), playing ? 1f : 0f).build());
        session.setActive(true);
        if (playing) {
            PendingIntent open = PendingIntent.getActivity(this, 0, new Intent(this, PlayerActivity.class),
                    PendingIntent.FLAG_IMMUTABLE);
            Notification notification = new Notification.Builder(this, CHANNEL)
                    .setContentTitle(title).setContentText(artist).setSmallIcon(getApplicationInfo().icon)
                    .setContentIntent(open).setOnlyAlertOnce(true)
                    .setStyle(new Notification.MediaStyle().setMediaSession(session.getSessionToken()))
                    .build();
            startForeground(ID, notification);
        } else {
            stopForeground(STOP_FOREGROUND_REMOVE);
        }
    }

    @Override public void onDestroy() {
        running = false;
        session.release();
        super.onDestroy();
    }
}
