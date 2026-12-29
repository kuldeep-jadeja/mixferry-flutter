package com.mixferry.mixferry

import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.net.Uri
import android.view.View
import android.webkit.JavascriptInterface
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

class BackgroundYouTubeFactory(private val messenger: BinaryMessenger) :
    PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val params = args as? Map<*, *>
        val html = params?.get("html") as? String ?: ""
        val baseUrl = params?.get("baseUrl") as? String ?: "https://com.mixferry.mixferry"
        return BackgroundYouTubeView(context, messenger, viewId, html, baseUrl)
    }
}

private class AlwaysVisibleWebView(context: Context) : WebView(context) {
    override fun onWindowVisibilityChanged(visibility: Int) {
        // Keep Chromium thinking the WebView is visible so background/lock-screen audio continues.
        super.onWindowVisibilityChanged(View.VISIBLE)
    }
}

@SuppressLint("SetJavaScriptEnabled")
class BackgroundYouTubeView(
    context: Context,
    messenger: BinaryMessenger,
    viewId: Int,
    html: String,
    baseUrl: String
) : PlatformView {
    private val channel = MethodChannel(messenger, "com.mixferry.mixferry/youtube_webview_$viewId")
    private val webView: AlwaysVisibleWebView = AlwaysVisibleWebView(context).apply {
        setBackgroundColor(Color.BLACK)
        settings.javaScriptEnabled = true
        settings.domStorageEnabled = true
        settings.mediaPlaybackRequiresUserGesture = false
        webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(
                view: WebView?,
                request: WebResourceRequest?
            ): Boolean {
                val url = request?.url?.toString() ?: return false
                if (url.startsWith(baseUrl) || url.startsWith("about:")) return false
                if (url.startsWith("https://")) {
                    val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    context.startActivity(intent)
                }
                return true
            }
        }
        addJavascriptInterface(object {
            @JavascriptInterface
            fun postMessage(event: String) {
                post { channel.invokeMethod("onEvent", event) }
            }
        }, "Mixferry")
        addJavascriptInterface(object {
            @JavascriptInterface
            fun postMessage(msg: String) {
                android.util.Log.i("flutter", "YT $msg")
            }
        }, "Log")
    }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "run" -> {
                    val script = call.arguments as? String
                    if (script != null) {
                        webView.evaluateJavascript(script, null)
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        webView.loadDataWithBaseURL(baseUrl, html, "text/html", "UTF-8", null)
    }

    override fun getView(): View = webView

    override fun dispose() {
        channel.setMethodCallHandler(null)
        webView.destroy()
    }
}
