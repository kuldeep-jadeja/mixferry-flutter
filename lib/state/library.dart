import 'dart:async';

import 'package:flutter/widgets.dart';

import '../data/backend.dart';
import '../data/edits.dart';
import '../data/models.dart';

String songCount(int count) => '$count ${count == 1 ? 'song' : 'songs'}';

class Library extends ChangeNotifier {
  Library(this.backend) : edits = Edits(backend), account = backend.accounts?.current {
    _subscription = backend.accounts?.changes.listen((next) {
      final isOther = next?.id != account?.id;
      account = next;
      if (next == null) playlists = const [];
      notifyListeners();
      if (isOther && next != null) unawaited(refresh());
    });
    unawaited(refresh());
  }

  static const _poll = Duration(milliseconds: 2500);

  final Backend backend;
  final Edits edits;
  Account? account;

  /// Null until the first answer.
  List<Playlist>? playlists;
  String? error;

  /// Grows when songs change in a way that the counts of a playlist do not show.
  int revision = 0;

  void songsChanged() {
    revision++;
    if (!_disposed) notifyListeners();
  }

  StreamSubscription<Account?>? _subscription;
  Timer? _timer;
  bool _disposed = false;

  Playlist? find(String id) => playlists?.where((p) => p.id == id).firstOrNull;

  Future<void> refresh() async {
    try {
      final answer = await backend.fetchLibrary();
      playlists = answer;
      error = null;
    } catch (e) {
      error = errorText(e);
    }
    if (_disposed) return;
    // Ask again only while something is on its way.
    if (playlists?.any((p) => p.isMoving) ?? false) {
      _timer ??= Timer.periodic(_poll, (_) {
        final state = WidgetsBinding.instance.lifecycleState;
        if (state == null || state == AppLifecycleState.resumed) unawaited(refresh());
      });
    } else {
      _timer?.cancel();
      _timer = null;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    unawaited(_subscription?.cancel());
    super.dispose();
  }
}
