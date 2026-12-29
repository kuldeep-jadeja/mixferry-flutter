import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

enum VideoEvent { ready, ended, playing, paused, error, unavailable }

/// YouTube's IFrame player in a web view. There is one for the whole visit.
class YouTubeVideo {
  YouTubeVideo(this._onEvent, this._onTime) {
    if (_useAndroidBackgroundView) return;
    final platform = WebViewPlatform.instance is WebKitWebViewPlatform
        ? WebKitWebViewControllerCreationParams(
            allowsInlineMediaPlayback: true,
            mediaTypesRequiringUserAction: const {},
          )
        : const PlatformWebViewControllerCreationParams();
    controller = WebViewController.fromPlatformCreationParams(platform);
    unawaited(_open());
  }

  static bool get _useAndroidBackgroundView =>
      !kIsWeb && Platform.isAndroid && WebViewPlatform.instance is AndroidWebViewPlatform;

  /// YouTube wants to know which app shows the video: the app's id, written as an address.
  static const _origin = 'https://com.mixferry.mixferry';

  final void Function(VideoEvent event) _onEvent;

  /// Where the video is and how long it is, in seconds. Comes twice a second while it plays.
  final void Function(double at, double length) _onTime;

  void _onMessage(String message) {
    if (!message.startsWith('time ')) return _onEvent(VideoEvent.values.byName(message));
    final [_, at, length] = message.split(' ');
    _onTime(double.parse(at), double.parse(length));
  }

  late final WebViewController controller;
  MethodChannel? _androidChannel;

  void _attachAndroidView(int viewId) {
    final channel = MethodChannel('com.mixferry.mixferry/youtube_webview_$viewId');
    _androidChannel = channel;
    channel.setMethodCallHandler((call) async {
      if (call.method == 'onEvent' && call.arguments is String) {
        _onMessage(call.arguments as String);
      }
    });
  }

  Future<void> _open() async {
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.setBackgroundColor(Colors.black);
    if (controller.platform case final AndroidWebViewController android) {
      await android.setMediaPlaybackRequiresUserGesture(false);
    }
    await controller.addJavaScriptChannel(
      'Mixferry',
      onMessageReceived: (message) => _onMessage(message.message),
    );
    await controller.addJavaScriptChannel('Log', onMessageReceived: (m) => debugPrint('YT ${m.message}'));
    await controller.setNavigationDelegate(
      NavigationDelegate(
        onNavigationRequest: (request) {
          final isOurs = request.url.startsWith(_origin) || request.url.startsWith('about:');
          if (!request.isMainFrame || isOurs) return NavigationDecision.navigate;
          // A link in YouTube's player, such as "Watch on YouTube", opens outside.
          final uri = Uri.tryParse(request.url);
          if (uri != null && uri.scheme == 'https') {
            unawaited(launchUrl(uri, mode: LaunchMode.externalApplication));
          }
          return NavigationDecision.prevent;
        },
      ),
    );
    await controller.loadHtmlString(_page, baseUrl: _origin);
  }

  /// Starts a video. With [paused] it only gets ready, at [at] seconds.
  void load(String videoId, {double at = 0, bool paused = false}) {
    final video = jsonEncode({'videoId': videoId, 'startSeconds': at});
    _run('player.${paused ? 'cueVideoById' : 'loadVideoById'}($video)');
  }

  void seek(double seconds) => _run('player.seekTo($seconds, true)');
  void play() => _run('player.playVideo()');
  void pause() => _run('player.pauseVideo()');

  void _run(String script) {
    final androidChannel = _androidChannel;
    if (androidChannel != null) {
      unawaited(
        androidChannel.invokeMethod<void>('run', script).catchError((Object e) => debugPrint('Player: $e')),
      );
      return;
    }
    unawaited(controller.runJavaScript(script).catchError((Object e) => debugPrint('Player: $e')));
  }

  static const _page =
      '''
<!DOCTYPE html>
<html>
<head>
<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
<meta name="referrer" content="strict-origin-when-cross-origin">
<style>html, body { margin: 0; height: 100%; background: #000; overflow: hidden } #player { display: block; width: 100%; height: 100%; border: 0 }</style>
</head>
<body>
<div id="player"></div>
<script>
  try {
    Object.defineProperty(document, 'hidden', { get: function () { return false; } });
    Object.defineProperty(document, 'visibilityState', { get: function () { return 'visible'; } });
    document.addEventListener('visibilitychange', function (e) { e.stopImmediatePropagation(); }, true);
  } catch (_) {}
  var player;
  function tell(event) { Mixferry.postMessage(event); }
  function tellTime() {
    var length = player && player.getDuration ? player.getDuration() : 0;
    if (length > 0) tell('time ' + player.getCurrentTime().toFixed(1) + ' ' + length.toFixed(1));
  }
  setInterval(function () { if (player && player.getPlayerState && player.getPlayerState() === 1) tellTime(); }, 500);
  function onYouTubeIframeAPIReady() {
    player = new YT.Player('player', {
      width: '100%', height: '100%',
      playerVars: { playsinline: 1, rel: 0, origin: '$_origin' },
      events: {
        onReady: function () { tell('ready'); },
        onStateChange: function (e) {
          Log.postMessage('state ' + e.data + ' t=' + player.getCurrentTime() + ' muted=' + player.isMuted());
          var name = { 0: 'ended', 1: 'playing', 2: 'paused' }[e.data];
          if (name) tell(name);
        },
        onError: function () { tell('error'); }
      }
    });
  }
</script>
<script src="https://www.youtube.com/iframe_api" onerror="tell('unavailable')"></script>
</body>
</html>
''';
}

class YouTubeView extends StatefulWidget {
  const YouTubeView(this.video, {super.key});
  final YouTubeVideo video;

  @override
  State<YouTubeView> createState() => _YouTubeViewState();
}

class _YouTubeViewState extends State<YouTubeView> {
  @override
  void initState() {
    super.initState();
    if (!YouTubeVideo._useAndroidBackgroundView) {
      if (widget.video.controller.platform case final AndroidWebViewController android) {
        // YouTube's own full screen button.
        Route<void>? route;
        android.setCustomWidgetCallbacks(
          onShowCustomWidget: (view, _) {
            final page = route = PageRouteBuilder<void>(
              pageBuilder: (_, _, _) => ColoredBox(color: Colors.black, child: view),
            );
            Navigator.of(context, rootNavigator: true).push(page);
          },
          onHideCustomWidget: () {
            if (route?.isActive ?? false) route!.navigator?.removeRoute(route!);
            route = null;
          },
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (YouTubeVideo._useAndroidBackgroundView) {
      return AndroidView(
        viewType: 'com.mixferry.mixferry/youtube_webview',
        creationParams: const {'html': YouTubeVideo._page, 'baseUrl': YouTubeVideo._origin},
        creationParamsCodec: const StandardMessageCodec(),
        onPlatformViewCreated: widget.video._attachAndroidView,
      );
    }
    return WebViewWidget(controller: widget.video.controller);
  }
}
