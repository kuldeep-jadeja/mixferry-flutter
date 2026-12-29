import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/queue.dart';
import '../data/models.dart';
import '../state/library.dart';
import '../state/player.dart';
import 'add_panel.dart';
import 'icons.dart';
import 'sea.dart';
import 'theme.dart';
import 'video_panel.dart';
import 'widgets.dart';
import 'youtube_view.dart';

enum PanelShape { side, bottom, full }

enum _Tool { add, video, sleep }

/// YouTube requires a visible player of at least 200 by 200 pixels with nothing on top of it,
/// and no playback in the background.
class PlayerPanel extends StatefulWidget {
  const PlayerPanel({super.key, required this.shape});
  final PanelShape shape;

  @override
  State<PlayerPanel> createState() => _PlayerPanelState();
}

class _PlayerPanelState extends State<PlayerPanel> {
  /// After this many videos in a row fail, stop: the problem is not one video.
  static const _maxFailures = 3;
  static const _mediaChannel = MethodChannel('com.mixferry.mixferry/media_service');

  /// The video keeps its web view when the panel changes shape, so it does not start again.
  final _frame = GlobalKey();
  late final Player _player = context.read<Player>();
  late YouTubeVideo _video = YouTubeVideo(_onEvent, _onTime);

  bool _ready = false;
  int? _loaded;
  int _failures = 0;

  /// The video was made ready, but it has not played yet.
  bool _waits = false;

  /// The music was on when YouTube could not be reached.
  bool _wasPlaying = false;
  String? _problem;
  bool _canRetry = false;

  /// What is open under the controls, and for which song.
  (_Tool, String)? _open;
  String? _lastMediaKey;

  @override
  void initState() {
    super.initState();
    _player
      ..addListener(_onPlayerChanged)
      ..pauseVideo = (() {
        if (_ready) _video.pause();
      })
      ..seekVideo = (seconds) {
        if (!_ready) return;
        // A video that only waits would start to play when it has to seek.
        _waits ? _video.load(_player.track!.youtubeId!, at: seconds, paused: true) : _video.seek(seconds);
      };
    _mediaChannel.setMethodCallHandler(_onNativeMediaAction);
  }

  @override
  void dispose() {
    _player
      ..removeListener(_onPlayerChanged)
      ..pauseVideo = null
      ..seekVideo = null;
    _mediaChannel.setMethodCallHandler(null);
    unawaited(_stopNativeMedia());
    super.dispose();
  }

  Future<void> _onNativeMediaAction(MethodCall call) async {
    if (call.method != 'onAction') return;
    switch (call.arguments) {
      case 'play':
        if (_ready) _video.play();
      case 'pause':
        if (_ready) _video.pause();
      case 'toggle':
        // The one button of a headset.
        if (_ready) _player.queue.playing ? _video.pause() : _video.play();
      case 'next':
        _player.next();
      case 'previous':
        _player.previous();
    }
  }

  void _onPlayerChanged() {
    _load();
    unawaited(_syncNativeMedia());
  }

  Future<void> _syncNativeMedia() async {
    final track = _player.track;
    if (track == null) {
      _lastMediaKey = null;
      await _stopNativeMedia();
      return;
    }
    final playing = _player.queue.playing;
    // The queue of last time waits. There is nothing to show outside the app until it plays.
    if (_lastMediaKey == null && !playing) return;
    final imageUrl = track.imageUrl ?? '';
    final key = '${track.id}|$playing|$imageUrl';
    if (key == _lastMediaKey) return;
    _lastMediaKey = key;
    try {
      await _mediaChannel.invokeMethod<void>('update', {
        'title': track.title,
        'artist': track.artists.join(', '),
        'album': track.album ?? '',
        'imageUrl': imageUrl,
        'playing': playing,
      });
    } on MissingPluginException {
      // Ignored in tests and platforms without the native media service.
    } catch (e) {
      debugPrint('Media service update: $e');
    }
  }

  Future<void> _stopNativeMedia() async {
    try {
      await _mediaChannel.invokeMethod<void>('stop');
    } on MissingPluginException {
      // Ignored in tests.
    } catch (e) {
      debugPrint('Media service stop: $e');
    }
  }

  /// `queue.play` grows on every start, so repeating one song loads it again.
  void _load() {
    final id = _player.track?.youtubeId;
    if (!_ready || id == null || _loaded == _player.queue.play) return;
    _loaded = _player.queue.play;
    // After a restart of the app the last song is there, but it waits for the user.
    _waits = !_player.queue.playing;
    _video.load(id, at: _player.startAt, paused: _waits);
  }

  void _onTime(double at, double length) {
    if (mounted) _player.moved(at, length);
  }

  void _onEvent(VideoEvent event) {
    if (!mounted) return;
    switch (event) {
      case VideoEvent.ready:
        _ready = true;
        _load();
      case VideoEvent.ended:
        _player.next(ended: true);
      case VideoEvent.paused:
        _player.setPlaying(false);
      case VideoEvent.playing:
        _failures = 0;
        _waits = false;
        if (_problem != null) setState(() => _problem = null);
        _player.setPlaying(true);
      case VideoEvent.error:
        if (++_failures >= _maxFailures) {
          _player.setPlaying(false);
          setState(() => _problem = 'YouTube is not playing right now. Try again later.');
        } else {
          setState(() => _problem = 'Skipped a song that YouTube could not play.');
          _player.skipBroken();
        }
      case VideoEvent.unavailable:
        _wasPlaying = _player.queue.playing;
        _player.setPlaying(false);
        setState(() {
          _problem = 'YouTube did not load. Check your connection.';
          _canRetry = true;
        });
    }
  }

  void _retry() {
    setState(() {
      _problem = null;
      _canRetry = false;
      _ready = false;
      _loaded = null;
      _video = YouTubeVideo(_onEvent, _onTime);
    });
    if (_wasPlaying) _player.setPlaying(true);
  }

  void _toggle(_Tool tool, Track track) =>
      setState(() => _open = _open == (tool, track.id) ? null : (tool, track.id));

  @override
  Widget build(BuildContext context) {
    final player = context.watch<Player>();
    final track = player.track;
    if (track == null) return const SizedBox.shrink();
    final tide = Tide.of(context.select<Library, int?>((library) => library.colourOf(player.listId)));
    final video = KeyedSubtree(
      key: _frame,
      child: ColoredBox(
        color: Colors.black,
        child: YouTubeView(_video, key: ObjectKey(_video)),
      ),
    );
    return switch (widget.shape) {
      PanelShape.bottom => _dock(context, player, track, tide, video),
      PanelShape.side => _side(context, player, track, tide, video),
      PanelShape.full => _full(context, player, track, tide, video),
    };
  }

  // Shapes ---------------------------------------------------------------------

  /// Under the page of a phone: the video, and next to it the song and the most used buttons.
  Widget _dock(BuildContext context, Player player, Track track, Tide tide, Widget video) {
    final width = MediaQuery.sizeOf(context).width;
    const height = 200.0;
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: width >= 600 ? height * 16 / 9 : height, child: video),
          Expanded(
            child: ColoredBox(
              color: tide.base,
              child: LayoutBuilder(
                builder: (context, box) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_problem != null)
                      // There is room for one of the two. The large player shows both.
                      Expanded(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: SingleChildScrollView(
                                padding: const EdgeInsets.fromLTRB(16, 12, 0, 0),
                                child: _problemLine(tide, short: true),
                              ),
                            ),
                            RoundButton(
                              Glyph.up,
                              label: 'Open the large player',
                              ink: tide.on,
                              onPressed: () => player.setFull(true),
                            ),
                          ],
                        ),
                      )
                    else
                      Expanded(
                        child: Semantics(
                          button: true,
                          label: '${track.title}, ${track.artists.join(', ')}. Open the large player',
                          excludeSemantics: true,
                          onTap: () => player.setFull(true),
                          child: Material(
                            type: MaterialType.transparency,
                            child: InkWell(
                              onTap: () => player.setFull(true),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(child: _names(context, track, tide, 19, 1)),
                                    Padding(
                                      padding: const EdgeInsets.only(top: 2),
                                      child: GlyphIcon(Glyph.up, color: tide.on, size: 20),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    Water(
                      color: Tide.ink,
                      swell: const Swell(height: 5, length: 130),
                      moves: true,
                      top: 20,
                      ferry: _share,
                      ferryAt: player.place,
                      ferryColor: tide.on,
                      ferryWidth: 26,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(6, 40, 6, 14),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            // On a very narrow phone the large player has this button.
                            if (box.maxWidth >= 156) _previous(player, 44, 22),
                            _playButton(player, 56, 24),
                            _nextButton(player, 44, 22),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _side(BuildContext context, Player player, Track track, Tide tide, Widget video) => ColoredBox(
    color: tide.base,
    child: SafeArea(
      left: false,
      bottom: false,
      child: LayoutBuilder(
        builder: (context, box) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(height: max(200, box.maxWidth * 9 / 16), child: video),
            Expanded(child: _below(context, player, track, tide)),
          ],
        ),
      ),
    ),
  );

  Widget _full(BuildContext context, Player player, Track track, Tide tide, Widget video) {
    final size = MediaQuery.sizeOf(context);
    final onItsSide = size.width >= 560 && size.height <= 500;
    final from = context.select<Library, String?>((library) => library.find(player.listId ?? '')?.name);
    final bar = SizedBox(
      height: 52,
      child: Row(
        children: [
          const SizedBox(width: 8),
          RoundButton(
            Glyph.down,
            label: 'Close the large player',
            iconSize: 24,
            ink: tide.on,
            onPressed: () => player.setFull(false),
          ),
          Expanded(
            child: Text(
              from ?? '',
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelLarge!.copyWith(color: tide.on),
            ),
          ),
          const SizedBox(width: 52),
        ],
      ),
    );
    return ColoredBox(
      color: tide.base,
      child: SafeArea(
        bottom: false,
        child: onItsSide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: SizedBox(height: max(200, size.width * 9 / 32), child: video),
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        bar,
                        Expanded(child: _below(context, player, track, tide)),
                      ],
                    ),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  bar,
                  SizedBox(height: max(200, min(size.width * 9 / 16, size.height * 0.45)), child: video),
                  Expanded(child: _below(context, player, track, tide)),
                ],
              ),
      ),
    );
  }

  /// Everything under the video, from the surface down: the song, the time and the buttons,
  /// what else to do with the song, and at the bottom the songs that follow.
  Widget _below(BuildContext context, Player player, Track track, Tide tide) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    // On a phone on its side, the buttons have to fit below the video.
    final isLow = MediaQuery.sizeOf(context).height < 480;
    // Its own overlay: a song that is dragged there must not float over the video.
    return Overlay.wrap(
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: ColoredBox(
              color: tide.base,
              child: Padding(
                padding: EdgeInsets.fromLTRB(20, isLow ? 10 : 18, 20, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _names(context, track, tide, isLow ? 20 : 36, isLow ? 1 : 2),
                    ?_problemLine(tide),
                  ],
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: ColoredBox(
              color: tide.base,
              child: _Timeline(
                player: player,
                tide: tide,
                length: track.durationMs / 1000,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 2, 10, 14),
                      child: _allControls(player),
                    ),
                  ),
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Theme(
              data: NightTheme.of(context),
              child: ColoredBox(
                color: tide.deep,
                child: Water(
                  color: tide.deepest,
                  swell: const Swell(height: 7, length: 290, start: 2.4),
                  moves: true,
                  child: Builder(builder: (context) => _tools(context, player, track)),
                ),
              ),
            ),
          ),
          ..._upNext(context, player, tide),
          SliverFillRemaining(
            hasScrollBody: false,
            child: Container(
              color: Tide.ink,
              // Room for the field of an open panel above the keyboard.
              height: 24 + max(keyboard, MediaQuery.paddingOf(context).bottom),
            ),
          ),
        ],
      ),
    );
  }

  // Parts ----------------------------------------------------------------------

  double _share() {
    final (:at, :length) = _player.place.value;
    final whole = length > 0 ? length : (_player.track?.durationMs ?? 0) / 1000;
    return whole <= 0 ? 0 : at / whole;
  }

  Widget _names(BuildContext context, Track track, Tide tide, double size, int lines) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      // In one line there is nothing to break.
      if (lines == 1)
        Text(
          track.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.display(size).copyWith(color: tide.on),
        )
      else
        BigText(track.title, size: size, maxLines: lines, color: tide.on),
      Text(
        track.artists.join(', '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: tide.muted, fontSize: size > 30 ? 17 : 14, height: 1.4),
      ),
    ],
  );

  Widget? _problemLine(Tide tide, {bool short = false}) {
    final problem = _problem;
    if (problem == null) return null;
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            problem,
            maxLines: short ? 2 : null,
            overflow: short ? TextOverflow.ellipsis : null,
            style: TextStyle(color: tide.on, fontWeight: FontWeight.w600, fontSize: short ? 13 : 15),
          ),
          if (_canRetry)
            LinkText(
              'Try again',
              onTap: _retry,
              style: TextStyle(color: tide.on),
            ),
        ],
      ),
    );
  }

  // The buttons stand in deep water in every shape, so they are white.
  Widget _previous(Player player, double size, double icon) => RoundButton(
    Glyph.previous,
    label: 'Previous song',
    ink: Colors.white,
    size: size,
    iconSize: icon,
    onPressed: player.previous,
  );

  Widget _nextButton(Player player, double size, double icon) => RoundButton(
    Glyph.next,
    label: 'Next song',
    ink: Colors.white,
    size: size,
    iconSize: icon,
    onPressed: player.next,
  );

  Widget _playButton(Player player, double size, double icon) {
    final playing = player.queue.playing;
    return RoundButton(
      playing ? Glyph.pause : Glyph.play,
      label: playing ? 'Pause' : 'Play',
      size: size,
      iconSize: icon,
      fill: Colors.white,
      ink: Tide.ink,
      onPressed: () {
        if (_ready) playing ? _video.pause() : _video.play();
      },
    );
  }

  Widget _allControls(Player player) {
    final queue = player.queue;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        RoundButton(
          Glyph.shuffle,
          label: 'Shuffle',
          size: 48,
          iconSize: 22,
          ink: Colors.white,
          isOn: queue.shuffled,
          onPressed: player.toggleShuffle,
        ),
        _previous(player, 54, 28),
        _playButton(player, 76, 32),
        _nextButton(player, 54, 28),
        RoundButton(
          queue.repeat == Repeat.one ? Glyph.repeatOne : Glyph.repeat,
          label: switch (queue.repeat) {
            Repeat.off => 'Repeat is off',
            Repeat.all => 'Repeating the list',
            Repeat.one => 'Repeating this song',
          },
          size: 48,
          iconSize: 22,
          ink: Colors.white,
          isOn: queue.repeat != Repeat.off,
          onPressed: player.cycleRepeat,
        ),
      ],
    );
  }

  Widget _tools(BuildContext context, Player player, Track track) {
    final library = context.read<Library>();
    final open = _open?.$2 == track.id ? _open?.$1 : null;
    final sleepText = player.sleepsAfterSong
        ? 'After this song'
        : player.sleepsAt == null
        ? 'Sleep timer'
        : 'Until ${TimeOfDay.fromDateTime(player.sleepsAt!).format(context)}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 24, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _tool(context, Glyph.add, 'Add to a list', open == _Tool.add, () => _toggle(_Tool.add, track)),
              if (library.backend.canChooseVideo(track))
                _tool(
                  context,
                  Glyph.swap,
                  'Wrong video',
                  open == _Tool.video,
                  () => _toggle(_Tool.video, track),
                ),
              _tool(
                context,
                Glyph.moon,
                sleepText,
                open == _Tool.sleep || player.sleeps,
                () => _toggle(_Tool.sleep, track),
              ),
            ],
          ),
          if (open != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
              child: switch (open) {
                _Tool.add => AddPanel(key: ValueKey(track.id), track: track),
                _Tool.video => VideoPanel(
                  key: ValueKey(track.id),
                  track: track,
                  onChoose: (searchId, youtubeId) async {
                    await library.chooseVideo(player, track, searchId, youtubeId);
                    if (mounted && _open == (_Tool.video, track.id)) setState(() => _open = null);
                  },
                ),
                _Tool.sleep => _sleepChoices(player),
              },
            ),
        ],
      ),
    );
  }

  Widget _tool(BuildContext context, Glyph glyph, String label, bool isOn, VoidCallback onTap) => Expanded(
    child: MergeSemantics(
      child: Semantics(
        button: true,
        toggled: isOn,
        child: Press(
          child: Material(
            color: isOn ? Colors.white.withValues(alpha: 0.16) : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                child: Column(
                  children: [
                    GlyphIcon(glyph, color: Colors.white, size: 22),
                    const SizedBox(height: 6),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(
                        context,
                      ).textTheme.labelMedium!.copyWith(color: Colors.white, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _sleepChoices(Player player) {
    void choose(VoidCallback work) {
      work();
      setState(() => _open = null);
    }

    return Reveal(
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.center,
        children: [
          for (final minutes in const [15, 30, 45, 60])
            Pill('$minutes min', onPressed: () => choose(() => player.sleepIn(Duration(minutes: minutes)))),
          Pill(
            'After this song',
            isOn: player.sleepsAfterSong,
            onPressed: () => choose(player.sleepAfterSong),
          ),
          if (player.sleeps) Pill('Turn off', look: Look.danger, onPressed: () => choose(player.cancelSleep)),
        ],
      ),
    );
  }

  List<Widget> _upNext(BuildContext context, Player player, Tide tide) {
    final songs = player.upcoming;
    final night = NightTheme.of(context);
    final p = night.extension<Palette>()!;
    return [
      SliverToBoxAdapter(
        child: ColoredBox(
          color: tide.deepest,
          child: Water(
            color: Tide.ink,
            swell: const Swell(height: 7, length: 250, start: 0.9),
            moves: true,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 30, 20, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text('Up next', style: context.display(20).copyWith(color: Colors.white)),
                    ),
                  ),
                  Text(
                    songs.isEmpty ? 'Nothing yet' : songCount(songs.length),
                    style: TextStyle(color: p.muted),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      DecoratedSliver(
        decoration: const BoxDecoration(color: Tide.ink),
        sliver: SliverReorderableList(
          itemCount: songs.length,
          itemBuilder: (_, i) => Theme(
            key: ValueKey(songs[i].at),
            data: night,
            child: _UpcomingRow(player: player, song: songs[i], index: i, count: songs.length),
          ),
          proxyDecorator: (child, _, _) => Material(color: p.surface, elevation: 4, child: child),
          onReorder: (from, gap) {
            final to = gap > from ? gap - 1 : gap;
            if (to != from) player.moveUpcoming(from, to);
          },
        ),
      ),
    ];
  }
}

class _UpcomingRow extends StatelessWidget {
  const _UpcomingRow({required this.player, required this.song, required this.index, required this.count});
  final Player player;
  final Upcoming song;
  final int index;
  final int count;

  @override
  Widget build(BuildContext context) {
    final track = song.track;
    final p = context.palette;
    return Material(
      type: MaterialType.transparency,
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              child: InkWell(
                onTap: () => player.jump(song),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 7, 4, 7),
                  child: Row(
                    children: [
                      Cover(track.imageUrl, size: 44),
                      const SizedBox(width: 14),
                      Expanded(child: TwoLines(track.title, track.artists.join(', '))),
                    ],
                  ),
                ),
              ),
            ),
          ),
          RoundButton(
            Glyph.close,
            label: 'Take ${track.title} out of the queue',
            iconSize: 18,
            ink: p.muted,
            onPressed: () => player.drop(song),
          ),
          Semantics(
            label: 'Move ${track.title}, ${index + 1} of $count',
            customSemanticsActions: {
              if (index > 0)
                const CustomSemanticsAction(label: 'Move up'): () => player.moveUpcoming(index, index - 1),
              if (index < count - 1)
                const CustomSemanticsAction(label: 'Move down'): () => player.moveUpcoming(index, index + 1),
            },
            child: ReorderableDragStartListener(
              index: index,
              child: SizedBox.square(
                dimension: 44,
                child: Center(child: GlyphIcon(Glyph.grip, color: p.muted)),
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
    );
  }
}

/// The ferry crosses the song. Drag it, or tap the water, to go to another place.
class _Timeline extends StatefulWidget {
  const _Timeline({required this.player, required this.tide, required this.length, required this.child});
  final Player player;
  final Tide tide;

  /// What Spotify says, until YouTube tells the length of the video.
  final double length;
  final Widget child;

  @override
  State<_Timeline> createState() => _TimelineState();
}

class _TimelineState extends State<_Timeline> {
  static const _ferry = 52.0;

  /// Where the finger holds the ferry, from 0 to 1.
  final _held = ValueNotifier<double?>(null);

  @override
  void dispose() {
    _held.dispose();
    super.dispose();
  }

  double get _length {
    final length = widget.player.place.value.length;
    return length > 0 ? length : widget.length;
  }

  double _share() =>
      _held.value ?? (_length <= 0 ? 0 : (widget.player.place.value.at / _length).clamp(0.0, 1.0));

  void _seek(double share) => widget.player.seek(share.clamp(0.0, 1.0) * _length);

  void _step(double seconds) =>
      widget.player.seek((widget.player.place.value.at + seconds).clamp(0.0, _length));

  @override
  Widget build(BuildContext context) {
    final changes = Listenable.merge([widget.player.place, _held]);
    final time = Theme.of(
      context,
    ).textTheme.labelLarge!.copyWith(color: Colors.white, fontFeatures: const [FontFeature.tabularFigures()]);
    return Water(
      color: widget.tide.deep,
      swell: const Swell(height: 10, length: 235, start: 0.4),
      moves: true,
      top: 34,
      ferry: _share,
      ferryAt: changes,
      ferryColor: widget.tide.on,
      ferryWidth: _ferry,
      child: Column(
        children: [
          LayoutBuilder(
            builder: (context, box) {
              double shareAt(double x) => ferryShare(x, box.maxWidth, _ferry);
              return ListenableBuilder(
                listenable: changes,
                builder: (context, _) {
                  final at = _share() * _length;
                  return Semantics(
                    slider: true,
                    label: 'Place in the song',
                    value: '${_time(at)} of ${_time(_length)}',
                    increasedValue: _time(min(_length, at + 10)),
                    decreasedValue: _time(max(0, at - 10)),
                    onIncrease: () => _step(10),
                    onDecrease: () => _step(-10),
                    excludeSemantics: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (tap) => _seek(shareAt(tap.localPosition.dx)),
                      onHorizontalDragStart: (drag) => _held.value = shareAt(drag.localPosition.dx),
                      onHorizontalDragUpdate: (drag) => _held.value = shareAt(drag.localPosition.dx),
                      onHorizontalDragCancel: () => _held.value = null,
                      onHorizontalDragEnd: (_) {
                        if (_held.value case final share?) _seek(share);
                        _held.value = null;
                      },
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 64, 20, 4),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(_time(at), style: time),
                            Text(_time(_length), style: time),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
          widget.child,
        ],
      ),
    );
  }

  static String _time(double seconds) => clock((seconds * 1000).round());
}
