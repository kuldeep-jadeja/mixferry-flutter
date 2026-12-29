import 'dart:math';

import 'text.dart';

class Song {
  const Song({required this.title, required this.artists, required this.durationMs});
  final String title;
  final List<String> artists;
  final int durationMs;
}

class Candidate extends Song {
  const Candidate({
    required this.videoId,
    required super.title,
    required super.artists,
    required super.durationMs,
    this.album,
    this.imageUrl,
  });
  final String videoId;
  final String? album;
  final String? imageUrl;
}

typedef Match = ({Candidate candidate, double score});

/// Below this score we store "no match" instead of playing the wrong song.
const acceptScore = 0.75;

double _lengthScore(int a, int b) {
  final seconds = (a - b).abs() / 1000;
  if (seconds <= 2) return 1;
  if (seconds <= 5) return 0.8;
  if (seconds <= 10) return 0.4;
  return 0;
}

double _artistScore(List<String> wanted, List<String> found) {
  final credit = ' ${normalize(found.join(' '))} ';
  final names = wanted.map(normalize).where((n) => n.isNotEmpty);
  if (names.any((name) => credit.contains(' $name '))) return 1;
  return names.fold(0.0, (best, name) => max(best, similarity(name, credit)));
}

double scoreCandidate(Song song, Candidate candidate) {
  if (versionOf(song.title) != versionOf(candidate.title)) return 0;
  final artist = _artistScore(song.artists, candidate.artists);
  final length = _lengthScore(song.durationMs, candidate.durationMs);
  // A shared title alone proves nothing: many songs are called "Home".
  if (artist == 0 || length == 0) return 0;
  final title = max(
    similarity(song.title, candidate.title),
    similarity(stripCredits(song.title), stripCredits(candidate.title)),
  );
  return 0.45 * title + 0.25 * artist + 0.3 * length;
}

/// Acceptable candidates, best first. Equal scores keep the order of the search results.
List<Match> rankMatches(Song song, List<Candidate> candidates) {
  final scored = [
    for (final (i, c) in candidates.indexed) (at: i, candidate: c, score: scoreCandidate(song, c)),
  ].where((m) => m.score >= acceptScore).toList();
  // Dart's sort is not stable, so the place in the results breaks a tie.
  scored.sort((a, b) {
    final byScore = b.score.compareTo(a.score);
    return byScore != 0 ? byScore : a.at.compareTo(b.at);
  });
  return [for (final m in scored) (candidate: m.candidate, score: m.score)];
}
