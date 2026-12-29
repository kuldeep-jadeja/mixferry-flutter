import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/queue.dart';
import '../data/models.dart';
import '../state/player.dart';
import 'icons.dart';
import 'theme.dart';
import 'widgets.dart';
import 'youtube_view.dart';

enum PanelShape { side, bottom, full }

/// YouTube requires a visible player of at least 200 by 200 pixels with nothing on top of it,
/// and no playback in the background. Seeking and volume are in YouTube's own controls.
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
  late YouTubeVideo _video = YouTubeVideo(_onEvent);

  bool _ready = false;
  int? _loaded;
  int _failures = 0;
  String? _problem;
  bool _canRetry = false;
  bool _showQueue = false;
  String? _lastMediaKey;

  @override
  void initState() {
    super.initState();
    _player.addListener(_onPlayerChanged);
    _mediaChannel.setMethodCallHandler(_onNativeMediaAction);
  }

  @override
  void dispose() {
    _player.removeListener(_onPlayerChanged);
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
    _video.load(id);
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
        if (_problem != null) setState(() => _problem = null);
        _player.setPlaying(true);
      case VideoEvent.error:
        if (++_failures >= _maxFailures) {
          _player.setPlaying(false);
          setState(() => _problem = 'YouTube is not playing these videos right now. Try again later.');
        } else {
          setState(() => _problem = 'YouTube could not play that song, so it was skipped.');
          _player.skipBroken();
        }
      case VideoEvent.unavailable:
        _player.setPlaying(false);
        setState(() {
          _problem = 'YouTube could not be loaded. Check your connection.';
          _canRetry = true;
        });
    }
  }

  void _retry() => setState(() {
    _problem = null;
    _canRetry = false;
    _ready = false;
    _loaded = null;
    _video = YouTubeVideo(_onEvent);
  });

  @override
  Widget build(BuildContext context) {
    final player = context.watch<Player>();
    final track = player.track;
    if (track == null) return const SizedBox.shrink();
    final video = KeyedSubtree(
      key: _frame,
      child: ColoredBox(
        color: Colors.black,
        child: YouTubeView(_video, key: ObjectKey(_video)),
      ),
    );
    return switch (widget.shape) {
      PanelShape.side => _side(context, player, track, video),
      PanelShape.bottom => _bottom(context, player, track, video),
      PanelShape.full => Theme(
        data: Theme.of(context).copyWith(extensions: const [Palette.dark]),
        child: Builder(builder: (context) => _full(context, player, track, video)),
      ),
    };
  }

  // Shapes ---------------------------------------------------------------------

  Widget _side(BuildContext context, Player player, Track track, Widget video) => Material(
    color: context.palette.surface,
    child: SafeArea(
      left: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(height: 203, child: video),
            const SizedBox(height: 14),
            _names(context, track),
            const SizedBox(height: 10),
            _controls(context, player),
            ?_problemLine(),
            const SizedBox(height: 24),
            Expanded(child: _upNext(context, player, title: true)),
          ],
        ),
      ),
    ),
  );

  Widget _bottom(BuildContext context, Player player, Track track, Widget video) {
    final width = MediaQuery.sizeOf(context).width;
    return DecoratedBox(
      decoration: BoxDecoration(border: Border(top: BorderSide(color: context.palette.border))),
      child: Material(
        color: context.palette.surface,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: double.infinity,
                height: (width * 9 / 16).clamp(200.0, 260.0),
                child: video,
              ),
              // The title row opens the large player.
              InkWell(
                onTap: () => player.setFull(true),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
                  child: Row(
                    children: [
                      Expanded(child: _names(context, track)),
                      RoundButton(
                        Glyph.up,
                        label: 'Open full screen',
                        onPressed: () => player.setFull(true),
                      ),
                    ],
                  ),
                ),
              ),
              Container(
                constraints: const BoxConstraints(maxWidth: 420),
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
                child: _controls(context, player),
              ),
              if (_problemLine() case final line?)
                Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 10), child: line),
            ],
          ),
        ),
      ),
    );
  }

  Widget _full(BuildContext context, Player player, Track track, Widget video) {
    final p = context.palette;
    final size = MediaQuery.sizeOf(context);
    final onItsSide = size.width >= 560 && size.height <= 500;
    final hasNext = _next(player).isNotEmpty;
    final showQueue = _showQueue && hasNext;

    final about = [
      Text(
        track.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.headlineSmall!.copyWith(color: p.text),
      ),
      const SizedBox(height: 4),
      Text(
        track.artists.join(', '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 16, height: 1.5, color: p.muted),
      ),
      const SizedBox(height: 20),
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: _controls(context, player, large: true),
        ),
      ),
      if (_problemLine() case final line?) Padding(padding: const EdgeInsets.only(top: 12), child: line),
      if (hasNext)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Center(
            child: Semantics(
              expanded: showQueue,
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: showQueue ? p.active : Colors.transparent,
                  shape: const StadiumBorder(),
                ),
                child: Pill(
                  'Up next',
                  look: Look.quiet,
                  glyph: Glyph.queue,
                  onPressed: () => setState(() => _showQueue = !_showQueue),
                ),
              ),
            ),
          ),
        ),
    ];
    const side = EdgeInsets.symmetric(horizontal: 24);

    return Material(
      color: p.ground,
      textStyle: Theme.of(context).textTheme.bodyMedium!.copyWith(color: p.text),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (track.imageUrl != null) _Backdrop(track.imageUrl!),
          SafeArea(
            minimum: const EdgeInsets.only(bottom: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                    child: RoundButton(
                      Glyph.down,
                      label: 'Close full screen',
                      fill: p.active,
                      ink: p.text,
                      onPressed: () => player.setFull(false),
                    ),
                  ),
                ),
                Expanded(
                  child: onItsSide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: SizedBox(height: max(200, size.width * 9 / 32), child: video),
                            ),
                            Expanded(
                              child: ListView(
                                padding: side,
                                children: [...about, if (showQueue) ..._nextRows(context, player)],
                              ),
                            ),
                          ],
                        )
                      : LayoutBuilder(
                          builder: (context, box) {
                            final height = max(200.0, min(size.width * 9 / 16, size.height * 0.6));
                            final frame = SizedBox(width: double.infinity, height: height, child: video);
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (showQueue) frame else Expanded(child: Center(child: frame)),
                                const SizedBox(height: 20),
                                Padding(
                                  padding: side,
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: about,
                                  ),
                                ),
                                if (showQueue)
                                  Expanded(
                                    child: Padding(
                                      padding: side.copyWith(top: 8),
                                      child: _upNext(context, player),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Parts ----------------------------------------------------------------------

  Widget _names(BuildContext context, Track track) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        track.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.titleMedium,
      ),
      Text(
        track.artists.join(', '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: context.palette.muted),
      ),
    ],
  );

  Widget? _problemLine() => _problem == null
      ? null
      : Problem(_problem!, action: _canRetry ? 'Try again' : null, onAction: _canRetry ? _retry : null);

  Widget _controls(BuildContext context, Player player, {bool large = false}) {
    final p = context.palette;
    final queue = player.queue;
    final size = large ? 52.0 : 44.0;
    final icon = large ? 24.0 : 18.0;
    RoundButton button(Glyph glyph, String label, VoidCallback onPressed, [bool? isOn]) =>
        RoundButton(glyph, label: label, onPressed: onPressed, isOn: isOn, size: size, iconSize: icon);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        button(Glyph.shuffle, 'Shuffle', player.toggleShuffle, queue.shuffled),
        button(Glyph.previous, 'Previous song', player.previous),
        RoundButton(
          queue.playing ? Glyph.pause : Glyph.play,
          label: queue.playing ? 'Pause' : 'Play',
          size: large ? 68 : 44,
          iconSize: icon,
          fill: p.text,
          ink: large ? p.ground : Colors.white,
          onPressed: () {
            if (_ready) queue.playing ? _video.pause() : _video.play();
          },
        ),
        button(Glyph.next, 'Next song', player.next),
        button(
          queue.repeat == Repeat.one ? Glyph.repeatOne : Glyph.repeat,
          switch (queue.repeat) {
            Repeat.off => 'Repeat is off',
            Repeat.all => 'Repeating the list',
            Repeat.one => 'Repeating this song',
          },
          player.cycleRepeat,
          queue.repeat != Repeat.off,
        ),
      ],
    );
  }

  List<Track> _next(Player player) => player.queue.order
      .skip(player.queue.at + 1)
      .map((i) => player.queue.items[i])
      .where((t) => t.canPlay)
      .take(5)
      .toList();

  List<Widget> _nextRows(BuildContext context, Player player) => [
    for (final t in _next(player))
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: TwoLines(t.title, t.artists.firstOrNull ?? ''),
      ),
  ];

  Widget _upNext(BuildContext context, Player player, {bool title = false}) {
    final rows = _nextRows(context, player);
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        if (title && rows.isNotEmpty) Text('Up next', style: Theme.of(context).textTheme.labelMedium),
        ...rows,
      ],
    );
  }
}

/// The blurred artwork. Dark enough for white text, also with a white cover.
class _Backdrop extends StatelessWidget {
  const _Backdrop(this.url);
  final String url;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ClipRect(
      child: Transform.scale(
        scale: 1.3,
        child: ImageFiltered(
          imageFilter: ui.ImageFilter.blur(sigmaX: 48, sigmaY: 48),
          child: Image.network(
            url,
            fit: BoxFit.cover,
            color: Colors.black.withValues(alpha: 0.65),
            colorBlendMode: BlendMode.srcATop,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        ),
      ),
    ),
  );
}
