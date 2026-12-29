import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/queue.dart';
import '../data/models.dart';
import '../data/store.dart';

bool _canPlay(Track track) => track.canPlay;

/// Where the video is, in seconds. The length is 0 until YouTube has told it.
typedef Place = ({double at, double length});

/// A song that is still to come, with its place in the order of the queue.
typedef Upcoming = ({int at, Track track});

class Player extends ChangeNotifier {
  Player([this._store]);

  static const _queueName = 'queue';
  static const _placeName = 'place';

  /// Brings back the queue of the last visit, paused at the same place.
  static Future<Player> open(Store store) async {
    final player = Player(store);
    try {
      if (await store.read(_queueName) case final Map<String, dynamic> saved) player._restore(saved);
      if (await store.read(_placeName) case final Map<String, dynamic> saved
          when player.track != null && saved['id'] == player.track!.id) {
        final at = (saved['at'] as num).toDouble();
        player.startAt = at;
        player.place.value = (at: at, length: 0);
      }
    } catch (e) {
      debugPrint('The queue of the last visit cannot be read: $e');
      player.queue = const PlayQueue();
    }
    return player;
  }

  final Store? _store;
  PlayQueue<Track> queue = const PlayQueue();

  /// Which playlist the queue came from.
  String? listId;

  /// The user changed the queue. Then it no longer follows the songs of its playlist.
  bool _byHand = false;

  Track? get track => queue.current;

  /// Changes twice a second while a video plays, so it has its own listeners.
  final place = ValueNotifier<Place>((at: 0, length: 0));

  /// Where the current video has to begin. Only after a restart of the app this is not 0.
  double startAt = 0;

  /// The large player on a phone.
  bool full = false;

  /// Set by the panel that has the video.
  VoidCallback? pauseVideo;
  void Function(double seconds)? seekVideo;

  @override
  void dispose() {
    _saveTimer?.cancel();
    _sleepTimer?.cancel();
    place.dispose();
    super.dispose();
  }

  void _set(PlayQueue<Track> next) {
    if (identical(next, queue)) return;
    final isNewStart = next.play != queue.play;
    queue = next;
    if (isNewStart) {
      startAt = 0;
      place.value = (at: 0, length: 0);
    }
    _saveSoon();
    notifyListeners();
  }

  // Playing --------------------------------------------------------------------

  void start(String listId, List<Track> tracks, int? index, {bool? shuffled}) {
    final next = queue.start(tracks, index, shuffled: shuffled, canPlay: _canPlay);
    if (identical(next, queue)) return;
    this.listId = listId;
    _byHand = false;
    _set(next);
  }

  /// Newer data for a playlist. It matters only when the queue came from it.
  void sync(String listId, List<Track> tracks) {
    if (listId != this.listId) return;
    if (!_byHand) return _set(queue.replaceItems(tracks, (t) => t.id));
    final byId = {for (final t in tracks) t.id: t};
    _set(queue.mapItems((t) => byId[t.id] ?? t));
  }

  /// A song got another video. When it is the current one, the new video starts.
  void replaceVideo(Track track) {
    final isOther = this.track?.id == track.id && this.track?.youtubeId != track.youtubeId;
    final next = queue.mapItems((t) => t.id == track.id ? track : t);
    _set(isOther ? next.restart() : next);
  }

  /// The current video cannot be played, so go on without it.
  void skipBroken() => _set(queue.next(ended: true, broken: true, canPlay: _canPlay));

  void next({bool ended = false}) {
    final PlayQueue<Track> next;
    if (ended && sleepsAfterSong) {
      sleepsAfterSong = false;
      next = queue.withPlaying(false);
    } else {
      next = queue.next(ended: ended, canPlay: _canPlay);
    }
    if (ended && !next.playing) {
      // The music stops here. Later the song begins again, not at its last second.
      startAt = 0;
      place.value = (at: 0, length: place.value.length);
      unawaited(_savePlace());
    }
    _set(next);
  }

  void previous() => _set(queue.previous(canPlay: _canPlay));
  void toggleShuffle() => _set(queue.setShuffle(!queue.shuffled));
  void cycleRepeat() => _set(queue.cycleRepeat());
  void setPlaying(bool playing) {
    if (queue.playing == playing) return;
    _set(queue.withPlaying(playing));
    if (!playing) unawaited(_savePlace());
  }

  void setFull(bool value) {
    if (full == value) return;
    full = value;
    notifyListeners();
  }

  void seek(double seconds) {
    place.value = (at: seconds, length: place.value.length);
    // For a video that is not there yet.
    startAt = seconds;
    seekVideo?.call(seconds);
    unawaited(_savePlace());
  }

  /// What YouTube says about the time.
  void moved(double at, double length) {
    place.value = (at: at, length: length);
    if ((at - _savedPlace).abs() >= 5) unawaited(_savePlace());
    // A phone may hold back timers while its screen is off, but the video goes on.
    if (sleepsAt case final end? when !DateTime.now().isBefore(end)) _sleep();
  }

  // Up next --------------------------------------------------------------------

  List<Upcoming> get upcoming => [
    for (var at = queue.at + 1; at < queue.order.length; at++)
      if (queue.items[queue.order[at]] case final track when track.canPlay) (at: at, track: track),
  ];

  void jump(Upcoming song) => _set(queue.jump(song.at));

  void playNext(Track track) => _add(track, queue.playNext);
  void append(Track track) => _add(track, queue.append);

  void _add(Track track, PlayQueue<Track> Function(Track) add) {
    if (this.track == null) return start('queue', [track], 0);
    _byHand = true;
    _set(add(track));
  }

  /// Both are places in [upcoming]; [to] counts without the moved song.
  void moveUpcoming(int from, int to) {
    final songs = upcoming;
    final moved = songs.removeAt(from).at;
    var target = queue.order.length - 1;
    if (to < songs.length) target = songs[to].at - (songs[to].at > moved ? 1 : 0);
    _byHand = true;
    _set(queue.moveLater(moved, target));
  }

  void drop(Upcoming song) {
    _byHand = true;
    _set(queue.drop(song.at));
  }

  // Sleep timer ----------------------------------------------------------------

  Timer? _sleepTimer;

  /// When the music stops. Null when no time was set.
  DateTime? sleepsAt;
  bool sleepsAfterSong = false;
  bool get sleeps => sleepsAt != null || sleepsAfterSong;

  void sleepIn(Duration time) {
    cancelSleep();
    sleepsAt = DateTime.now().add(time);
    _sleepTimer = Timer(time, _sleep);
    notifyListeners();
  }

  void sleepAfterSong() {
    cancelSleep();
    sleepsAfterSong = true;
    notifyListeners();
  }

  void cancelSleep() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    sleepsAt = null;
    sleepsAfterSong = false;
    notifyListeners();
  }

  void _sleep() {
    cancelSleep();
    pauseVideo?.call();
    setPlaying(false);
  }

  // Remembering ----------------------------------------------------------------

  Timer? _saveTimer;
  double _savedPlace = 0;

  /// A long queue is a large file, so many quick changes become one write.
  void _saveSoon() {
    if (_store == null) return;
    _saveTimer ??= Timer(const Duration(seconds: 1), () => unawaited(flush()));
  }

  /// Write now, for example because the app goes to the background.
  Future<void> flush() async {
    final store = _store;
    if (store == null) return;
    if (_saveTimer != null) {
      _saveTimer!.cancel();
      _saveTimer = null;
      await store.write(_queueName, {
        'list': listId,
        'by_hand': _byHand,
        'items': queue.items,
        'order': queue.order,
        'at': queue.at,
        'gone': queue.gone,
        'shuffled': queue.shuffled,
        'repeat': queue.repeat.name,
      });
    }
    await _savePlace();
  }

  Future<void> _savePlace() async {
    final track = this.track;
    if (_store == null || track == null) return;
    _savedPlace = place.value.at;
    await _store.write(_placeName, {'id': track.id, 'at': _savedPlace});
  }

  void _restore(Map<String, dynamic> saved) {
    final items = [for (final t in saved['items'] as List) Track.fromJson(t as Map<String, dynamic>)];
    final order = (saved['order'] as List).cast<int>();
    final at = saved['at'] as int;
    // Every song has one place, and the current one is there. Anything else is not a queue.
    final isWhole =
        order.length == items.length &&
        order.toSet().length == order.length &&
        order.every((i) => i >= 0 && i < items.length) &&
        at >= 0 &&
        at < order.length &&
        items[order[at]].canPlay;
    final gone = saved['gone'] as int?;
    if (!isWhole || (gone != null && (gone < 0 || gone >= items.length))) return;
    listId = saved['list'] as String?;
    _byHand = saved['by_hand'] as bool;
    queue = PlayQueue(
      items: items,
      order: order,
      at: at,
      gone: gone,
      shuffled: saved['shuffled'] as bool,
      repeat: Repeat.values.byName(saved['repeat'] as String),
      play: 1,
    );
  }
}
