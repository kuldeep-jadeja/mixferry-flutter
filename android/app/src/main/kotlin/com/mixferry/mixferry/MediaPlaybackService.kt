package com.mixferry.mixferry

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

class MediaPlaybackService : Service() {

    companion object {
        const val CHANNEL_ID = "mixferry_playback"
        const val NOTIFICATION_ID = 1001

        const val ACTION_UPDATE = "com.mixferry.mixferry.ACTION_UPDATE"
        const val ACTION_PLAY = "com.mixferry.mixferry.ACTION_PLAY"
        const val ACTION_PAUSE = "com.mixferry.mixferry.ACTION_PAUSE"
        const val ACTION_NEXT = "com.mixferry.mixferry.ACTION_NEXT"
        const val ACTION_PREVIOUS = "com.mixferry.mixferry.ACTION_PREVIOUS"
        const val ACTION_STOP = "com.mixferry.mixferry.ACTION_STOP"

        const val EXTRA_TITLE = "title"
        const val EXTRA_ARTIST = "artist"
        const val EXTRA_ALBUM = "album"
        const val EXTRA_IMAGE_URL = "imageUrl"
        const val EXTRA_PLAYING = "playing"

        var onRemoteAction: ((String) -> Unit)? = null
    }

    private var mediaSession: MediaSession? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private val imageExecutor = Executors.newSingleThreadExecutor()

    private var currentTitle = "Mixferry"
    private var currentArtist = ""
    private var currentAlbum = ""
    private var currentImageUrl = ""
    private var currentArtwork: Bitmap? = null
    private var isPlaying = false

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
        val session = MediaSession(this, "MixferryMediaSession").apply {
            setCallback(object : MediaSession.Callback() {
                override fun onPlay() { onRemoteAction?.invoke("play") }
                override fun onPause() { onRemoteAction?.invoke("pause") }
                override fun onSkipToNext() { onRemoteAction?.invoke("next") }
                override fun onSkipToPrevious() { onRemoteAction?.invoke("previous") }
                override fun onStop() {
                    onRemoteAction?.invoke("pause")
                    stopSelf()
                }
            })
            isActive = true
        }
        mediaSession = session

        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Mixferry::PlaybackWakeLock").apply {
            setReferenceCounted(false)
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_UPDATE -> {
                currentTitle = intent.getStringExtra(EXTRA_TITLE) ?: currentTitle
                currentArtist = intent.getStringExtra(EXTRA_ARTIST) ?: currentArtist
                currentAlbum = intent.getStringExtra(EXTRA_ALBUM) ?: ""
                val nextImageUrl = intent.getStringExtra(EXTRA_IMAGE_URL) ?: ""
                isPlaying = intent.getBooleanExtra(EXTRA_PLAYING, isPlaying)

                if (nextImageUrl != currentImageUrl) {
                    currentImageUrl = nextImageUrl
                    currentArtwork = null
                    if (nextImageUrl.isNotEmpty()) {
                        fetchArtwork(nextImageUrl)
                    }
                }
                updateSessionAndNotification()
            }
            ACTION_PLAY -> onRemoteAction?.invoke("play")
            ACTION_PAUSE -> onRemoteAction?.invoke("pause")
            ACTION_NEXT -> onRemoteAction?.invoke("next")
            ACTION_PREVIOUS -> onRemoteAction?.invoke("previous")
            ACTION_STOP -> {
                releaseWakeLock()
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
            }
        }
        return START_NOT_STICKY
    }

    private fun fetchArtwork(url: String) {
        imageExecutor.execute {
            try {
                val conn = (URL(url).openConnection() as HttpURLConnection).apply {
                    connectTimeout = 8000
                    readTimeout = 8000
                    doInput = true
                }
                conn.connect()
                val bitmap = conn.inputStream.use { BitmapFactory.decodeStream(it) }
                conn.disconnect()
                if (bitmap != null && url == currentImageUrl) {
                    currentArtwork = bitmap
                    val mainHandler = android.os.Handler(mainLooper)
                    mainHandler.post { updateSessionAndNotification() }
                }
            } catch (_: Exception) {
                // Keep notification without artwork if fetch fails.
            }
        }
    }

    private fun updateSessionAndNotification() {
        if (isPlaying) {
            if (wakeLock?.isHeld == false) wakeLock?.acquire(60 * 60 * 1000L)
        } else {
            releaseWakeLock()
        }

        val session = mediaSession ?: return
        val metadataBuilder = MediaMetadata.Builder()
            .putString(MediaMetadata.METADATA_KEY_TITLE, currentTitle)
            .putString(MediaMetadata.METADATA_KEY_ARTIST, currentArtist)
        if (currentAlbum.isNotEmpty()) {
            metadataBuilder.putString(MediaMetadata.METADATA_KEY_ALBUM, currentAlbum)
        }
        currentArtwork?.let { bmp ->
            metadataBuilder.putBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART, bmp)
            metadataBuilder.putBitmap(MediaMetadata.METADATA_KEY_DISPLAY_ICON, bmp)
        }
        session.setMetadata(metadataBuilder.build())

        val state = if (isPlaying) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED
        val actions = PlaybackState.ACTION_PLAY or
            PlaybackState.ACTION_PAUSE or
            PlaybackState.ACTION_PLAY_PAUSE or
            PlaybackState.ACTION_SKIP_TO_NEXT or
            PlaybackState.ACTION_SKIP_TO_PREVIOUS or
            PlaybackState.ACTION_STOP
        session.setPlaybackState(
            PlaybackState.Builder()
                .setActions(actions)
                .setState(state, PlaybackState.PLAYBACK_POSITION_UNKNOWN, if (isPlaying) 1f else 0f)
                .build()
        )

        val notification = buildNotification(session)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun buildNotification(session: MediaSession): Notification {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentIntent = PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val prevAction = Notification.Action.Builder(
            android.R.drawable.ic_media_previous,
            "Previous",
            serviceIntent(ACTION_PREVIOUS, 1)
        ).build()

        val playPauseAction = if (isPlaying) {
            Notification.Action.Builder(
                android.R.drawable.ic_media_pause,
                "Pause",
                serviceIntent(ACTION_PAUSE, 2)
            ).build()
        } else {
            Notification.Action.Builder(
                android.R.drawable.ic_media_play,
                "Play",
                serviceIntent(ACTION_PLAY, 3)
            ).build()
        }

        val nextAction = Notification.Action.Builder(
            android.R.drawable.ic_media_next,
            "Next",
            serviceIntent(ACTION_NEXT, 4)
        ).build()

        val builder = Notification.Builder(this, CHANNEL_ID)
            .setContentTitle(currentTitle)
            .setContentText(currentArtist)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentIntent(contentIntent)
            .setOngoing(isPlaying)
            .addAction(prevAction)
            .addAction(playPauseAction)
            .addAction(nextAction)
            .setStyle(
                Notification.MediaStyle()
                    .setMediaSession(session.sessionToken)
                    .setShowActionsInCompactView(0, 1, 2)
            )

        if (currentAlbum.isNotEmpty()) {
            builder.setSubText(currentAlbum)
        }
        currentArtwork?.let { builder.setLargeIcon(it) }
        return builder.build()
    }

    private fun serviceIntent(action: String, requestCode: Int): PendingIntent {
        val intent = Intent(this, MediaPlaybackService::class.java).apply {
            this.action = action
        }
        return PendingIntent.getService(
            this,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Playback",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Background music playback controls"
                setShowBadge(false)
            }
            val nm = getSystemService(NotificationManager::class.java)
            nm.createNotificationChannel(channel)
        }
    }

    private fun releaseWakeLock() {
        if (wakeLock?.isHeld == true) {
            wakeLock?.release()
        }
    }

    override fun onDestroy() {
        imageExecutor.shutdownNow()
        releaseWakeLock()
        mediaSession?.isActive = false
        mediaSession?.release()
        mediaSession = null
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
