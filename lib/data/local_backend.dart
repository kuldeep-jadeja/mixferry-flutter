import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/match.dart';
import '../core/playlist_link.dart';
import 'backend.dart';
import 'errors.dart';
import 'models.dart';
import 'spotify_reader.dart';
import 'youtube_search.dart';

class _List {
  _List({
    required this.id,
    this.from,
    this.title,
    this.madeBy,
    this.imageUrl,
    this.status = ImportStatus.queued,
    this.error,
    this.sourceTotal,
    List<String>? trackIds,
  }) : trackIds = trackIds ?? [];

  factory _List.fromJson(Map<String, dynamic> j) => _List(
    id: j['id'] as String,
    from: readSource(j),
    title: j['title'] as String?,
    madeBy: j['made_by'] as String?,
    imageUrl: j['image_url'] as String?,
    status: ImportStatus.values.byName(j['status'] as String),
    error: j['error'] as String?,
    sourceTotal: j['source_total'] as int?,
    trackIds: List<String>.from(j['tracks'] as List),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'spotify_id': from?.source == Source.spotify ? from!.id : null,
    'youtube_id': from?.source == Source.youtube ? from!.id : null,
    'title': title,
    'made_by': madeBy,
    'image_url': imageUrl,
    'status': status.name,
    'error': error,
    'source_total': sourceTotal,
    'tracks': trackIds,
  };

  final String id;

  /// Null for a playlist that was made here.
  final PlaylistLink? from;
  String? title;
  String? madeBy;
  String? imageUrl;
  ImportStatus status;
  String? error;
  int? sourceTotal;
  List<String> trackIds;
}

class _Saved {
  _Saved(this.at, this.results);
  final DateTime at;
  final List<Track> results;
}

/// Keeps the library in a file on this phone, and does the work of the original's server and worker:
/// it reads playlists from Spotify and YouTube, and finds the songs of Spotify on YouTube, one request
/// at a time.
class LocalBackend implements Backend {
  LocalBackend._(this._file, http.Client client, this._rest)
    : _spotify = SpotifyReader(client),
      _youtube = YouTubeSearch(client);

  /// [rest] is the time between two songs. Google blocks an address that searches too fast.
  static Future<LocalBackend> open(
    File file, {
    http.Client? client,
    Duration rest = const Duration(seconds: 3),
  }) async {
    final backend = LocalBackend._(file, client ?? http.Client(), rest);
    await backend._load();
    // Go on with what was not finished when the app was closed.
    for (final list in backend._lists.where((l) => l.status == ImportStatus.queued)) {
      unawaited(backend._import(list));
    }
    backend._wake();
    return backend;
  }

  final File _file;
  final SpotifyReader _spotify;
  final YouTubeSearch _youtube;
  final Duration _rest;

  /// Newest first.
  final _lists = <_List>[];
  final _tracks = <String, Track>{};
  final _searches = <String, _Saved>{};

  static const _searchLife = Duration(days: 7);
  static const _maxSongs = 2000;
  static const _maxPlaylists = 100;
  static const _maxAttempts = 3;
  static const _longestPause = Duration(hours: 1);

  @override
  bool get onDevice => true;
  @override
  Accounts? get accounts => null;

  // Storage --------------------------------------------------------------------

  Future<void> _load() async {
    if (!await _file.exists()) return;
    try {
      final data = jsonDecode(await _file.readAsString()) as Map<String, dynamic>;
      final lists = [for (final l in data['playlists'] as List) _List.fromJson(l)];
      final tracks = [for (final t in data['tracks'] as List) Track.fromJson(t)];
      _lists.addAll(lists);
      _tracks.addEntries(tracks.map((t) => MapEntry(t.id, t)));
      final oldest = DateTime.now().subtract(_searchLife);
      (data['searches'] as Map<String, dynamic>).forEach((query, s) {
        final at = DateTime.parse(s['at'] as String);
        if (at.isBefore(oldest)) return;
        _searches[query] = _Saved(at, [for (final t in s['results'] as List) Track.fromJson(t)]);
      });
    } catch (e) {
      debugPrint('The library file cannot be read: $e');
      // Set it aside instead of writing over it.
      await _file.rename('${_file.path}.damaged');
      _lists.clear();
      _tracks.clear();
      _searches.clear();
    }
  }

  Timer? _saveTimer;
  Future<void> _writing = Future.value();

  /// Many small changes become one write.
  void _changed() => _saveTimer ??= Timer(const Duration(milliseconds: 400), () => unawaited(flush()));

  /// Write now, for example because the app goes to the background.
  Future<void> flush() {
    _saveTimer?.cancel();
    _saveTimer = null;
    return _writing = _writing.then((_) async {
      // Whatever goes wrong stays in here: a failed write must not stop the ones after it.
      try {
        final text = jsonEncode({
          'playlists': _lists,
          'tracks': _tracks.values.toList(),
          'searches': {
            for (final MapEntry(:key, :value) in _searches.entries)
              key: {'at': value.at.toIso8601String(), 'results': value.results},
          },
        });
        // A full copy first, so that a crash cannot leave half a library.
        final copy = File('${_file.path}.new');
        await copy.writeAsString(text, flush: true);
        await copy.rename(_file.path);
      } catch (e) {
        debugPrint('The library could not be saved: $e');
      }
    });
  }

  // Reading --------------------------------------------------------------------

  @override
  Future<List<Playlist>> fetchLibrary() async => [
    for (final l in _lists)
      () {
        final tracks = [for (final id in l.trackIds) _tracks[id]!];
        return Playlist(
          id: l.id,
          from: l.from,
          title: l.title,
          madeBy: l.madeBy,
          // A playlist without its own picture shows the one of its first song.
          imageUrl: l.imageUrl ?? tracks.map((t) => t.imageUrl).nonNulls.firstOrNull,
          status: l.status,
          error: l.error,
          sourceTotal: l.sourceTotal,
          tracks: tracks.length,
          pending: tracks.where((t) => t.status == TrackStatus.pending).length,
          noMatch: tracks.where((t) => t.status == TrackStatus.noMatch).length,
        );
      }(),
  ];

  @override
  Future<List<Track>> fetchTracks(String playlistId) async {
    final list = _lists.where((l) => l.id == playlistId).firstOrNull;
    return [for (final id in list?.trackIds ?? const <String>[]) _tracks[id]!];
  }

  // Playlists ------------------------------------------------------------------

  static final _random = Random.secure();
  static String _newId() =>
      '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-${_random.nextInt(0x7fffffff).toRadixString(36)}';

  _List _own(String id) => _lists.firstWhere(
    (l) => l.id == id && l.from == null,
    orElse: () => throw const UserError('Playlist not found'),
  );

  static String _checkTitle(String title) {
    final name = title.trim();
    if (name.isEmpty || name.length > 100) throw const UserError('Type 1 to 100 characters');
    return name;
  }

  @override
  Future<String> createPlaylist(String title) async {
    final name = _checkTitle(title);
    if (_lists.where((l) => l.from == null).length >= _maxPlaylists) {
      throw const UserError('You can have $_maxPlaylists playlists of your own');
    }
    final list = _List(id: _newId(), title: name, status: ImportStatus.imported);
    _lists.insert(0, list);
    _changed();
    return list.id;
  }

  @override
  Future<void> renamePlaylist(String id, String title) async {
    _own(id).title = _checkTitle(title);
    _changed();
  }

  @override
  Future<void> removePlaylist(String id) async {
    _lists.removeWhere((l) => l.id == id);
    // Matched songs stay, so that bringing them over again is instant.
    final used = {for (final l in _lists) ...l.trackIds};
    _tracks.removeWhere((id, t) => !t.canPlay && !used.contains(id));
    _changed();
  }

  @override
  Future<bool> addTrack(String playlistId, String trackId) async {
    final list = _own(playlistId);
    // The current song can come from a search and be in no playlist yet.
    final track = _tracks[trackId] ??=
        _searches.values.expand((s) => s.results).where((t) => t.id == trackId).firstOrNull ??
        (throw const UserError('Song not found. Search for it again, then add it.'));
    // The same video can be two tracks: one from Spotify and one from YouTube.
    final isThere = list.trackIds.any(
      (id) => id == trackId || (track.canPlay && _tracks[id]!.youtubeId == track.youtubeId),
    );
    if (isThere) return false;
    if (list.trackIds.length >= _maxSongs) {
      throw const UserError('A playlist can have $_maxSongs songs');
    }
    list.trackIds.add(trackId);
    _changed();
    return true;
  }

  @override
  Future<bool> addSearchResult(String playlistId, String searchId, String youtubeId) async {
    final song = _searches[searchId]?.results.where((t) => t.youtubeId == youtubeId).firstOrNull;
    if (song == null) {
      throw const UserError('These results are too old. Search again, then add the song.');
    }
    _tracks[song.id] ??= song;
    return addTrack(playlistId, song.id);
  }

  @override
  Future<void> removeTrack(String playlistId, String trackId) async {
    _own(playlistId).trackIds.remove(trackId);
    _changed();
  }

  @override
  Future<void> moveTrack(String playlistId, String trackId, String? beforeId) async {
    final ids = _own(playlistId).trackIds;
    if (!ids.contains(trackId) || (beforeId != null && !ids.contains(beforeId))) {
      throw const UserError('The playlist was changed somewhere else. Try again.');
    }
    if (trackId == beforeId) return;
    ids.remove(trackId);
    ids.insert(beforeId == null ? ids.length : ids.indexOf(beforeId), trackId);
    _changed();
  }

  // Backup ---------------------------------------------------------------------

  /// Tells a backup from any other file.
  static const _backupKind = 'mixferry-library';

  @override
  Future<String> Function()? get backUp => () async {
    final used = {for (final l in _lists) ...l.trackIds};
    return jsonEncode({
      'kind': _backupKind,
      'version': 1,
      'playlists': _lists,
      'tracks': [for (final id in used) _tracks[id]!],
    });
  };

  @override
  Future<int> Function(String text)? get restore => (text) async {
    final List<_List> lists;
    final Map<String, Track> tracks;
    try {
      final data = jsonDecode(text) as Map<String, dynamic>;
      if (data['kind'] != _backupKind) throw const FormatException('Another kind of file');
      lists = [for (final l in data['playlists'] as List) _List.fromJson(l)];
      if (lists.any((l) => l.from != null && !l.from!.isValid)) {
        throw const FormatException('Not the id of a playlist');
      }
      tracks = {for (final t in (data['tracks'] as List).map((t) => Track.fromJson(t))) t.id: t};
    } catch (e) {
      debugPrint('The backup cannot be read: $e');
      throw const UserError('This file is not a Mixferry backup.');
    }
    // Everything is read before anything changes, so a damaged file changes nothing.
    bool isSame(_List a, _List b) => a.id == b.id || (a.from != null && a.from == b.from);
    // An import that failed has nothing to lose, so the copy takes its place.
    bool isEmpty(_List l) => l.status == ImportStatus.failed && l.trackIds.isEmpty;
    final missing = <_List>[];
    for (final l in lists) {
      if (missing.any((m) => isSame(m, l)) || _lists.any((m) => isSame(m, l) && !isEmpty(m))) continue;
      missing.add(l);
    }
    _lists.removeWhere((m) => missing.any((l) => isSame(m, l)));
    for (final list in missing) {
      if (list.from == null) {
        // Made here: there is nothing to import, and every song is in it once.
        list.status = ImportStatus.imported;
        final once = list.trackIds.toSet().toList();
        list.trackIds
          ..clear()
          ..addAll(once);
      }
      list.trackIds.removeWhere((id) => !tracks.containsKey(id) && !_tracks.containsKey(id));
      for (final id in list.trackIds) {
        if (tracks[id] case final track? when !(_tracks[id]?.canPlay ?? false)) _tracks[id] = track;
      }
    }
    _lists.addAll(missing);
    _changed();
    for (final list in missing.where((l) => l.status == ImportStatus.queued)) {
      unawaited(_import(list));
    }
    _wake();
    return missing.length;
  };

  // Import ---------------------------------------------------------------------

  @override
  List<Source> get sources => Source.values;

  @override
  Future<String> requestImport(PlaylistLink link) async {
    if (link.problem case final problem?) throw UserError(problem);
    var list = _lists.where((l) => l.from == link).firstOrNull;
    if (list != null && list.status == ImportStatus.queued) return list.id;
    if (list == null) {
      list = _List(id: _newId(), from: link);
      _lists.insert(0, list);
    } else {
      list
        ..status = ImportStatus.queued
        ..error = null;
    }
    _changed();
    unawaited(_import(list));
    return list.id;
  }

  Future<void> _import(_List list) async {
    final PlaylistLink(:source, :id) = list.from!;
    for (var attempt = 1; ; attempt++) {
      try {
        final found = await switch (source) {
          Source.spotify => _spotify.read(id),
          Source.youtube => _youtube.readPlaylist(id, _maxSongs),
        };
        // The user may have removed the playlist while it was being read.
        if (_lists.contains(list)) _finishImport(list, found);
        return;
      } catch (e) {
        debugPrint('Import failed, attempt $attempt: $e');
        if (!_lists.contains(list)) return;
        if (e is PermanentError || attempt >= _maxAttempts) {
          list
            ..status = ImportStatus.failed
            ..error = isConnectionError(e)
                ? '${source.label} could not be reached. Check your connection.'
                : errorText(e);
          _changed();
          return;
        }
        await Future<void>.delayed(e is SlowDownError ? e.pause : _rest * attempt);
      }
    }
  }

  void _finishImport(_List list, ImportedPlaylist found) {
    list
      ..status = ImportStatus.imported
      ..error = null;
    _changed();
    // An incomplete answer must not shorten a longer list that is already stored.
    if (found.total == null && found.tracks.length < list.trackIds.length) return;

    final known = <String, List<Track>>{};
    for (final t in _tracks.values.where((t) => t.canPlay && t.songKey != null)) {
      (known[t.songKey!] ??= []).add(t);
    }
    for (final track in found.tracks) {
      // A refresh gives songs without a match another try.
      if (_tracks[track.id]?.canPlay ?? false) continue;
      // The same recording may already be matched under another Spotify id.
      final same = known[track.songKey]
          ?.where((t) => (t.durationMs - track.durationMs).abs() <= 3000)
          .firstOrNull;
      _tracks[track.id] = same == null
          ? track
          : track.resolved(
              TrackStatus.matched,
              youtubeId: same.youtubeId,
              album: same.album,
              imageUrl: same.imageUrl,
            );
      _attempts.remove(track.id);
    }
    list
      ..title = found.title
      ..madeBy = found.madeBy
      ..imageUrl = found.imageUrl
      ..sourceTotal = found.total
      ..trackIds = [for (final t in found.tracks) t.id];
    _wake();
  }

  // YouTube --------------------------------------------------------------------

  /// Searches that someone is waiting for.
  final _asked = <String, Completer<List<Track>>>{};
  final _attempts = <String, int>{};
  bool _working = false;
  int _refusals = 0;

  static final _spaces = RegExp(r'\s+');

  /// Marks a search that includes ordinary videos. Nobody can type a line break in a search.
  static const _withVideos = 'videos\n';

  @override
  Future<SearchAnswer> search(String query, {bool videos = false, required bool Function() cancelled}) async {
    final words = query.trim().replaceAll(_spaces, ' ').toLowerCase();
    if (words.isEmpty || words.length > 100) throw const UserError('Type 1 to 100 characters');
    final key = videos ? '$_withVideos$words' : words;
    final saved = _searches[key];
    if (saved != null && DateTime.now().difference(saved.at) < _searchLife) {
      return SearchAnswer(key, saved.results);
    }
    final asked = _asked[key] ??= Completer();
    _wake();
    return SearchAnswer(key, await asked.future);
  }

  void _wake() {
    if (_working) return;
    _working = true;
    unawaited(_work());
  }

  /// The first screen of songs goes first, so a long playlist does not hold up the others.
  Track? _nextSong() {
    final oldestFirst = _lists.reversed;
    final ids = oldestFirst
        .expand((l) => l.trackIds.take(30))
        .followedBy(oldestFirst.expand((l) => l.trackIds.skip(30)));
    Track? tried;
    for (final id in ids) {
      final track = _tracks[id]!;
      if (track.status != TrackStatus.pending) continue;
      if (!_attempts.containsKey(id)) return track;
      // One that failed before waits until the others had their turn.
      tried ??= track;
    }
    return tried;
  }

  /// One request after the other. A search goes before the songs of playlists: someone is waiting for it.
  Future<void> _work() async {
    while (true) {
      final query = _asked.keys.lastOrNull;
      final song = query == null ? _nextSong() : null;
      if (query == null && song == null) {
        // Right here and not after the future ends: work that is added in between would wait forever.
        _working = false;
        return;
      }
      var pause = _rest;
      try {
        await (query != null ? _search(query) : _match(song!));
        _refusals = 0;
      } on SlowDownError catch (e) {
        final wait = e.pause * pow(2, min(_refusals++, 6)).toInt();
        pause = wait > _longestPause ? _longestPause : wait;
        debugPrint('YouTube: pausing for ${pause.inMinutes} min');
      } catch (e) {
        debugPrint('Search failed: $e');
        if (query != null) {
          _asked
              .remove(query)
              ?.completeError(
                isConnectionError(e)
                    ? const UserError('YouTube could not be reached. Check your connection.')
                    : const UserError('The search did not work.'),
              );
        } else if (isConnectionError(e)) {
          // Offline says nothing about the song, so it does not cost an attempt.
          pause = _rest * 3;
        } else if ((_attempts[song!.id] = (_attempts[song.id] ?? 0) + 1) >= _maxAttempts) {
          _resolve(song, null);
        }
      }
      await Future<void>.delayed(pause);
    }
  }

  Future<void> _search(String query) async {
    final songs = query.startsWith(_withVideos)
        ? await _youtube.searchVideos(query.substring(_withVideos.length))
        : await _youtube.searchSongs(query);
    final results = [
      for (final s in songs)
        Track(
          id: 'youtube:${s.videoId}',
          title: s.title,
          artists: s.artists,
          album: s.album,
          durationMs: s.durationMs,
          imageUrl: s.imageUrl,
          status: TrackStatus.matched,
          youtubeId: s.videoId,
        ),
    ];
    _searches[query] = _Saved(DateTime.now(), results);
    _changed();
    _asked.remove(query)?.complete(results);
  }

  Future<void> _match(Track track) async {
    final found = await _youtube.findVideo(
      Song(title: track.title, artists: track.artists, durationMs: track.durationMs),
    );
    _resolve(track, found?.candidate);
  }

  /// A song from YouTube is its video. Only songs from Spotify can have the wrong one.
  @override
  bool canChooseVideo(Track track) => track.id.startsWith('spotify:');

  @override
  Future<Track> chooseVideo(String trackId, String searchId, String youtubeId) async {
    final video = _searches[searchId]?.results.where((t) => t.youtubeId == youtubeId).firstOrNull;
    if (video == null) throw const UserError('These results are too old. Search again.');
    var canEmbed = true;
    try {
      canEmbed = await _youtube.canEmbed(youtubeId);
    } catch (e) {
      // No answer says nothing about the video.
      debugPrint('Could not check the video: $e');
    }
    if (!canEmbed) {
      throw const UserError('YouTube does not allow this video in other apps. Choose another one.');
    }
    final track = _tracks[trackId];
    if (track == null) throw const UserError('Song not found');
    _attempts.remove(trackId);
    final chosen = track.resolved(
      TrackStatus.matched,
      youtubeId: youtubeId,
      album: video.album,
      imageUrl: video.imageUrl,
    );
    _tracks[trackId] = chosen;
    _changed();
    return chosen;
  }

  void _resolve(Track track, Candidate? video) {
    _attempts.remove(track.id);
    // In the meantime the playlist may have been removed, or the user may have chosen a video.
    if (_tracks[track.id]?.status != TrackStatus.pending) return;
    _tracks[track.id] = track.resolved(
      video == null ? TrackStatus.noMatch : TrackStatus.matched,
      youtubeId: video?.videoId,
      album: video?.album,
      imageUrl: video?.imageUrl,
    );
    _changed();
  }
}
