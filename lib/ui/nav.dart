import 'package:flutter/material.dart';

import 'library_screen.dart';
import 'playlist_screen.dart';
import 'search_screen.dart';

const libraryRoute = '/';
const searchRoute = '/search';
const _playlistRoute = '/playlist/';

/// The pages next to the player. The player stays where it is while they change.
class Nav extends ChangeNotifier {
  final key = GlobalKey<NavigatorState>();
  late final observer = _Observer(this);

  String route = libraryRoute;

  void _show(Route<dynamic>? top) {
    final name = top?.settings.name;
    if (name == null || name == route) return;
    route = name;
    // Routes also change while widgets are being built.
    WidgetsBinding.instance.addPostFrameCallback((_) => notifyListeners());
  }

  static String playlist(String id) => '$_playlistRoute$id';

  Route<void> build(RouteSettings settings) {
    final name = settings.name!;
    return MaterialPageRoute(
      settings: settings,
      builder: (_) => name.startsWith(_playlistRoute)
          ? PlaylistScreen(name.substring(_playlistRoute.length))
          : name == searchRoute
          ? const SearchScreen()
          : const LibraryScreen(),
    );
  }

  /// Open a page on top of this one. Back returns here.
  void open(String name) {
    if (name != route) key.currentState!.pushNamed(name);
  }

  /// Open a page from the menu, with only the library behind it.
  void go(String name) {
    if (name == route) return;
    final navigator = key.currentState!;
    if (name == libraryRoute) {
      navigator.popUntil((r) => r.isFirst);
    } else {
      navigator.pushNamedAndRemoveUntil(name, (r) => r.isFirst);
    }
  }
}

class _Observer extends NavigatorObserver {
  _Observer(this._nav);
  final Nav _nav;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _nav._show(route);
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _nav._show(previousRoute);
}
