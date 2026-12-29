import 'package:unorm_dart/unorm_dart.dart' as unorm;

/// Words that mark a different recording of the same song.
const _versionWords = [
  'live', 'remix', 'cover', 'karaoke', 'instrumental', 'acoustic', 'demo', //
  'sped up', 'slowed', 'reverb', '8d', 'nightcore',
];

/// These are also ordinary title words, so they must sit in brackets or after a dash.
const _markerOnly = {'live', 'cover', 'demo', 'acoustic'};

final _accents = RegExp('[\u0300-\u036f]');
final _quotes = RegExp("['’‘`´]");
final _notWord = RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true);

/// Lower-case and strip punctuation. Keeps every script: only Latin accents are folded.
String normalize(String value) => unorm
    .nfc(unorm.nfkd(value).replaceAll(_accents, ''))
    .toLowerCase()
    .replaceAll(_quotes, '')
    .replaceAll(_notWord, ' ')
    .trim();

final _credits = RegExp(
  r'\s*[(\[](?:feat|ft|featuring|with|from)\b[^)\]]*[)\]]',
  unicode: true,
  caseSensitive: false,
);
final _trailingCredits = RegExp(
  r'\s+(?:-\s+from|feat\.|ft\.)\s.*$',
  unicode: true,
  caseSensitive: false,
);
final _remaster = RegExp(
  r'\s*[(\[\-]\s*(?:\d{4}\s+)?remaster(?:ed)?(?:\s+\d{4})?(?:\s+version)?\s*[)\]]?',
  unicode: true,
  caseSensitive: false,
);

/// Remove credits and remaster notes, which name the same recording. Keeps "(Remix)" and "(Live)".
String stripCredits(String title) => title
    .replaceAll(_credits, '')
    .replaceFirst(_trailingCredits, '')
    .replaceAll(_remaster, '')
    .trim();

final _marker = RegExp(
  r'[(\[]([^)\]]*)[)\]]|\s[\-–|]\s(.+)$',
  unicode: true,
);
final _creditStart = RegExp(
  r'^(?:feat|ft|featuring|with|from)\b',
  unicode: true,
  caseSensitive: false,
);

/// The version words in a title. "Live" counts only as a marker, so "Live Forever" stays a plain title.
String versionOf(String title) {
  final markers = _marker
      .allMatches(title)
      .map((m) => m[1] ?? m[2] ?? '')
      .where((part) => !_creditStart.hasMatch(part))
      .map(normalize)
      .join(' ');
  final inMarkers = ' $markers ';
  final inTitle = ' ${normalize(title)} ';
  return _versionWords
      .where((w) => (_markerOnly.contains(w) ? inMarkers : inTitle).contains(' $w '))
      .join('+');
}

/// Same key = same recording. Length is compared separately, because sources differ by a second or two.
String songKey(String title, List<String> artists) {
  final stripped = normalize(stripCredits(title));
  final base = stripped.isEmpty ? normalize(title) : stripped;
  final artist = artists.isEmpty ? '' : normalize(artists.first);
  return [base, artist, versionOf(title)].join('|');
}

Set<String> _words(String value) =>
    normalize(value).split(' ').where((w) => w.isNotEmpty).toSet();

/// Word overlap from 0 to 1 (Dice coefficient).
double similarity(String a, String b) {
  final left = _words(a), right = _words(b);
  if (left.isEmpty || right.isEmpty) return 0;
  return 2 * left.intersection(right).length / (left.length + right.length);
}
