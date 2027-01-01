// The tests of the original's packages/core, one to one.
import 'package:flutter_test/flutter_test.dart';
import 'package:mixferry/core/match.dart';
import 'package:mixferry/core/queue.dart';
import 'package:mixferry/core/playlist_link.dart';
import 'package:mixferry/core/text.dart';

void main() {
  group('songKey', () {
    bool same(String t1, String a1, String t2, String a2) => songKey(t1, [a1]) == songKey(t2, [a2]);
    test('keeps songs in other scripts apart', () {
      expect(same('तुम ही हो', 'Arijit Singh', 'चन्ना मेरेया', 'Arijit Singh'), isFalse);
      expect(same('봄날', 'BTS', '피 땀 눈물', 'BTS'), isFalse);
    });
    test('keeps other versions apart', () {
      expect(same('Levels', 'Avicii', 'Levels (Remix)', 'Avicii'), isFalse);
      expect(same('Yellow', 'Coldplay', 'Yellow - Live in Buenos Aires', 'Coldplay'), isFalse);
    });
    test('joins names of one recording', () {
      expect(same('Under Pressure (feat. David Bowie)', 'Queen', 'Under Pressure', 'Queen'), isTrue);
      expect(same('Bohemian Rhapsody - Remastered 2011', 'Queen', 'Bohemian Rhapsody', 'Queen'), isTrue);
      expect(same('Halo', 'Beyoncé', 'HALO', 'Beyonce'), isTrue);
    });
    test('never makes an empty title', () {
      expect(songKey('(Remastered)', ['X']).startsWith('|'), isFalse);
    });
  });

  test('versionOf reads markers, not ordinary words', () {
    expect(versionOf('Live Forever'), '');
    expect(versionOf('Undercover'), '');
    expect(versionOf('Wonderwall (Live)'), 'live');
    expect(versionOf('Song (feat. Live)'), '');
  });

  test('normalize keeps vowel signs and folds accents', () {
    expect(normalize('Déjà Vu!'), 'deja vu');
    expect(normalize('तुम ही'), 'तुम ही');
  });

  group('matching', () {
    const song = Song(title: 'Yellow', artists: ['Coldplay'], durationMs: 266000);
    Candidate video(String title, String artist, int seconds, [String id = 'aaaaaaaaaaa']) =>
        Candidate(videoId: id, title: title, artists: [artist], durationMs: seconds * 1000);
    test('accepts the right song', () {
      expect(scoreCandidate(song, video('Yellow', 'Coldplay', 267)), closeTo(1, 1e-9));
    });
    test('rejects wrong artist, version or length', () {
      expect(
        rankMatches(song, [
          video('Yellow', 'Some Tribute Band', 266),
          video('Yellow (Live)', 'Coldplay', 266),
          video('Yellow', 'Coldplay', 400),
          video('Clocks', 'Coldplay', 266),
        ]),
        isEmpty,
      );
    });
    test('puts the best first', () {
      final ranked = rankMatches(song, [
        video('Yellow', 'Coldplay', 274, 'bbbbbbbbbbb'),
        video('Yellow', 'Coldplay', 266),
      ]);
      expect(ranked.map((m) => m.candidate.videoId), ['aaaaaaaaaaa', 'bbbbbbbbbbb']);
    });
  });

  group('queue', () {
    const empty = PlayQueue<String>();
    String id(String item) => item;

    test('shuffle plays each track once, then stops', () {
      final items = List.generate(40, (i) => i);
      for (var run = 0; run < 50; run++) {
        var q = const PlayQueue<int>().start(items, 7, shuffled: true);
        final heard = [q.current!];
        while ((q = q.next(ended: true)).playing) {
          heard.add(q.current!);
        }
        expect(heard.first, 7);
        expect(heard..sort(), items);
      }
    });
    test('repeats', () {
      var q = empty.start(['a', 'b'], 1).cycleRepeat();
      expect(q.next(ended: true).current, 'a');
      q = q.cycleRepeat();
      expect(q.next(ended: true).current, 'b');
      expect(q.next(ended: true).play, greaterThan(q.play));
    });
    test('goes on after a broken video, also with "repeat one"', () {
      final q = empty.start(['a', 'b'], 0).cycleRepeat().cycleRepeat();
      expect(q.repeat, Repeat.one);
      expect(q.next(ended: true).current, 'a');
      expect(q.next(ended: true, broken: true).current, 'b');
      expect(empty.start(['a'], 0).next(ended: true, broken: true).playing, isFalse);
    });
    test('changes a track in its place and starts it again', () {
      final q = empty.start(['a', 'b', 'c'], 1).replaceItems(['a', 'c'], id);
      final changed = q.mapItems((s) => s == 'b' ? 'B' : s);
      expect((changed.current, changed.play, changed.gone), ('B', q.play, q.gone));
      expect(changed.next().items, ['a', 'c']);
      expect(changed.restart().play, greaterThan(q.play));
      expect(empty.restart(), same(empty));
    });
    test('keeps the track when shuffle changes', () {
      final q = const PlayQueue<int>().start(List.generate(40, (i) => i), 12);
      expect(q.setShuffle(true).current, 12);
      expect(q.setShuffle(true).setShuffle(false).next().current, 13);
    });
    test('skips songs without a video until they get one', () {
      bool ready((int, bool) song) => song.$2;
      final list = [(0, false), (1, true), (2, false), (3, true)];
      var q = const PlayQueue<(int, bool)>().start(list, null, shuffled: false, canPlay: ready);
      expect(q.current!.$1, 1);
      expect(q.next(ended: true, canPlay: ready).current!.$1, 3);
      expect(q.previous(canPlay: ready).current!.$1, 1);
      q = q.replaceItems([for (final s in list) (s.$1, true)], (s) => s.$1);
      expect(q.next(ended: true, canPlay: ready).current!.$1, 2);
      expect(q.start([(9, false)], null, shuffled: true, canPlay: ready), same(q));
    });
    test('follows songs that are added and removed', () {
      final q = empty.start(['a', 'b', 'c', 'b'], 2);
      final changed = q.replaceItems(['b', 'c', 'b', 'd'], id);
      expect(changed.current, 'c');
      expect(changed.play, q.play);
      expect(changed.next().next().current, 'd');
      expect(empty.replaceItems(['a'], id).items, isEmpty);

      final reordered = empty.start(['a', 'b', 'c'], 0).replaceItems(['b', 'a', 'c'], id);
      expect([reordered.current, reordered.next().current, reordered.previous().current], ['a', 'c', 'b']);

      var shuffled = empty.start(['a', 'b', 'c', 'b'], 2, shuffled: true).replaceItems([
        'b',
        'c',
        'b',
        'd',
      ], id);
      final heard = [shuffled.current!];
      while ((shuffled = shuffled.next(ended: true)).playing) {
        heard.add(shuffled.current!);
      }
      expect(heard.first, 'c');
      expect(heard..sort(), ['b', 'b', 'c', 'd']);
    });
    test('lets a removed song finish, then forgets it', () {
      PlayQueue<String> playing(int index) => empty.start(['a', 'b', 'c'], index);
      var q = playing(0).replaceItems(['b', 'c'], id);
      expect(q.current, 'a');
      q = q.replaceItems(['c'], id);
      expect(q.current, 'a');
      q = q.cycleRepeat().next(ended: true);
      expect(q.items, ['c']);
      expect(q.next(ended: true).current, 'c');

      final middle = playing(1).replaceItems(['a', 'c'], id);
      expect(middle.next().current, 'c');
      expect(middle.previous().current, 'a');
      expect(middle.setShuffle(true).setShuffle(false).next().current, 'c');
      final last = playing(2).replaceItems(['a', 'b'], id).cycleRepeat().next(ended: true);
      expect(last.current, 'a');
      expect(last.items, ['a', 'b']);
      expect(playing(0).replaceItems([], id).cycleRepeat().next(ended: true).playing, isFalse);

      // The second "a" plays and is removed; the first one stays.
      final twice = empty.start(['a', 'b', 'a'], 2).replaceItems(['a', 'b', 'd'], id);
      expect(twice.next().current, 'd');
    });
    test('handles the ends and an empty queue', () {
      final q = empty.start(['a'], 0);
      expect(q.next(), same(q));
      expect(q.previous().current, 'a');
      expect(empty.next().playing, isFalse);
    });
  });

  test('parsePlaylistLink', () {
    const id = '37i9dQZF1DXcBWIGoYBM5M';
    for (final ok in [
      'https://open.spotify.com/playlist/$id?si=x',
      'open.spotify.com/intl-de/playlist/$id',
      'spotify:playlist:$id',
      ' https://open.spotify.com/embed/playlist/$id ',
    ]) {
      expect(parsePlaylistLink(ok), const PlaylistLink(Source.spotify, id), reason: ok);
    }
    for (final bad in [
      '',
      'hello',
      'https://open.spotify.com/album/$id',
      'https://evil.com/open.spotify.com/playlist/$id',
      'https://open.spotify.com.evil.com/playlist/$id',
      'https://open.spotify.com/playlist/short',
    ]) {
      expect(parsePlaylistLink(bad), isNull, reason: bad);
      expect(findPlaylistLink('Look: $bad'), isNull, reason: bad);
    }
    expect(findPlaylistLink('Listen to this\nhttps://open.spotify.com/playlist/$id?si=x now')?.id, id);
  });

  test('reads YouTube playlist links', () {
    const id = 'PLMC9KNkIncKtPzgY-5rmhvj7fax8fdxoj';
    for (final ok in [
      'https://www.youtube.com/playlist?list=$id',
      'https://youtube.com/playlist?list=$id&si=abc',
      'm.youtube.com/playlist?list=$id',
      'https://music.youtube.com/playlist?list=$id&feature=shared',
      'https://www.youtube.com/watch?v=kPa7bsKwL-c&list=$id&index=2',
      'https://youtu.be/kPa7bsKwL-c?list=$id',
      'My mix https://youtube.com/playlist?list=$id look',
    ]) {
      expect(findPlaylistLink(ok), const PlaylistLink(Source.youtube, id), reason: ok);
      expect(findPlaylistLink(ok)!.problem, isNull);
    }
    for (final bad in [
      'https://www.youtube.com/watch?v=kPa7bsKwL-c',
      'https://youtu.be/kPa7bsKwL-c',
      'https://www.youtube.com/playlist?list=',
      'https://www.youtube.com/playlist?list=../x',
      'https://www.youtube.com/playlist?list=%E0%A4%A',
      'https://youtube.com.evil.com/playlist?list=$id',
      'https://evil.com/playlist?list=$id',
    ]) {
      expect(findPlaylistLink(bad), isNull, reason: bad);
    }
    String? problem(String list) => parsePlaylistLink('https://youtube.com/playlist?list=$list')!.problem;
    expect(problem('WL'), contains('Only you'));
    expect(problem('RDkPa7bsKwL-c'), contains('a mix'));
    expect(problem('UUuAXFkgsw1L7xaCfnd5JJOw'), contains('one channel'));
    expect(problem('RDCLAK5uy_kmPRjHDECIcuVwnKsx2Ng7fyNgFKWNJFs'), isNull);
  });
}
