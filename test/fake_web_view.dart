import 'package:flutter/material.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

/// Stands in for the web view with YouTube's player. It keeps the scripts that the app runs, and
/// [tell] sends the app what the page would send.
class FakeWebViews extends WebViewPlatform {
  /// How many web views the app made.
  int made = 0;

  /// How many times a web view came on screen anew. It must not when the player changes shape.
  int mounted = 0;
  final scripts = <String>[];
  late void Function(String message) tell;

  @override
  PlatformWebViewController createPlatformWebViewController(PlatformWebViewControllerCreationParams params) {
    made++;
    return _Controller(this, params);
  }

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) => _Delegate(params);

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(PlatformWebViewWidgetCreationParams params) =>
      _View(this, params);
}

class _Controller extends PlatformWebViewController {
  _Controller(this.views, super.params) : super.implementation();
  final FakeWebViews views;

  @override
  Future<void> setJavaScriptMode(JavaScriptMode mode) async {}
  @override
  Future<void> setBackgroundColor(Color color) async {}
  @override
  Future<void> setPlatformNavigationDelegate(PlatformNavigationDelegate handler) async {}
  @override
  Future<void> loadHtmlString(String html, {String? baseUrl}) async {}
  @override
  Future<void> runJavaScript(String script) async => views.scripts.add(script);
  @override
  Future<void> addJavaScriptChannel(JavaScriptChannelParams channel) async {
    if (channel.name != 'Mixferry') return;
    views.tell = (message) => channel.onMessageReceived(JavaScriptMessage(message: message));
  }
}

class _Delegate extends PlatformNavigationDelegate {
  _Delegate(super.params) : super.implementation();
  @override
  Future<void> setOnNavigationRequest(NavigationRequestCallback onNavigationRequest) async {}
}

class _View extends PlatformWebViewWidget {
  _View(this.views, super.params) : super.implementation();
  final FakeWebViews views;
  @override
  Widget build(BuildContext context) => _Screen(views);
}

class _Screen extends StatefulWidget {
  const _Screen(this.views);
  final FakeWebViews views;
  @override
  State<_Screen> createState() => _ScreenState();
}

class _ScreenState extends State<_Screen> {
  @override
  void initState() {
    super.initState();
    widget.views.mounted++;
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}
