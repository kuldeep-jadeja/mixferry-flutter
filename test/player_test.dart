import 'package:flutter_test/flutter_test.dart';
import 'package:mixferry/core/queue.dart';
import 'package:mixferry/data/models.dart';
import 'package:mixferry/data/store.dart';
import 'package:mixferry/state/player.dart';

Track _song(String id, {bool canPlay = true}) => Track(
  id: id,
  title: id,
  artists: const ['Someone'],
  durationMs: 200000,
  status: canPlay ? TrackStatus.matched : TrackStatus.pending,
  youtubeId: canPlay ? id : null,
);

List<Track> _songs(String ids) => [for (final id in ids.split('')) _song(id)];

void main() {
  String next(Player p) => p.upcoming.map((s) => s.track.id).join();

  test('changes to the queue by hand', () {
    final p = Player()..start('list', _songs('abcde'), 1);
    expect(next(p), 'cde');
    p.moveUpcoming(2, 0);
    expect(next(p), 'ecd');
    p.moveUpcoming(0, 2);
    expect(next(p), 'cde');
    p.moveUpcoming(0, 1);
    expect(next(p), 'dce');
    p.playNext(_song('x'));
    p.append(_song('y'));
    expect(next(p), 'xdcey');
    p.drop(p.upcoming[1]);
    expect(next(p), 'xcey');
    expect(p.track!.id, 'b');
    p.jump(p.upcoming[2]);
    expect((p.track!.id, next(p)), ('e', 'y'));
    // Shuffle on and off comes back to the order that the user made.
    p.toggleShuffle();
    p.toggleShuffle();
    expect(p.queue.items.map((t) => t.id).join(), 'abxcey');
    expect((p.track!.id, next(p)), ('e', 'y'));
  });

  test('songs without a video are passed over when the queue is moved', () {
    final p = Player()..start('list', [_song('a'), _song('b'), _song('-', canPlay: false), _song('c')], 0);
    expect(next(p), 'bc');
    p.moveUpcoming(1, 0);
    expect(next(p), 'cb');
    p.moveUpcoming(0, 1);
    expect(next(p), 'bc');
  });

  test('a queue changed by hand keeps its order when the playlist is loaded again', () {
    final p = Player()..start('list', [..._songs('ab'), _song('-', canPlay: false)], 0);
    p.playNext(_song('x'));
    p.sync('list', [..._songs('ab'), _song('-').resolved(TrackStatus.matched, youtubeId: 'found')]);
    expect(next(p), 'xb-');
    // Another start follows its playlist again.
    p.start('list', _songs('ab'), 0);
    p.sync('list', _songs('abc'));
    expect(next(p), 'bc');
  });

  test('adding to an empty queue plays the song', () {
    final p = Player()..append(_song('a'));
    expect((p.track!.id, p.queue.playing), ('a', true));
  });

  test('the queue and the place come back after a restart, paused', () async {
    final store = MemoryStore();
    final p = Player(store)..start('list', _songs('abc'), 0);
    p
      ..playNext(_song('x'))
      ..cycleRepeat()
      ..next()
      ..moved(42, 200);
    await p.flush();
    final again = await Player.open(store);
    expect((again.track!.id, next(again)), ('x', 'bc'));
    expect((again.listId, again.queue.repeat, again.queue.playing), ('list', Repeat.all, false));
    expect((again.startAt, again.place.value.at), (42, 42));
    // The next song begins at its beginning.
    again.next();
    expect((again.startAt, again.place.value.at), (0, 0));
    p.dispose();
    again.dispose();
  });

  test('a song that ended begins again after a restart', () async {
    final store = MemoryStore();
    final p = Player(store)
      ..start('list', _songs('a'), 0)
      ..moved(199.6, 200)
      ..next(ended: true);
    await p.flush();
    expect((p.queue.playing, (await Player.open(store)).startAt), (false, 0));
    // A place that was chosen before the video is there counts as well.
    p.seek(30);
    expect(p.startAt, 30);
    p.dispose();
  });

  test('a song to play next stays next when shuffle goes off', () {
    final p = Player()..start('list', _songs('abcd'), 0);
    p.toggleShuffle();
    p.playNext(_song('x'));
    expect(next(p)[0], 'x');
    p.toggleShuffle();
    expect((p.track!.id, next(p)), ('a', 'xbcd'));
  });

  test('a damaged queue is left out', () async {
    for (final text in [
      '[]',
      '{}',
      '{"items":[],"order":[3],"at":0,"shuffled":false,"by_hand":false,"repeat":"off"}',
    ]) {
      final store = MemoryStore()..values['queue'] = text;
      expect((await Player.open(store)).track, isNull, reason: text);
    }
  });

  testWidgets('the sleep timer stops the music', (tester) async {
    var pauses = 0;
    final p = Player()
      ..start('list', _songs('abc'), 0)
      ..pauseVideo = (() => pauses++);
    p.sleepIn(const Duration(minutes: 15));
    await tester.pump(const Duration(minutes: 14));
    expect((p.queue.playing, p.sleeps), (true, true));
    await tester.pump(const Duration(minutes: 2));
    expect((p.queue.playing, p.sleeps, pauses), (false, false, 1));

    p.setPlaying(true);
    p.sleepIn(const Duration(minutes: 15));
    p.sleepAfterSong();
    await tester.pump(const Duration(minutes: 20));
    expect(p.queue.playing, isTrue);
    p.next(ended: true);
    expect((p.track!.id, p.queue.playing, p.sleeps), ('a', false, false));
    p
      ..setPlaying(true)
      ..next(ended: true);
    expect((p.track!.id, p.queue.playing), ('b', true));
    p.dispose();
  });
}
