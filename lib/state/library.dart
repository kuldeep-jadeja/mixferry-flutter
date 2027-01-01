import 'dart:async';

import 'package:flutter/widgets.dart';

import '../core/playlist_link.dart';
import '../data/backend.dart';
import '../data/edits.dart';
import '../data/models.dart';
import '../data/store.dart';
import 'player.dart';
import 'prefs.dart';

String songCount(int count) => '$count ${count == 1 ? 'song' : 'songs'}';

class Library extends ChangeNotifier {
  Library(this.backend, [Prefs? prefs])
    : prefs = prefs ?? Prefs(MemoryStore()),
      edits = Edits(backend),
      account = backend.accounts?.current {
    this.prefs.addListener(_arrange);
    _subscription = backend.accounts?.changes.listen((next) {
      final isOther = next?.id != account?.id;
      account = next;
      if (next == null) playlists = _newest = const [];
      notifyListeners();
      if (isOther && next != null) unawaited(refresh());
    });
    unawaited(refresh());
  }

  static const _poll = Duration(milliseconds: 2500);

  final Backend backend;
  final Prefs prefs;
  final Edits edits;
  Account? account;

  /// In the order that the user chose. Null until the first answer.
  List<Playlist>? playlists;

  /// As they came from the backend: newest first.
  List<Playlist> _newest = const [];
  Sort? _arranged;
  String? error;

  /// A problem with something from outside the app, such as a link that another app shared.
  String? notice;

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

  void _arrange() {
    if (_arranged == prefs.sort || playlists == null) return;
    playlists = _sorted();
    notifyListeners();
  }

  List<Playlist> _sorted() {
    _arranged = prefs.sort;
    final list = [..._newest];
    switch (prefs.sort) {
      case Sort.newest:
        break;
      case Sort.name:
        list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      case Sort.songs:
        list.sort((a, b) => b.tracks.compareTo(a.tracks));
    }
    // The colour belongs to the playlist. It moves on only when one of the five playlists below
    // has the same: two waves of one colour next to each other would look like one playlist.
    _colours.clear();
    final near = <int>[];
    for (final p in list.reversed) {
      var colour = p.id.codeUnits.fold(7, (sum, c) => (sum * 31 + c) & 0x3fffffff) % colours;
      while (near.contains(colour)) {
        colour = (colour + 1) % colours;
      }
      _colours[p.id] = colour;
      near.add(colour);
      if (near.length > 5) near.removeAt(0);
    }
    return list;
  }

  /// How many colours there are for playlists.
  static const colours = 8;
  final _colours = <String, int>{};

  /// Null for a queue that did not come from a playlist.
  int? colourOf(String? id) => _colours[id];

  // Adding ---------------------------------------------------------------------

  /// Which search a song came from. The backend wants to know that when the song is added.
  final _searchOf = <String, String>{};

  void found(SearchAnswer answer) {
    for (final t in answer.results) {
      _searchOf[t.id] = answer.id;
    }
  }

  /// Returns false when the song was already in the playlist.
  Future<bool> addSong(String playlistId, Track track) {
    final search = _searchOf[track.id];
    return search == null
        ? backend.addTrack(playlistId, track.id)
        : backend.addSearchResult(playlistId, search, track.youtubeId!);
  }

  /// The song is the same everywhere, so every playlist and the player get the new video.
  Future<void> chooseVideo(Player player, Track track, String searchId, String youtubeId) async {
    player.replaceVideo(await backend.chooseVideo(track.id, searchId, youtubeId));
    // The screen that asked may be gone and the same playlist open again, so tell every screen.
    songsChanged();
    await refresh();
  }

  /// Brings over the playlist of a link that another app shared. Returns its id here,
  /// or null when there is a [notice] to read instead.
  Future<String?> receive(String text) async {
    notice = null;
    final link = findPlaylistLink(text);
    try {
      if (link == null) {
        throw UserError(
          'Only ${sourceNames('and')} playlists can come across. What you shared is not a link to one.',
        );
      }
      final id = await backend.requestImport(link);
      await refresh();
      return id;
    } catch (e) {
      notice = errorText(e);
      if (!_disposed) notifyListeners();
      return null;
    }
  }

  /// "Spotify or YouTube".
  String sourceNames(String word) => backend.sources.map((s) => s.label).join(' $word ');

  void dismissNotice() {
    notice = null;
    notifyListeners();
  }

  Future<void> refresh() async {
    try {
      _newest = await backend.fetchLibrary();
      playlists = _sorted();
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
    prefs.removeListener(_arrange);
    _timer?.cancel();
    unawaited(_subscription?.cancel());
    super.dispose();
  }
}
