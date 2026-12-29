package com.mixferry.mixferry

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "com.mixferry.mixferry/media_service"
    private var channel: MethodChannel? = null
    private var shareChannel: MethodChannel? = null

    /** Text that another app shared before Flutter was ready to take it. */
    private var sharedText: String? = null
    private var flutterListens = false

    override fun onCreate(savedInstanceState: Bundle?) {
        // After a rotation, or from the list of recent apps, Android gives the same intent again.
        val isOld = (intent?.flags ?: 0) and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (savedInstanceState == null && !isOld) sharedText = textOf(intent)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val text = textOf(intent) ?: return
        if (flutterListens) shareChannel?.invokeMethod("shared", text) else sharedText = text
    }

    private fun textOf(intent: Intent?): String? =
        if (intent?.action == Intent.ACTION_SEND && intent.type == "text/plain") {
            intent.getStringExtra(Intent.EXTRA_TEXT)
        } else {
            null
        }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine
            .platformViewsController
            .registry
            .registerViewFactory(
                "com.mixferry.mixferry/youtube_webview",
                BackgroundYouTubeFactory(flutterEngine.dartExecutor.binaryMessenger)
            )

        shareChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.mixferry.mixferry/share"
        ).apply {
            setMethodCallHandler { call, result ->
                if (call.method == "take") {
                    flutterListens = true
                    result.success(sharedText)
                    sharedText = null
                } else {
                    result.notImplemented()
                }
            }
        }

        val methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        channel = methodChannel

        MediaPlaybackService.onRemoteAction = { action ->
            runOnUiThread {
                channel?.invokeMethod("onAction", action)
            }
        }

        methodChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "update" -> {
                    requestNotificationPermissionIfNeeded()
                    val title = call.argument<String>("title") ?: "Mixferry"
                    val artist = call.argument<String>("artist") ?: ""
                    val album = call.argument<String>("album") ?: ""
                    val imageUrl = call.argument<String>("imageUrl") ?: ""
                    val playing = call.argument<Boolean>("playing") ?: false
                    val intent = Intent(this, MediaPlaybackService::class.java).apply {
                        action = MediaPlaybackService.ACTION_UPDATE
                        putExtra(MediaPlaybackService.EXTRA_TITLE, title)
                        putExtra(MediaPlaybackService.EXTRA_ARTIST, artist)
                        putExtra(MediaPlaybackService.EXTRA_ALBUM, album)
                        putExtra(MediaPlaybackService.EXTRA_IMAGE_URL, imageUrl)
                        putExtra(MediaPlaybackService.EXTRA_PLAYING, playing)
                    }
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        startForegroundService(intent)
                    } else {
                        startService(intent)
                    }
                    result.success(null)
                }
                "stop" -> {
                    val intent = Intent(this, MediaPlaybackService::class.java).apply {
                        action = MediaPlaybackService.ACTION_STOP
                    }
                    startService(intent)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun requestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.POST_NOTIFICATIONS
            ) == PackageManager.PERMISSION_GRANTED
            if (!granted) {
                ActivityCompat.requestPermissions(
                    this,
                    arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                    100
                )
            }
        }
    }

    override fun onDestroy() {
        MediaPlaybackService.onRemoteAction = null
        super.onDestroy()
    }
}
