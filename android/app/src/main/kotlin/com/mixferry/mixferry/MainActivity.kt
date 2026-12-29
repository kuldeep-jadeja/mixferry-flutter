package com.mixferry.mixferry

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "com.mixferry.mixferry/media_service"
    private var channel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine
            .platformViewsController
            .registry
            .registerViewFactory(
                "com.mixferry.mixferry/youtube_webview",
                BackgroundYouTubeFactory(flutterEngine.dartExecutor.binaryMessenger)
            )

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
