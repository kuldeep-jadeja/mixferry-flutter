import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/playlist_link.dart';
import 'backend.dart';
import 'models.dart';

/// Shares the library with the Mixferry website: the same database, answered by the same worker.
class SupabaseBackend implements Backend {
  SupabaseBackend(this._db) : accounts = SupabaseAccounts(_db.auth);
  final SupabaseClient _db;

  @override
  final SupabaseAccounts accounts;
  @override
  bool get onDevice => false;

  /// Supabase returns at most 1000 rows for one request.
  static const _page = 1000;

  Future<void>? _signingIn;

  /// The first import, search or own playlist creates a guest account, so nobody has to sign up first.
  Future<void> _ensureUser() {
    if (_db.auth.currentSession != null) return Future.value();
    // Shared by calls at the same moment, so that they cannot create two accounts.
    return _signingIn ??= _db.auth.signInAnonymously().whenComplete(() => _signingIn = null);
  }

  @override
  Future<List<Playlist>> fetchLibrary() async {
    if (_db.auth.currentSession == null) return const [];
    final rows = await _db.from('library').select().order('created_at', ascending: false);
    return rows.map(Playlist.fromJson).toList();
  }

  @override
  Future<List<Track>> fetchTracks(String playlistId) async {
    final tracks = <Track>[];
    for (var from = 0; ; from += _page) {
      final rows = await _db
          .from('playlist_tracks')
          .select('tracks(id, title, artists, album, duration_ms, image_url, status, youtube_id)')
          .eq('playlist_id', playlistId)
          .order('position', ascending: true)
          .range(from, from + _page - 1);
      tracks.addAll(rows.map((row) => Track.fromJson(row['tracks'] as Map<String, dynamic>)));
      if (rows.length < _page) return tracks;
    }
  }

  /// The worker of the website reads only Spotify.
  @override
  List<Source> get sources => const [Source.spotify];

  @override
  Future<String> requestImport(PlaylistLink link) async {
    if (!sources.contains(link.source)) {
      throw UserError('${link.source.label} playlists cannot come across to a shared library yet.');
    }
    await _ensureUser();
    return await _db.rpc<String>('request_import', params: {'p_spotify_id': link.id});
  }

  @override
  Future<SearchAnswer> search(String query, {bool videos = false, required bool Function() cancelled}) async {
    await _ensureUser();
    final id = await _db.rpc<String>('request_search', params: {'p_query': query});
    var lost = 0;
    for (var turn = 0; ; turn++) {
      if (cancelled()) throw const UserError('Cancelled');
      final state = WidgetsBinding.instance.lifecycleState;
      if (state == null || state == AppLifecycleState.resumed) {
        try {
          final rows = await _db.rpc<List<dynamic>>('read_search', params: {'p_search': id});
          final row = rows.single as Map<String, dynamic>;
          lost = 0;
          if (row['status'] == 'failed') throw const UserError('The search did not work.');
          if (row['status'] == 'done') {
            return SearchAnswer(id, [for (final song in row['results'] as List) Track.fromJson(song)]);
          }
        } on UserError {
          rethrow;
        } catch (_) {
          // One lost answer is only a weak connection.
          if (++lost >= 5) rethrow;
        }
      }
      // Quick at first; slower when the worker is off or paused.
      await Future<void>.delayed(Duration(seconds: turn < 15 ? 1 : 4));
    }
  }

  /// Songs are shared by everybody who uses the database, so one person cannot change them.
  @override
  bool canChooseVideo(Track track) => false;
  @override
  Future<Track> chooseVideo(String trackId, String searchId, String youtubeId) =>
      throw const UserError('The video of a shared song cannot be changed');

  @override
  Future<String> createPlaylist(String title) async {
    await _ensureUser();
    return await _db.rpc<String>('create_playlist', params: {'p_title': title});
  }

  @override
  Future<void> renamePlaylist(String id, String title) =>
      _db.rpc<void>('rename_playlist', params: {'p_playlist': id, 'p_title': title});

  @override
  Future<void> removePlaylist(String id) => _db.from('playlists').delete().eq('id', id);

  @override
  Future<bool> addTrack(String playlistId, String trackId) =>
      _db.rpc<bool>('add_track', params: {'p_playlist': playlistId, 'p_track': trackId});

  @override
  Future<bool> addSearchResult(String playlistId, String searchId, String youtubeId) => _db.rpc<bool>(
    'add_search_result',
    params: {'p_playlist': playlistId, 'p_search': searchId, 'p_youtube_id': youtubeId},
  );

  @override
  Future<void> removeTrack(String playlistId, String trackId) =>
      _db.from('playlist_tracks').delete().match({'playlist_id': playlistId, 'track_id': trackId});

  @override
  Future<void> moveTrack(String playlistId, String trackId, String? beforeId) => _db.rpc<void>(
    'move_track',
    params: {'p_playlist': playlistId, 'p_track': trackId, 'p_before': beforeId},
  );

  @override
  Future<String> Function()? get backUp => null;
  @override
  Future<int> Function(String text)? get restore => null;
}

class SupabaseAccounts implements Accounts {
  SupabaseAccounts(this._auth) {
    _auth.onAuthStateChange.listen(
      (state) => _changes.add(_read(state.session?.user)),
      // Coming back from Google with a refusal ends here.
      onError: (Object e) {
        final isTaken = e is AuthException && e.code == 'identity_already_exists';
        _problems.add(isTaken ? null : errorText(e));
      },
    );
  }

  /// Must be in Supabase's redirect URLs, in AndroidManifest.xml and in Info.plist.
  static const redirect = 'com.mixferry.mixferry://login-callback';

  final GoTrueClient _auth;
  final _changes = StreamController<Account?>.broadcast();
  final _problems = StreamController<String?>.broadcast();

  static Account? _read(User? user) =>
      user == null ? null : Account(id: user.id, isGuest: user.isAnonymous, email: user.email);

  @override
  Account? get current => _read(_auth.currentUser);
  @override
  Stream<Account?> get changes => _changes.stream;
  @override
  Stream<String?> get problems => _problems.stream;

  @override
  Future<void> continueWithGoogle({required bool isGuest}) => isGuest
      ? _auth.linkIdentity(OAuthProvider.google, redirectTo: redirect)
      : _auth.signInWithOAuth(OAuthProvider.google, redirectTo: redirect);

  @override
  Future<void> signOut() => _auth.signOut(scope: SignOutScope.local);
}
