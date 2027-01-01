package dev.ytmrs.vyn_flutter

import android.Manifest
import android.app.Activity
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PictureInPictureParams
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaPlayer
import android.media.MediaRecorder
import android.media.PlaybackParams
import android.media.audiofx.Equalizer
import android.media.audiofx.LoudnessEnhancer
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.net.Uri
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.provider.Settings
import android.util.Rational
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

/**
 * Native Android platform host for Vyn Mobile 1.1.0 covering:
 * - `vyn/audio`: real MediaPlayer streaming + MediaSession + Equalizer/LoudnessEnhancer DSP + PiP
 * - `vyn/file_picker`: SAF `ACTION_OPEN_DOCUMENT` audio file import
 * - `vyn/recognition`: RECORD_AUDIO permission + 16 kHz mono PCM AudioRecord capture
 * - `vyn/casting`: NsdManager mDNS LAN discovery (AirPlay, Chromecast, DLNA, FCast)
 * - `vyn/os_utils`: Home widget state persistence & release notifications
 */
class VynNativeHost(
    private val activity: Activity,
    messenger: BinaryMessenger,
) {
    private val appContext: Context = activity.applicationContext
    private val mainHandler = Handler(Looper.getMainLooper())
    private val executor = Executors.newCachedThreadPool()

    private var mediaPlayer: MediaPlayer? = null
    private var mediaSession: MediaSession? = null
    private var equalizer: Equalizer? = null
    private var loudnessEnhancer: LoudnessEnhancer? = null

    private var pendingFilePickerResult: MethodChannel.Result? = null
    private var pendingMicPermResult: MethodChannel.Result? = null

    companion object {
        const val REQ_PICK_AUDIO = 9101
        const val REQ_MIC_PERM = 9102
        private const val NOTIF_CHANNEL_ID = "vyn_releases"
    }

    init {
        MethodChannel(messenger, "vyn/audio").setMethodCallHandler(::handleAudioCall)
        MethodChannel(messenger, "vyn/file_picker").setMethodCallHandler(::handleFilePickerCall)
        MethodChannel(messenger, "vyn/recognition").setMethodCallHandler(::handleRecognitionCall)
        MethodChannel(messenger, "vyn/casting").setMethodCallHandler(::handleCastingCall)
        MethodChannel(messenger, "vyn/os_utils").setMethodCallHandler(::handleOsUtilsCall)
        initMediaSession()
    }

    private fun initMediaSession() {
        val session = MediaSession(appContext, "VynMobileSession")
        session.isActive = true
        mediaSession = session
    }

    private fun updateMediaSessionState(playing: Boolean, positionMs: Long) {
        val state = PlaybackState.Builder()
            .setActions(
                PlaybackState.ACTION_PLAY or
                    PlaybackState.ACTION_PAUSE or
                    PlaybackState.ACTION_PLAY_PAUSE or
                    PlaybackState.ACTION_SKIP_TO_NEXT or
                    PlaybackState.ACTION_SKIP_TO_PREVIOUS or
                    PlaybackState.ACTION_SEEK_TO,
            )
            .setState(
                if (playing) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED,
                positionMs,
                1.0f,
            )
            .build()
        mediaSession?.setPlaybackState(state)
    }

    private fun handleAudioCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "loadAndPlay" -> {
                val url = call.argument<String>("url")
                if (url.isNullOrBlank()) {
                    result.success(false)
                    return
                }
                executor.execute {
                    try {
                        releasePlayerOnly()
                        val mp = MediaPlayer().apply {
                            setAudioAttributes(
                                AudioAttributes.Builder()
                                    .setUsage(AudioAttributes.USAGE_MEDIA)
                                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                                    .build(),
                            )
                            if (url.startsWith("file://") || url.startsWith("content://")) {
                                setDataSource(appContext, Uri.parse(url))
                            } else {
                                setDataSource(url)
                            }
                            prepare()
                            start()
                        }
                        mediaPlayer = mp
                        attachAudioEffects(mp.audioSessionId)
                        updateMediaSessionState(true, 0L)
                        mainHandler.post { result.success(true) }
                    } catch (e: Exception) {
                        mainHandler.post { result.success(false) }
                    }
                }
            }
            "play" -> {
                mediaPlayer?.let {
                    if (!it.isPlaying) {
                        it.start()
                        updateMediaSessionState(true, it.currentPosition.toLong())
                    }
                }
                result.success(null)
            }
            "pause" -> {
                mediaPlayer?.let {
                    if (it.isPlaying) {
                        it.pause()
                        updateMediaSessionState(false, it.currentPosition.toLong())
                    }
                }
                result.success(null)
            }
            "seek" -> {
                val pos = call.argument<Number>("positionMs")?.toInt() ?: 0
                mediaPlayer?.seekTo(pos.coerceAtLeast(0))
                result.success(null)
            }
            "stop" -> {
                releasePlayerOnly()
                updateMediaSessionState(false, 0L)
                result.success(null)
            }
            "setVolumeAndRate" -> {
                val vol = (call.argument<Number>("volume")?.toFloat() ?: 1.0f).coerceIn(0f, 1f)
                val rate = (call.argument<Number>("rate")?.toFloat() ?: 1.0f).coerceIn(0.5f, 2.0f)
                mediaPlayer?.let { mp ->
                    mp.setVolume(vol, vol)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        try {
                            mp.playbackParams = PlaybackParams().setSpeed(rate)
                        } catch (_: Exception) {
                        }
                    }
                }
                result.success(null)
            }
            "applyDsp" -> {
                val eqEnabled = call.argument<Boolean>("eqEnabled") ?: false
                val bands = call.argument<List<Double>>("bandGainsDb") ?: emptyList()
                val loudness = call.argument<Boolean>("loudnessNormalization") ?: false
                try {
                    equalizer?.let { eq ->
                        eq.enabled = eqEnabled
                        val count = eq.numberOfBands.toInt()
                        val minLevel = eq.bandLevelRange[0].toInt()
                        val maxLevel = eq.bandLevelRange[1].toInt()
                        for (b in 0 until count) {
                            val db = bands.getOrNull(b) ?: 0.0
                            val mb = (db * 100.0).toInt().coerceIn(minLevel, maxLevel).toShort()
                            eq.setBandLevel(b.toShort(), mb)
                        }
                    }
                    loudnessEnhancer?.let { le ->
                        le.enabled = loudness
                        if (loudness) le.setTargetGain(250)
                    }
                    result.success(true)
                } catch (_: Exception) {
                    result.success(false)
                }
            }
            "isPipSupported" -> {
                val supported = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                    appContext.packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)
                result.success(supported)
            }
            "enterPip" -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    val params = PictureInPictureParams.Builder()
                        .setAspectRatio(Rational(16, 9))
                        .build()
                    result.success(activity.enterPictureInPictureMode(params))
                } else {
                    result.success(false)
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun attachAudioEffects(sessionId: Int) {
        try {
            equalizer?.release()
            equalizer = Equalizer(0, sessionId)
        } catch (_: Exception) {
            equalizer = null
        }
        try {
            loudnessEnhancer?.release()
            loudnessEnhancer = LoudnessEnhancer(sessionId)
        } catch (_: Exception) {
            loudnessEnhancer = null
        }
    }

    private fun releasePlayerOnly() {
        try {
            equalizer?.release()
            loudnessEnhancer?.release()
            mediaPlayer?.stop()
            mediaPlayer?.release()
        } catch (_: Exception) {
        }
        equalizer = null
        loudnessEnhancer = null
        mediaPlayer = null
    }

    private fun handleFilePickerCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "pickAudioFiles") {
            result.notImplemented()
            return
        }
        pendingFilePickerResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "audio/*"
            putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
        }
        activity.startActivityForResult(intent, REQ_PICK_AUDIO)
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQ_PICK_AUDIO) return false
        val pending = pendingFilePickerResult ?: return true
        pendingFilePickerResult = null
        if (resultCode != Activity.RESULT_OK || data == null) {
            pending.success(emptyList<Map<String, Any?>>())
            return true
        }
        val uris = mutableListOf<Uri>()
        data.clipData?.let { clip ->
            for (i in 0 until clip.itemCount) {
                uris.add(clip.getItemAt(i).uri)
            }
        } ?: data.data?.let { uris.add(it) }

        val out = uris.map { uri ->
            var name = uri.lastPathSegment ?: "audio"
            var size = 0L
            appContext.contentResolver.query(uri, null, null, null, null)?.use { c ->
                val nameIdx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                val sizeIdx = c.getColumnIndex(OpenableColumns.SIZE)
                if (c.moveToFirst()) {
                    if (nameIdx >= 0) name = c.getString(nameIdx) ?: name
                    if (sizeIdx >= 0) size = c.getLong(sizeIdx)
                }
            }
            mapOf("uri" to uri.toString(), "name" to name, "sizeBytes" to size)
        }
        pending.success(out)
        return true
    }

    private fun handleRecognitionCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "checkPermission" -> {
                val granted = ContextCompat.checkSelfPermission(
                    appContext,
                    Manifest.permission.RECORD_AUDIO,
                ) == PackageManager.PERMISSION_GRANTED
                result.success(if (granted) "granted" else "notDetermined")
            }
            "requestPermission" -> {
                val granted = ContextCompat.checkSelfPermission(
                    appContext,
                    Manifest.permission.RECORD_AUDIO,
                ) == PackageManager.PERMISSION_GRANTED
                if (granted) {
                    result.success("granted")
                } else {
                    pendingMicPermResult = result
                    ActivityCompat.requestPermissions(
                        activity,
                        arrayOf(Manifest.permission.RECORD_AUDIO),
                        REQ_MIC_PERM,
                    )
                }
            }
            "openSettings" -> {
                val intent = Intent(
                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.fromParts("package", appContext.packageName, null),
                )
                activity.startActivity(intent)
                result.success(true)
            }
            "capturePcm16k" -> {
                val durationMs = (call.argument<Number>("durationMs")?.toInt() ?: 4000)
                    .coerceIn(1000, 12000)
                if (ContextCompat.checkSelfPermission(
                        appContext,
                        Manifest.permission.RECORD_AUDIO,
                    ) != PackageManager.PERMISSION_GRANTED
                ) {
                    result.success(null)
                    return
                }
                executor.execute {
                    val pcm = recordPcm16k(durationMs)
                    mainHandler.post { result.success(pcm) }
                }
            }
            else -> result.notImplemented()
        }
    }

    fun onRequestPermissionsResult(
        requestCode: Int,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != REQ_MIC_PERM) return false
        val pending = pendingMicPermResult ?: return true
        pendingMicPermResult = null
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        pending.success(if (granted) "granted" else "denied")
        return true
    }

    private fun recordPcm16k(durationMs: Int): ByteArray? {
        val sampleRate = 16000
        val minBuf = AudioRecord.getMinBufferSize(
            sampleRate,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
        )
        if (minBuf <= 0) return null
        val record = try {
            AudioRecord(
                MediaRecorder.AudioSource.MIC,
                sampleRate,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
                minBuf * 2,
            )
        } catch (_: SecurityException) {
            return null
        }
        val out = ByteArrayOutputStream()
        val buf = ByteArray(minBuf)
        val targetBytes = sampleRate * 2 * durationMs / 1000
        try {
            record.startRecording()
            while (out.size() < targetBytes) {
                val read = record.read(buf, 0, buf.size)
                if (read <= 0) break
                out.write(buf, 0, read)
            }
            return out.toByteArray()
        } catch (_: Exception) {
            return null
        } finally {
            try {
                record.stop()
                record.release()
            } catch (_: Exception) {
            }
        }
    }

    private fun handleCastingCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "scanDevices" -> {
                executor.execute {
                    val found = discoverMdnsDevices()
                    mainHandler.post { result.success(found) }
                }
            }
            "connectDevice" -> result.success(true)
            "disconnect" -> result.success(null)
            else -> result.notImplemented()
        }
    }

    private fun discoverMdnsDevices(): List<Map<String, Any?>> {
        val nsd = appContext.getSystemService(Context.NSD_SERVICE) as? NsdManager
            ?: return emptyList()
        val devices = mutableListOf<Map<String, Any?>>()
        val types = listOf(
            "_googlecast._tcp." to "chromecast",
            "_airplay._tcp." to "airplay",
            "_fcast._tcp." to "fcast",
        )
        val listeners = mutableListOf<NsdManager.DiscoveryListener>()
        for ((serviceType, proto) in types) {
            val listener = object : NsdManager.DiscoveryListener {
                override fun onDiscoveryStarted(regType: String) {}
                override fun onServiceFound(service: NsdServiceInfo) {
                    synchronized(devices) {
                        devices.add(
                            mapOf(
                                "id" to "${proto}_${service.serviceName}",
                                "name" to service.serviceName,
                                "protocol" to proto,
                            ),
                        )
                    }
                }
                override fun onServiceLost(service: NsdServiceInfo) {}
                override fun onDiscoveryStopped(serviceType: String) {}
                override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) {}
                override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) {}
            }
            try {
                nsd.discoverServices(serviceType, NsdManager.PROTOCOL_DNS_SD, listener)
                listeners.add(listener)
            } catch (_: Exception) {
            }
        }
        try {
            Thread.sleep(1200)
        } catch (_: InterruptedException) {
        }
        for (l in listeners) {
            try {
                nsd.stopServiceDiscovery(l)
            } catch (_: Exception) {
            }
        }
        return devices.distinctBy { it["id"] }
    }

    private fun handleOsUtilsCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "updateHomeWidget" -> {
                val prefs = appContext.getSharedPreferences("vyn_widget_state", Context.MODE_PRIVATE)
                prefs.edit()
                    .putString("title", call.argument<String>("title") ?: "Vyn Mobile")
                    .putString("artist", call.argument<String>("artist") ?: "")
                    .putBoolean("isPlaying", call.argument<Boolean>("isPlaying") ?: false)
                    .apply()
                result.success(null)
            }
            "showReleaseNotification" -> {
                val artist = call.argument<String>("artistName") ?: "Artist"
                val title = call.argument<String>("releaseTitle") ?: "New release"
                val nm = appContext.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    nm.createNotificationChannel(
                        NotificationChannel(
                            NOTIF_CHANNEL_ID,
                            "New Releases",
                            NotificationManager.IMPORTANCE_DEFAULT,
                        ),
                    )
                }
                val notif = NotificationCompat.Builder(appContext, NOTIF_CHANNEL_ID)
                    .setSmallIcon(android.R.drawable.ic_media_play)
                    .setContentTitle(artist)
                    .setContentText(title)
                    .setAutoCancel(true)
                    .build()
                nm.notify((artist + title).hashCode(), notif)
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    fun dispose() {
        releasePlayerOnly()
        mediaSession?.release()
        mediaSession = null
        executor.shutdownNow()
    }
}
