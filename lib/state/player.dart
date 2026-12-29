import 'package:flutter/foundation.dart';

import '../core/queue.dart';
import '../data/models.dart';

bool _canPlay(Track track) => track.canPlay;

class Player extends ChangeNotifier {
  PlayQueue<Track> queue = const PlayQueue();

  /// Which playlist the queue came from.
  String? listId;

  Track? get track => queue.current;

  /// The large player on a phone.
  bool full = false;

  void _set(PlayQueue<Track> next) {
    if (identical(next, queue)) return;
    queue = next;
    notifyListeners();
  }

  void start(String listId, List<Track> tracks, int? index, {bool? shuffled}) {
    final next = queue.start(tracks, index, shuffled: shuffled, canPlay: _canPlay);
    if (identical(next, queue)) return;
    this.listId = listId;
    _set(next);
  }

  /// Newer data for a playlist. It matters only when the queue came from it.
  void sync(String listId, List<Track> tracks) {
    if (listId == this.listId) _set(queue.replaceItems(tracks, (t) => t.id));
  }

  /// A song got another video. When it is the current one, the new video starts.
  void replaceVideo(Track track) {
    final isOther = this.track?.id == track.id && this.track?.youtubeId != track.youtubeId;
    final next = queue.mapItems((t) => t.id == track.id ? track : t);
    _set(isOther ? next.restart() : next);
  }

  /// The current video cannot be played, so go on without it.
  void skipBroken() => _set(queue.next(ended: true, broken: true, canPlay: _canPlay));
  void next({bool ended = false}) => _set(queue.next(ended: ended, canPlay: _canPlay));
  void previous() => _set(queue.previous(canPlay: _canPlay));
  void toggleShuffle() => _set(queue.setShuffle(!queue.shuffled));
  void cycleRepeat() => _set(queue.cycleRepeat());
  void setPlaying(bool playing) {
    if (queue.playing != playing) _set(queue.withPlaying(playing));
  }

  void setFull(bool value) {
    if (full == value) return;
    full = value;
    notifyListeners();
  }
}
