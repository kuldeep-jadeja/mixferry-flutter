import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/match.dart';
import '../core/text.dart';
import 'backend.dart';
import 'errors.dart';

/*
 * YouTube's search is not an official interface.
 * It can change without notice, so everything that depends on it stays in this file.
 */

final _notes = RegExp(
  r'\s*[(\[][^)\]]*\b(?:official|lyrics?|audio|video|visualizer|hd|4k)\b[^)\]]*[)\]]',
  unicode: true,
  caseSensitive: false,
);
final _separator = RegExp(r'\s+[\-–|:]\s+', unicode: true);

/// "Queen – Bohemian Rhapsody (Official Video)" becomes title "Bohemian Rhapsody", with Queen as an artist.
({String title, List<String> credit}) readVideoTitle(String raw, List<String> artists) {
  final title = raw.replaceAll(_notes, '').trim();
  final parts = title.split(_separator);
  final first = normalize(parts.first);
  final isArtist = parts.length > 1 && artists.any((a) => first.contains(normalize(a)));
  return isArtist
      ? (title: parts.skip(1).join(' - '), credit: [parts.first])
      : (title: title, credit: const []);
}

final _clock = RegExp(r'^(?:(\d+):)?(\d{1,2}):(\d{2})$');

/// "4:27" in milliseconds. Null for anything else, for example a live stream.
int? parseClock(String? text) {
  final m = _clock.firstMatch(text?.trim() ?? '');
  if (m == null) return null;
  final seconds = int.parse(m[1] ?? '0') * 3600 + int.parse(m[2]!) * 60 + int.parse(m[3]!);
  return seconds == 0 ? null : seconds * 1000;
}

/// Every value under [key], however deep, in the order of the answer.
Iterable<dynamic> _findAll(dynamic node, String key) sync* {
  if (node is Map) {
    for (final MapEntry(key: k, value: v) in node.entries) {
      if (k == key) {
        yield v;
      } else {
        yield* _findAll(v, key);
      }
    }
  } else if (node is List) {
    for (final item in node) {
      yield* _findAll(item, key);
    }
  }
}

List<dynamic> _runs(dynamic item, int column) {
  final columns = item['flexColumns'] as List? ?? const [];
  if (column >= columns.length) return const [];
  return columns[column]['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs'] as List? ?? const [];
}

String _text(Iterable<dynamic> runs) => runs.map((r) => r['text'] as String).join();

String? _pageType(dynamic run) =>
    run['navigationEndpoint']?['browseEndpoint']?['browseEndpointContextSupportedConfigs']
            ?['browseEndpointContextMusicConfig']?['pageType']
        as String?;

/// The songs in an answer of YouTube Music.
List<Candidate> parseMusic(dynamic answer) {
  final songs = <Candidate>[];
  for (final item in _findAll(answer, 'musicResponsiveListItemRenderer')) {
    final id =
        item['playlistItemData']?['videoId'] ??
        _findAll(item['flexColumns'], 'videoId').firstOrNull ??
        _findAll(item['overlay'], 'videoId').firstOrNull;
    final title = _text(_runs(item, 0));
    final about = _runs(item, 1);
    final durationMs = about.map((r) => parseClock(r['text'] as String)).nonNulls.lastOrNull;
    if (id is! String || title.isEmpty || durationMs == null) continue;
    var artists = [
      for (final r in about)
        if (_pageType(r) == 'MUSIC_PAGE_TYPE_ARTIST') r['text'] as String,
    ];
    if (artists.isEmpty) {
      // An artist without a page is plain text before the first dot.
      final names = _text(about.takeWhile((r) => (r['text'] as String).trim() != '•')).trim();
      if (names.isNotEmpty && parseClock(names) == null) artists = [names];
    }
    final thumbnails = _findAll(item['thumbnail'], 'thumbnails').firstOrNull as List?;
    final image = thumbnails == null || thumbnails.isEmpty ? null : thumbnails.first['url'] as String;
    songs.add(
      Candidate(
        videoId: id,
        title: title,
        artists: artists,
        durationMs: durationMs,
        album: about
            .where((r) => _pageType(r) == 'MUSIC_PAGE_TYPE_ALBUM')
            .map((r) => r['text'] as String)
            .firstOrNull,
        // Google's image server takes the size from the end of the address.
        imageUrl: image?.replaceFirst(RegExp(r'=w\d+-h\d+.*$'), '=w226-h226-l90-rj'),
      ),
    );
  }
  return songs;
}

/// The ordinary videos in an answer of YouTube.
List<Candidate> parseVideos(dynamic answer, List<String> artists) {
  final videos = <Candidate>[];
  for (final item in _findAll(answer, 'videoRenderer')) {
    final id = item['videoId'] as String?;
    final raw = _text(item['title']?['runs'] as List? ?? const []);
    final durationMs = parseClock(item['lengthText']?['simpleText'] as String?);
    if (id == null || raw.isEmpty || durationMs == null) continue;
    final (:title, :credit) = readVideoTitle(raw, artists);
    videos.add(
      Candidate(
        videoId: id,
        title: title,
        artists: [...credit, _text(item['ownerText']?['runs'] as List? ?? const [])],
        durationMs: durationMs,
        imageUrl: 'https://i.ytimg.com/vi/$id/mqdefault.jpg',
      ),
    );
  }
  return videos;
}

class YouTubeSearch {
  YouTubeSearch(this._client);
  final http.Client _client;

  void _check(http.Response response) {
    if (const {429, 403, 302}.contains(response.statusCode)) {
      throw const SlowDownError('YouTube asked us to slow down', Duration(minutes: 5));
    }
    if (response.statusCode >= 500) throw UserError('YouTube answered ${response.statusCode}');
  }

  Future<dynamic> _ask(String host, String name, String version, String query, String filter) async {
    final response = await _client
        .post(
          Uri.https(host, '/youtubei/v1/search', {'prettyPrint': 'false'}),
          headers: {
            'Content-Type': 'application/json',
            'User-Agent': 'Mozilla/5.0',
            'Origin': 'https://$host',
          },
          body: jsonEncode({
            'context': {
              'client': {'clientName': name, 'clientVersion': version, 'hl': 'en', 'gl': 'US'},
            },
            'query': query,
            'params': filter,
          }),
        )
        .timeout(const Duration(seconds: 15));
    _check(response);
    if (response.statusCode != 200) throw UserError('YouTube answered ${response.statusCode}');
    return jsonDecode(utf8.decode(response.bodyBytes));
  }

  Future<List<Candidate>> _music(String query, int limit) async => parseMusic(
    await _ask(
      'music.youtube.com', 'WEB_REMIX', '1.20250310.01.00', query, //
      'EgWKAQIIAWoKEAkQBRAKEAMQBA==', // songs only
    ),
  ).take(limit).toList();

  Future<List<Candidate>> _videos(String query, List<String> artists, int limit) async => parseVideos(
    await _ask('www.youtube.com', 'WEB', '2.20250312.04.00', query, 'EgIQAQ=='), // videos only
    artists,
  ).take(limit).toList();

  /// YouTube answers 200 here only for videos that may be shown in other apps.
  Future<bool> canEmbed(String videoId) async {
    final response = await _client
        .get(
          Uri.https('www.youtube.com', '/oembed', {
            'format': 'json',
            'url': 'https://www.youtube.com/watch?v=$videoId',
          }),
        )
        .timeout(const Duration(seconds: 10));
    // 401 and 403 are the answers for a video that may not be embedded.
    if (response.statusCode != 403) _check(response);
    return response.statusCode == 200;
  }

  Future<Match?> _firstPlayable(List<Match> matches) async {
    for (final match in matches.take(3)) {
      if (await canEmbed(match.candidate.videoId)) return match;
    }
    return null;
  }

  /// The best video for a song from Spotify, or null when none is good enough.
  Future<Match?> findVideo(Song song) async {
    final query = '${song.title} ${song.artists.firstOrNull ?? ''}'.trim();
    return await _firstPlayable(rankMatches(song, await _music(query, 8))) ??
        await _firstPlayable(rankMatches(song, await _videos(query, song.artists, 8)));
  }

  /// What a person typed. Ordinary videos are the second choice, for music that YouTube Music does not have.
  Future<List<Candidate>> searchSongs(String query) async {
    final songs = await _music(query, 20);
    return songs.isNotEmpty ? songs : _videos(query, const [], 20);
  }

  /// Songs and ordinary videos together, for a person who looks for one exact recording.
  Future<List<Candidate>> searchVideos(String query) async {
    final songs = await _music(query, 5);
    final known = {for (final s in songs) s.videoId};
    final videos = await _videos(query, const [], 8);
    return [...songs, ...videos.where((v) => !known.contains(v.videoId))];
  }
}
