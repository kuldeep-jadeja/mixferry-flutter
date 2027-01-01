import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../core/match.dart';
import '../core/text.dart';
import 'backend.dart';
import 'errors.dart';
import 'models.dart';

/*
 * YouTube's search and its lists of songs are not an official interface.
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
    run['navigationEndpoint']?['browseEndpoint']?['browseEndpointContextSupportedConfigs']?['browseEndpointContextMusicConfig']?['pageType']
        as String?;

final _size = RegExp(r'=(?:w\d+-h\d+|s\d+).*$');
final _videoPicture = RegExp(r'^https://i\.ytimg\.com/vi/([^/]+)/');

/// A picture in the size that the app shows.
String? _picture(String? url) {
  // The picture of a video comes with a signature that may not last.
  final video = url == null ? null : _videoPicture.firstMatch(url)?[1];
  if (video != null) return 'https://i.ytimg.com/vi/$video/mqdefault.jpg';
  // Google's image server takes the size from the end of the address.
  return url?.replaceFirst(_size, '=w226-h226-l90-rj');
}

/// The songs in an answer of YouTube Music: what a search found, or the entries of a playlist.
List<Candidate> parseMusic(dynamic answer) {
  final songs = <Candidate>[];
  for (final item in _findAll(answer, 'musicResponsiveListItemRenderer')) {
    final id =
        item['playlistItemData']?['videoId'] ??
        _findAll(item['flexColumns'], 'videoId').firstOrNull ??
        _findAll(item['overlay'], 'videoId').firstOrNull;
    final title = _text(_runs(item, 0));
    final about = _runs(item, 1);
    // A playlist has the album and the length in columns of their own.
    final durationMs = about
        .followedBy(_findAll(item['fixedColumns'], 'runs').expand((runs) => runs as List))
        .map((r) => parseClock(r['text'] as String))
        .nonNulls
        .lastOrNull;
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
            .followedBy(_runs(item, 2))
            .where((r) => _pageType(r) == 'MUSIC_PAGE_TYPE_ALBUM')
            .map((r) => r['text'] as String)
            .firstOrNull,
        imageUrl: _picture(image),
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

final _count = RegExp(r'^([\d,]+) (?:track|song|video)s?$');

/// The name of a playlist and who made it. Null when the answer does not say, as for an album.
({String title, String? madeBy, String? imageUrl, int? total})? parsePlaylistHead(dynamic answer) {
  final head = _findAll(answer, 'musicResponsiveHeaderRenderer').firstOrNull;
  if (head == null) return null;
  List<dynamic> runs(String key) => head[key]?['runs'] as List? ?? const [];
  final madeBy =
      head['facepile']?['avatarStackViewModel']?['text']?['content'] as String? ??
      _text(runs('straplineTextOne'));
  final images = _findAll(head['thumbnail'], 'thumbnails').firstOrNull as List? ?? const [];
  final total = runs('secondSubtitle').map((r) => _count.firstMatch(r['text'] as String)?[1]).nonNulls;
  return (
    title: _text(runs('title')),
    madeBy: madeBy.isEmpty ? null : madeBy,
    imageUrl: _picture(images.firstOrNull?['url'] as String?),
    total: total.isEmpty ? null : int.parse(total.first.replaceAll(',', '')),
  );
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

  Future<dynamic> _ask(
    String host,
    String name,
    String version,
    String path,
    Map<String, Object?> what,
  ) async {
    final response = await _client
        .post(
          Uri.https(host, '/youtubei/v1/$path', {'prettyPrint': 'false'}),
          headers: {
            'Content-Type': 'application/json',
            'User-Agent': 'Mozilla/5.0',
            'Origin': 'https://$host',
          },
          body: jsonEncode({
            'context': {
              'client': {'clientName': name, 'clientVersion': version, 'hl': 'en', 'gl': 'US'},
            },
            ...what,
          }),
        )
        .timeout(const Duration(seconds: 15));
    _check(response);
    if (response.statusCode != 200) throw UserError('YouTube answered ${response.statusCode}');
    return jsonDecode(utf8.decode(response.bodyBytes));
  }

  Future<dynamic> _askMusic(String path, Map<String, Object?> what) =>
      _ask('music.youtube.com', 'WEB_REMIX', '1.20250310.01.00', path, what);

  Future<List<Candidate>> _music(String query, int limit) async => parseMusic(
    await _askMusic('search', {
      'query': query,
      'params': 'EgWKAQIIAWoKEAkQBRAKEAMQBA==', // songs only
    }),
  ).take(limit).toList();

  Future<List<Candidate>> _videos(String query, List<String> artists, int limit) async => parseVideos(
    await _ask('www.youtube.com', 'WEB', '2.20250312.04.00', 'search', {
      'query': query,
      'params': 'EgIQAQ==', // videos only
    }),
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

  /// A public or unlisted playlist, with at most [limit] songs. YouTube gives about 100 at a time.
  /// Every entry is a video already, so there is nothing to search for.
  Future<ImportedPlaylist> readPlaylist(String id, int limit) async {
    final first = await _askMusic('browse', {'browseId': 'VL$id'});
    final head = parsePlaylistHead(first);
    // Only the playlist itself: YouTube can suggest other songs below it.
    var page = _findAll(first, 'musicPlaylistShelfRenderer').firstOrNull?['contents'];
    if (page == null) {
      // YouTube gives the same empty answer for a private playlist and for one that is not there.
      if (first['contents'] == null) {
        throw const PermanentError('Playlist not found. Make sure it is public or unlisted on YouTube.');
      }
      throw const UserError("YouTube's answer has changed: no playlist found in it");
    }
    final songs = <Candidate>[];
    var entries = 0;
    while (page is List) {
      songs.addAll(parseMusic(page));
      final count = page.where((e) => e['musicResponsiveListItemRenderer'] != null).length;
      entries += count;
      final next = count == 0
          ? null
          : _findAll(page.last['continuationItemRenderer'], 'token').firstOrNull as String?;
      if (next == null || entries >= limit) break;
      page = _findAll(await _askMusic('browse', {'continuation': next}), 'continuationItems').firstOrNull;
      // Half a playlist must not look like a whole one.
      if (page == null) throw const UserError('YouTube did not give the rest of the playlist');
    }
    if (songs.isEmpty) throw const PermanentError('This playlist has no videos that can be played.');
    // An album comes without a head, but its songs say what it is.
    final album = songs.first.album;
    final isAlbum = album != null && songs.every((s) => s.album == album);
    final title = head?.title ?? '';
    final total = max(head?.total ?? 0, entries);
    // Much less than YouTube promised: the answer may have been cut off.
    final isCut = entries < limit && total > entries * 1.1 + 5;
    return ImportedPlaylist(
      title: title.isNotEmpty
          ? title
          : isAlbum
          ? album
          : 'YouTube playlist',
      madeBy: head?.madeBy ?? (isAlbum ? songs.first.artists.firstOrNull : null),
      imageUrl: head?.imageUrl ?? songs.first.imageUrl,
      total: isCut ? null : total,
      tracks: [for (final s in songs.take(limit)) _entry(s, head?.madeBy)],
    );
  }

  static Track _entry(Candidate video, String? madeBy) {
    final title = readVideoTitle(video.title, video.artists).title;
    return Track(
      id: 'youtube:${video.videoId}',
      title: title.isEmpty ? video.title : title,
      // The songs of an album do not repeat its artist.
      artists: video.artists.isEmpty ? [?madeBy] : video.artists,
      album: video.album,
      durationMs: video.durationMs,
      imageUrl: video.imageUrl ?? 'https://i.ytimg.com/vi/${video.videoId}/mqdefault.jpg',
      status: TrackStatus.matched,
      youtubeId: video.videoId,
    );
  }
}
