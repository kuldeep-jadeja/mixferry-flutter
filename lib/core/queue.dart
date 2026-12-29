import 'dart:math';

enum Repeat { off, all, one }

typedef CanPlay<T> = bool Function(T item);
bool _always(Object? _) => true;

List<int> _inOrder(int length) => List.generate(length, (i) => i);

List<int> _shuffledOrder(int length, int? first, Random? random) {
  final order = _inOrder(length)..remove(first);
  order.shuffle(random);
  return [?first, ...order];
}

/// The play queue. It holds its own list, so opening another playlist cannot change it.
class PlayQueue<T> {
  const PlayQueue({
    this.items = const [],
    this.order = const [],
    this.at = 0,
    this.shuffled = false,
    this.repeat = Repeat.off,
    this.playing = false,
    this.play = 0,
    this.gone,
  });

  final List<T> items;

  /// Play order, as indexes into [items].
  final List<int> order;

  /// Position in [order].
  final int at;
  final bool shuffled;
  final Repeat repeat;

  /// False when the queue has run out or the user paused.
  final bool playing;

  /// Grows on every start, so the player can reload the same track.
  final int play;

  /// Index in [items] of the current track, when it was removed from the list while it played.
  final int? gone;

  int? get _index => at >= 0 && at < order.length ? order[at] : null;

  T? get current {
    final index = _index;
    return index == null ? null : items[index];
  }

  PlayQueue<T> _with({
    List<T>? items,
    List<int>? order,
    int? at,
    bool? shuffled,
    Repeat? repeat,
    bool? playing,
    int? play,
    required int? gone,
  }) => PlayQueue(
    items: items ?? this.items,
    order: order ?? this.order,
    at: at ?? this.at,
    shuffled: shuffled ?? this.shuffled,
    repeat: repeat ?? this.repeat,
    playing: playing ?? this.playing,
    play: play ?? this.play,
    gone: gone,
  );

  /// Start a list. [index] is the clicked track; null starts at the first one that can play.
  /// Tracks that cannot play yet are skipped until [replaceItems] brings them in.
  PlayQueue<T> start(List<T> items, int? index, {bool? shuffled, CanPlay<T>? canPlay, Random? random}) {
    final ok = canPlay ?? _always;
    final mix = shuffled ?? this.shuffled;
    final order = mix ? _shuffledOrder(items.length, index, random) : _inOrder(items.length);
    final at = mix || index == null ? order.indexWhere((i) => ok(items[i])) : index;
    if (at < 0) return this;
    return _with(
      items: items,
      order: order,
      at: at,
      shuffled: mix, //
      playing: true,
      play: play + 1,
      gone: null,
    );
  }

  /// Newer data for the same list. The current track stays.
  /// When it is no longer in the list, it plays to its end and then leaves the queue.
  PlayQueue<T> replaceItems(List<T> items, Object? Function(T item) idOf) {
    final index = _index;
    if (index == null) return this;
    // A list can hold a song twice, so every id has a line of places.
    final places = <Object?, List<int>>{};
    for (final (i, item) in items.indexed) {
      (places[idOf(item)] ??= []).add(i);
    }
    final moved = [
      for (final item in this.items)
        if (places[idOf(item)] case final line? when line.isNotEmpty) line.removeAt(0) else null,
    ];
    final current = moved[index];
    if (current == null) {
      // Keep it right after the song that was before it.
      final before = moved.take(index).lastWhere((place) => place != null, orElse: () => null);
      final gone = (before ?? -1) + 1;
      return replaceItems([...items]..insert(gone, this.items[index]), idOf)._with(gone: gone);
    }
    final order = shuffled
        ? [for (final i in this.order) ?moved[i], ...places.values.expand((line) => line)]
        : _inOrder(items.length);
    return _with(items: items, order: order, at: order.indexOf(current), gone: null);
  }

  /// Play the track at this position. A removed track leaves the queue here.
  PlayQueue<T> _move(int at, [List<int>? newOrder]) {
    final order = newOrder ?? this.order;
    final gone = this.gone;
    if (gone == null || order[at] == gone) {
      return _with(order: order, at: at, playing: true, play: play + 1, gone: gone);
    }
    return _with(
      items: [...items]..removeAt(gone),
      order: [
        for (final i in order)
          if (i != gone) i > gone ? i - 1 : i,
      ],
      at: order.indexOf(gone) < at ? at - 1 : at,
      playing: true,
      play: play + 1,
      gone: null,
    );
  }

  /// Newer data for single tracks. Order and place stay.
  PlayQueue<T> mapItems(T Function(T item) update) =>
      _with(items: [for (final item in items) update(item)], gone: gone);

  /// Play the current track from its beginning.
  PlayQueue<T> restart() => _index == null ? this : _move(at);

  /// [ended] is true when the track finished by itself; only then does "repeat one" apply.
  /// [broken] is true when it could not play at all: repeating it would only fail again.
  PlayQueue<T> next({bool ended = false, bool broken = false, CanPlay<T>? canPlay, Random? random}) {
    final ok = canPlay ?? _always;
    if (order.isEmpty) return this;
    if (ended && !broken && repeat == Repeat.one) return _move(at);
    final following = order.indexWhere((i) => ok(items[i]), at + 1);
    if (following >= 0) return _move(following);
    final stopped = ended ? withPlaying(false) : this;
    if (repeat == Repeat.off) return stopped;
    final again = shuffled ? _shuffledOrder(items.length, null, random) : order;
    final first = again.indexWhere((i) => i != gone && ok(items[i]));
    return first < 0 ? stopped : _move(first, again);
  }

  PlayQueue<T> previous({CanPlay<T>? canPlay}) {
    final ok = canPlay ?? _always;
    if (order.isEmpty) return this;
    final before = at == 0 ? -1 : order.lastIndexWhere((i) => ok(items[i]), at - 1);
    return _move(before < 0 ? at : before);
  }

  /// Change the order without interrupting the current track.
  PlayQueue<T> setShuffle(bool shuffled, {Random? random}) {
    final index = _index;
    if (index == null) return _with(shuffled: shuffled, gone: gone);
    return shuffled
        ? _with(shuffled: true, order: _shuffledOrder(items.length, index, random), at: 0, gone: gone)
        : _with(shuffled: false, order: _inOrder(items.length), at: index, gone: gone);
  }

  PlayQueue<T> cycleRepeat() =>
      _with(repeat: Repeat.values[(repeat.index + 1) % Repeat.values.length], gone: gone);

  PlayQueue<T> withPlaying(bool playing) => _with(playing: playing, gone: gone);

  // Changes by hand -------------------------------------------------------------

  /// Without shuffle the songs themselves take the new order, so that shuffle can go on and off later.
  PlayQueue<T> _arrange(List<T> items, List<int> order) {
    if (shuffled) return _with(items: items, order: order, gone: gone);
    final kept = gone;
    return _with(
      items: [for (final i in order) items[i]],
      order: _inOrder(order.length),
      gone: kept == null ? null : order.indexOf(kept),
    );
  }

  /// Play the track at this place in [order].
  PlayQueue<T> jump(int to) => to < 0 || to >= order.length ? this : _move(to);

  /// Put a track right after the current one.
  /// It gets that place in [items] too, so that it stays there when shuffle goes off.
  PlayQueue<T> playNext(T item) {
    final current = _index;
    if (current == null) return append(item);
    final place = current + 1;
    int shifted(int i) => i >= place ? i + 1 : i;
    return _with(
      items: [...items]..insert(place, item),
      order: [for (final i in order) shifted(i)]..insert(at + 1, place),
      gone: gone == null ? null : shifted(gone!),
    );
  }

  /// Put a track at the end.
  PlayQueue<T> append(T item) => _arrange([...items, item], [...order, items.length]);

  /// Move a track that is still to come. Both are places in [order]; [to] counts without the moved track.
  PlayQueue<T> moveLater(int from, int to) {
    if (from <= at || from >= order.length || to <= at || to >= order.length) return this;
    final next = [...order];
    next.insert(to, next.removeAt(from));
    return _arrange(items, next);
  }

  /// Take out a track that is still to come.
  PlayQueue<T> drop(int place) {
    if (place <= at || place >= order.length) return this;
    final index = order[place];
    final gone = this.gone;
    return _with(
      items: [...items]..removeAt(index),
      order: [
        for (final i in order)
          if (i != index) i > index ? i - 1 : i,
      ],
      gone: gone != null && gone > index ? gone - 1 : gone,
    );
  }
}
