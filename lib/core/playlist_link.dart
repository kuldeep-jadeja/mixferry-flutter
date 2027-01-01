/// Where playlists can come from.
enum Source {
  spotify('Spotify'),
  youtube('YouTube');

  const Source(this.label);
  final String label;
}

/// One playlist at Spotify or YouTube.
class PlaylistLink {
  const PlaylistLink(this.source, this.id);
  final Source source;
  final String id;

  static final _spotifyId = RegExp(r'^[A-Za-z0-9]{22}$');
  static final _youtubeId = RegExp(r'^[A-Za-z0-9_-]{2,100}$');

  /// False for an id that did not come from a link, for example in a damaged backup.
  bool get isValid => (source == Source.spotify ? _spotifyId : _youtubeId).hasMatch(id);

  /// Why this list cannot be read. Null for a list that can.
  String? get problem {
    if (source != Source.youtube) return null;
    if (const {'WL', 'LL', 'LM'}.contains(id)) {
      return 'Only you can see this list on YouTube. Save its songs to a public or unlisted playlist, '
          'then use the link of that one.';
    }
    // Only youtube.com itself knows these, in another form than all other lists.
    if (id.startsWith('UU')) {
      return 'This is everything that one channel uploaded, which cannot come across. Use the link of one of '
          'its playlists.';
    }
    // The lists that YouTube Music puts together for everybody start with RDCLAK.
    if (id.startsWith('RD') && !id.startsWith('RDCLAK')) {
      return 'This is a mix that YouTube makes up as you listen. Save its songs to a playlist, '
          'then use the link of that one.';
    }
    return null;
  }

  @override
  bool operator ==(Object other) => other is PlaylistLink && other.source == source && other.id == id;
  @override
  int get hashCode => Object.hash(source, id);
}

final _uri = RegExp(r'^spotify:playlist:([A-Za-z0-9]{22})$');
final _http = RegExp(r'^https?://', caseSensitive: false);
final _path = RegExp(r'^/(?:intl-[a-z-]+/)?(?:embed/)?playlist/([A-Za-z0-9]{22})/?$', caseSensitive: false);
const _youtubeHosts = {'youtube.com', 'www.youtube.com', 'm.youtube.com', 'music.youtube.com', 'youtu.be'};

/// Read the playlist from a link or a Spotify URI. Returns null for anything else.
PlaylistLink? parsePlaylistLink(String input) {
  final text = input.trim();
  final uri = _uri.firstMatch(text);
  if (uri != null) return PlaylistLink(Source.spotify, uri[1]!);
  final url = Uri.tryParse(_http.hasMatch(text) ? text : 'https://$text');
  if (url == null) return null;
  if (url.host == 'open.spotify.com') {
    final id = _path.firstMatch(url.path)?[1];
    return id == null ? null : PlaylistLink(Source.spotify, id);
  }
  if (!_youtubeHosts.contains(url.host)) return null;
  // Also in the link of a video that plays as a part of the list.
  final link = PlaylistLink(Source.youtube, _list(url) ?? '');
  return link.isValid ? link : null;
}

String? _list(Uri url) {
  try {
    return url.queryParameters['list'];
  } on FormatException {
    // A % that stands for nothing.
    return null;
  }
}

final _anyLink = RegExp(r'(?:https?://|spotify:)\S+', caseSensitive: false);

/// Find a playlist in a text that another app shared: it can have words around the link.
PlaylistLink? findPlaylistLink(String text) =>
    parsePlaylistLink(text) ??
    _anyLink.allMatches(text).map((m) => parsePlaylistLink(m[0]!)).nonNulls.firstOrNull;
