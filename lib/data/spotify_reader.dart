import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/text.dart';
import 'backend.dart';
import 'errors.dart';
import 'models.dart';

/*
 * Spotify's embed page and its anonymous token are not an official interface.
 * They can change without notice, so everything that depends on them stays in this file.
 */

class ImportedPlaylist {
  const ImportedPlaylist({
    required this.title,
    this.madeBy,
    this.imageUrl,
    this.total,
    required this.tracks,
  });
  final String title;
  final String? madeBy;
  final String? imageUrl;

  /// Null when there may be more songs than Spotify let us read.
  final int? total;
  final List<Track> tracks;
}

const _page = 100;
const _maxTracks = 2000;

class SpotifyReader {
  SpotifyReader(this._client);
  final http.Client _client;

  static final _data = RegExp(r'<script id="__NEXT_DATA__"[^>]*>([^<]+)<');
  static final _comma = RegExp(r',\s*');

  Future<http.Response> _get(String url, Map<String, String> headers) async {
    final response = await _client
        .get(Uri.parse(url), headers: headers)
        .timeout(const Duration(seconds: 15));
    if (response.statusCode == 429) {
      final wait = int.tryParse(response.headers['retry-after'] ?? '') ?? 60;
      throw SlowDownError('Spotify asked us to slow down', Duration(seconds: wait));
    }
    if (response.statusCode >= 500) throw UserError('Spotify answered ${response.statusCode}');
    return response;
  }

  static Track _track(String id, String title, List<String> artists, int durationMs) => Track(
    id: 'spotify:$id',
    title: title,
    artists: artists,
    durationMs: durationMs,
    status: TrackStatus.pending,
    songKey: songKey(title, artists),
  );

  Future<({int total, List<Track> tracks})> _readApi(String id, String token) async {
    final tracks = <Track>[];
    var total = 0;
    // Step by the page size. Removed tracks and podcasts leave gaps, so counting tracks would stop too early.
    for (var offset = 0; offset == 0 || (offset < total && offset < _maxTracks); offset += _page) {
      final response = await _get(
        'https://api.spotify.com/v1/playlists/$id/tracks?limit=$_page&offset=$offset',
        {'Authorization': 'Bearer $token'},
      );
      if (response.statusCode != 200) throw UserError('Spotify answered ${response.statusCode}');
      final page = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      total = page['total'] as int;
      for (final item in page['items'] as List) {
        final t = item['track'];
        if (t == null || t['id'] == null || item['is_local'] == true) continue;
        if (t['type'] != 'track' || (t['duration_ms'] ?? 0) == 0) continue;
        tracks.add(
          _track(
            t['id'] as String,
            t['name'] as String,
            [for (final a in t['artists'] as List) a['name'] as String],
            t['duration_ms'] as int,
          ),
        );
      }
    }
    return (total: total, tracks: tracks);
  }

  Future<ImportedPlaylist> read(String id) async {
    final response = await _get('https://open.spotify.com/embed/playlist/$id', {
      'User-Agent': 'Mozilla/5.0',
      'Accept': 'text/html',
    });
    final json = _data.firstMatch(utf8.decode(response.bodyBytes))?[1];
    if (json == null) throw const UserError("Spotify's page has changed: no data block found");
    final state = jsonDecode(json)['props']?['pageProps']?['state'];
    final entity = state?['data']?['entity'];
    final list = entity?['trackList'] as List?;
    if (list == null) {
      throw const PermanentError('Playlist not found. Make sure it is public on Spotify.');
    }

    final listed = [
      for (final t in list)
        if (t['entityType'] == 'track' && (t['duration'] as num) > 0)
          _track(
            (t['uri'] as String).split(':').last,
            t['title'] as String,
            (t['subtitle'] as String)
                .replaceAll('\u00a0', ' ')
                .split(_comma)
                .where((a) => a.isNotEmpty)
                .toList(),
            (t['duration'] as num).round(),
          ),
    ];
    // The page lists at most 100 songs. Only longer playlists need the API, which often refuses.
    final isComplete = list.length < _page;
    final token = state?['settings']?['session']?['accessToken'] as String?;
    ({int total, List<Track> tracks})? full;
    if (!isComplete && token != null) {
      try {
        full = await _readApi(id, token);
      } catch (e) {
        debugPrint('Spotify API: $e - using the first ${listed.length} songs');
      }
    }
    final tracks = full?.tracks ?? listed;
    if (tracks.isEmpty) throw const PermanentError('This playlist has no songs.');
    final madeBy = entity['subtitle'] as String?;
    return ImportedPlaylist(
      title: entity['name'] as String,
      madeBy: madeBy == null || madeBy.isEmpty ? null : madeBy,
      imageUrl:
          _firstUrl(entity['coverArt']?['sources']) ?? _firstUrl(entity['visualIdentity']?['image']),
      total: full?.total ?? (isComplete ? list.length : null),
      tracks: tracks,
    );
  }

  static String? _firstUrl(dynamic images) =>
      images is List && images.isNotEmpty ? images.first['url'] as String? : null;
}
