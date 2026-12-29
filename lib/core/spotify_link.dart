final _uri = RegExp(r'^spotify:playlist:([A-Za-z0-9]{22})$');
final _http = RegExp(r'^https?://', caseSensitive: false);
final _path = RegExp(r'^/(?:intl-[a-z-]+/)?(?:embed/)?playlist/([A-Za-z0-9]{22})/?$', caseSensitive: false);

/// Read the playlist id from a Spotify link or URI. Returns null for anything else.
String? parsePlaylistLink(String input) {
  final text = input.trim();
  final uri = _uri.firstMatch(text);
  if (uri != null) return uri[1];
  final url = Uri.tryParse(_http.hasMatch(text) ? text : 'https://$text');
  if (url == null || url.host != 'open.spotify.com') return null;
  return _path.firstMatch(url.path)?[1];
}

final _anyLink = RegExp(r'(?:https?://|spotify:)\S+', caseSensitive: false);

/// Find a playlist in a text that another app shared: it can have words around the link.
String? findPlaylistLink(String text) =>
    parsePlaylistLink(text) ??
    _anyLink.allMatches(text).map((m) => parsePlaylistLink(m[0]!)).nonNulls.firstOrNull;
