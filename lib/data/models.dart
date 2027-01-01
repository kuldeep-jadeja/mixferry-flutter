import '../core/playlist_link.dart';

enum ImportStatus { queued, imported, failed }

enum TrackStatus {
  pending('pending'),
  matched('matched'),
  noMatch('no_match');

  const TrackStatus(this.wire);
  final String wire;
  static TrackStatus of(Object? wire) => values.firstWhere((s) => s.wire == wire);
}

/// Where a stored playlist came from. Null for one that was made here.
PlaylistLink? readSource(Map<String, dynamic> row) => switch (row) {
  {'spotify_id': final String id} => PlaylistLink(Source.spotify, id),
  {'youtube_id': final String id} => PlaylistLink(Source.youtube, id),
  _ => null,
};

/// A playlist as its source gave it.
class ImportedPlaylist {
  const ImportedPlaylist({required this.title, this.madeBy, this.imageUrl, this.total, required this.tracks});
  final String title;
  final String? madeBy;
  final String? imageUrl;

  /// Null when there may be more songs than we could read.
  final int? total;
  final List<Track> tracks;
}

/// One line of the library, with counted progress.
class Playlist {
  const Playlist({
    required this.id,
    this.from,
    this.title,
    this.madeBy,
    this.imageUrl,
    required this.status,
    this.error,
    this.sourceTotal,
    this.tracks = 0,
    this.pending = 0,
    this.noMatch = 0,
  });

  factory Playlist.fromJson(Map<String, dynamic> row) => Playlist(
    id: row['id'] as String,
    from: readSource(row),
    title: row['title'] as String?,
    madeBy: row['made_by'] as String?,
    imageUrl: row['image_url'] as String?,
    status: ImportStatus.values.byName(row['status'] as String),
    error: row['error'] as String?,
    sourceTotal: row['source_total'] as int?,
    tracks: row['tracks'] as int,
    pending: row['pending'] as int,
    noMatch: row['no_match'] as int,
  );

  final String id;

  /// Null for a playlist that was made here.
  final PlaylistLink? from;
  final String? title;
  final String? madeBy;
  final String? imageUrl;
  final ImportStatus status;
  final String? error;
  final int? sourceTotal;
  final int tracks;
  final int pending;
  final int noMatch;

  /// Made here, not brought over.
  bool get isOwn => from == null;
  bool get isMoving => status == ImportStatus.queued || pending > 0;
  String get name => title ?? 'New playlist';
}

class Track {
  const Track({
    required this.id,
    required this.title,
    required this.artists,
    this.album,
    required this.durationMs,
    this.imageUrl,
    required this.status,
    this.youtubeId,
    this.songKey,
  });

  factory Track.fromJson(Map<String, dynamic> row) => Track(
    id: (row['id'] ?? row['youtube_id']) as String,
    title: row['title'] as String,
    artists: List<String>.from(row['artists'] as List),
    album: row['album'] as String?,
    durationMs: row['duration_ms'] as int,
    imageUrl: row['image_url'] as String?,
    // Search results have no status: they always have a video.
    status: row['status'] == null ? TrackStatus.matched : TrackStatus.of(row['status']),
    youtubeId: row['youtube_id'] as String?,
    songKey: row['song_key'] as String?,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'artists': artists,
    'album': album,
    'duration_ms': durationMs,
    'image_url': imageUrl,
    'status': status.wire,
    'youtube_id': youtubeId,
    'song_key': songKey,
  };

  /// The same song with a new answer from the search. No video means that none was good enough.
  Track resolved(TrackStatus status, {String? youtubeId, String? album, String? imageUrl}) => Track(
    id: id,
    title: title,
    artists: artists,
    durationMs: durationMs,
    songKey: songKey,
    status: status,
    youtubeId: youtubeId,
    album: album,
    imageUrl: imageUrl,
  );

  final String id;
  final String title;
  final List<String> artists;
  final String? album;
  final int durationMs;
  final String? imageUrl;
  final TrackStatus status;
  final String? youtubeId;

  /// Recognises the same recording under another Spotify id. Only songs from Spotify have one.
  final String? songKey;

  bool get canPlay => youtubeId != null;
}

class SearchAnswer {
  const SearchAnswer(this.id, this.results);
  final String id;
  final List<Track> results;
}
