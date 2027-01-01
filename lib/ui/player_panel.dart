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
import '../state/prefs.dart';
import 'add_panel.dart';
import 'icons.dart';
import 'sea.dart';
import 'theme.dart';
import 'video_panel.dart';
import 'widgets.dart';
import 'youtube_view.dart';

enum PanelShape { side, bottom, full }

enum _Tool { add, video, sleep }

enum _Problem {
  skipped('Skipped a song that YouTube could not play.', 'Skipped a song that cannot play.'),
  refused('YouTube is not playing right now. Try again later.', 'YouTube is not playing. Try later.'),
  offline('YouTube did not load. Check your connection.', 'YouTube did not load.'),
  slow('The song has not started. Look at the video to see why.', 'The song has not started.');

  const _Problem(this.text, this.short);
  final String text;

  /// For the small player, which has two short lines.
  final String short;
}

/// The video plays in every shape, but only the large player shows it, and only when the user wants
/// to see it. Otherwise the picture of the song lies over it.
///
/// YouTube's rules ask for more: a visible player of at least 200 by 200 pixels with nothing on top
/// of it, and no playback in the background. See "Limits to know about" in the README.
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
  _Problem? _problem;

  /// YouTube can ask something inside its player, or load for ever, without telling the app. The video
  /// may be covered then, so the app says it.
  static const _patience = Duration(seconds: 15);
  Timer? _patienceEnds;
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
    _patienceEnds?.cancel();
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
    _patienceEnds?.cancel();
    if (_problem == _Problem.slow) setState(() => _problem = null);
    if (!_waits) _patienceEnds = Timer(_patience, () => setState(() => _problem = _Problem.slow));
  }

  void _onTime(double at, double length) {
    if (mounted) _player.moved(at, length);
  }

  void _onEvent(VideoEvent event) {
    if (!mounted) return;
    if (event != VideoEvent.ready) _patienceEnds?.cancel();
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
          setState(() => _problem = _Problem.refused);
        } else {
          setState(() => _problem = _Problem.skipped);
          _player.skipBroken();
        }
      case VideoEvent.unavailable:
        _wasPlaying = _player.queue.playing;
        _player.setPlaying(false);
        setState(() {
          _problem = _Problem.offline;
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

  /// Under the page of a phone: the picture, the song and the most used buttons. The ferry sails below.
  Widget _dock(BuildContext context, Player player, Track track, Tide tide, Widget video) {
    const cover = 72.0, ferry = 26.0;
    final bars = MediaQuery.paddingOf(context);
    final left = 14 + bars.left, textLeft = left + cover + 14;
    // Large letters get the height that they need.
    final scale = MediaQuery.textScalerOf(context).scale;
    final double names = scale(19) * 1.16 + scale(14) * 1.4, problem = 2 * scale(13) * 1.5;
    final double height = max(92, 36 + max(names, problem));
    void open() => player.setFull(true);
    return SizedBox(
      height: height,
      child: ColoredBox(
        color: tide.base,
        child: LayoutBuilder(
          builder: (context, box) => Stack(
            children: [
              // A little smaller than the picture, so that it does not look out at the round corners.
              Positioned(
                left: left + 10,
                top: 20,
                width: cover - 20,
                height: cover - 20,
                child: _hidden(video),
              ),
              Positioned(
                left: left,
                top: 10,
                child: Transform.rotate(
                  angle: -0.05,
                  child: Cover(track.imageUrl, size: cover, radius: 12, empty: tide.deep),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Water(
                  color: Tide.ink,
                  swell: const Swell(height: 4, length: 170),
                  moves: true,
                  top: 18,
                  // It starts next to the picture.
                  ferry: () => ferryShare(
                    textLeft - 12 + ferryX(_share(), box.maxWidth - textLeft + 12, ferry),
                    box.maxWidth,
                    ferry,
                  ),
                  ferryAt: player.place,
                  ferryColor: tide.on,
                  ferryWidth: ferry,
                  child: const SizedBox(height: 28),
                ),
              ),
              Positioned.fill(
                child: Semantics(
                  button: true,
                  label: '${track.title}, ${track.artists.join(', ')}. Open the large player',
                  excludeSemantics: true,
                  onTap: open,
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(onTap: open),
                  ),
                ),
              ),
              Positioned(
                left: textLeft,
                right: 10 + bars.right,
                top: 8,
                bottom: 26,
                child: Row(
                  children: [
                    Expanded(
                      // The button behind it says the same to a screen reader, except for a problem.
                      child: IgnorePointer(
                        child: _problem == null
                            ? ExcludeSemantics(child: _names(context, track, tide, 19, 1))
                            : _problemLine(tide, short: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (_canRetry)
                      RoundButton(
                        Glyph.repeat,
                        label: 'Try again',
                        size: 48,
                        iconSize: 22,
                        fill: tide.on,
                        ink: tide.base,
                        onPressed: _retry,
                      )
                    else ...[
                      if (box.maxWidth >= 480) _previous(player, 44, 22, tide.on),
                      _playButton(player, 48, 22, tide),
                      _nextButton(player, 44, 22, tide.on),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The video goes on, but something lies over it.
  Widget _hidden(Widget video) => ExcludeFocus(
    child: ExcludeSemantics(child: IgnorePointer(child: video)),
  );

  /// The top of the large player: the video, or the picture of the song over it.
  Widget _screen(Track track, Tide tide, Widget video, {required bool showsVideo}) {
    if (showsVideo) return video;
    return Stack(
      fit: StackFit.expand,
      children: [
        // Smaller than what lies over it, so that rounding leaves no dark line at the edge.
        Padding(padding: const EdgeInsets.all(4), child: _hidden(video)),
        AbsorbPointer(
          child: ColoredBox(
            color: tide.base,
            child: LayoutBuilder(
              builder: (_, box) => Center(
                child: Cover(
                  Cover.large(track.imageUrl),
                  size: max(0, min(box.maxWidth - 40, box.maxHeight - 12)),
                  radius: 18,
                  empty: tide.deep,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Image or video, for the large player.
  Widget _switch(BuildContext context, Tide tide, bool showsVideo) => Container(
    decoration: ShapeDecoration(color: tide.on.withValues(alpha: 0.14), shape: const StadiumBorder()),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (label, isVideo) in const [('Image', false), ('Video', true)])
          MergeSemantics(
            child: Semantics(
              selected: showsVideo == isVideo,
              child: TextButton(
                onPressed: () => context.read<Prefs>().showsVideo = isVideo,
                style: TextButton.styleFrom(
                  foregroundColor: showsVideo == isVideo ? tide.base : tide.on,
                  backgroundColor: showsVideo == isVideo ? tide.on : Colors.transparent,
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  shape: const StadiumBorder(),
                  textStyle: Theme.of(context).textTheme.labelLarge,
                ),
                child: Text(label, maxLines: 1),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _side(BuildContext context, Player player, Track track, Tide tide, Widget video) {
    final showsVideo = context.select<Prefs, bool>((prefs) => prefs.showsVideo);
    return ColoredBox(
      color: tide.base,
      child: SafeArea(
        left: false,
        child: LayoutBuilder(
          builder: (context, box) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: showsVideo
                    ? max(200, box.maxWidth * 9 / 16)
                    : _pictureHeight(context, track, box.biggest),
                child: _screen(track, tide, video, showsVideo: showsVideo),
              ),
              Expanded(child: _below(context, player, track, tide)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _full(BuildContext context, Player player, Track track, Tide tide, Widget video) {
    final size = MediaQuery.sizeOf(context);
    final onItsSide = size.width >= 560 && size.height <= 500;
    final showsVideo = context.select<Prefs, bool>((prefs) => prefs.showsVideo);
    final screen = _screen(track, tide, video, showsVideo: showsVideo);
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
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelLarge!.copyWith(color: tide.on),
            ),
          ),
          const SizedBox(width: 8),
          // Very large letters get as much room as the bar has.
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: (onItsSide ? size.width / 2 : size.width) - 120),
            child: FittedBox(fit: BoxFit.scaleDown, child: _switch(context, tide, showsVideo)),
          ),
          const SizedBox(width: 12),
        ],
      ),
    );
    return ColoredBox(
      color: tide.base,
      child: SafeArea(
        child: onItsSide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: SizedBox(
                      // The picture may use the whole height.
                      height: showsVideo ? max(200, size.width * 9 / 32) : double.infinity,
                      child: screen,
                    ),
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
            : LayoutBuilder(
                builder: (context, box) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    bar,
                    SizedBox(
                      height: showsVideo
                          ? max(200, min(size.width * 9 / 16, size.height * 0.45))
                          : _pictureHeight(context, track, Size(box.maxWidth, box.maxHeight - 52)),
                      child: screen,
                    ),
                    Expanded(child: _below(context, player, track, tide)),
                  ],
                ),
              ),
      ),
    );
  }

  static bool _isLow(BuildContext context) => MediaQuery.sizeOf(context).height < 480;

  /// The picture gives way, so that on every phone the buttons under it are on the screen at once.
  /// [room] is for the picture and everything in [_below].
  double _pictureHeight(BuildContext context, Track track, Size room) {
    final scaler = MediaQuery.textScalerOf(context);
    final low = _isLow(context);
    final title = TextPainter(
      text: TextSpan(text: track.title, style: context.display(low ? 20 : 36)),
      maxLines: low ? 1 : 2,
      textDirection: Directionality.of(context),
      textScaler: scaler,
    )..layout(maxWidth: max(0, room.width - 40));
    final names = (low ? 10 : 18) + title.height + scaler.scale(low ? 14 : 17) * 1.4;
    title.dispose();
    final time = 68 + scaler.scale(15) * 4 / 3;
    const buttons = 92.0;
    // On a phone on its side there is no room for these; they are a small pull away.
    final label = scaler.scale(13) * 4 / 3;
    final tools = low ? 0 : 82 + label * (label > 20 ? 2 : 1);
    return min(
      room.width,
      max(low ? 88 : 132, min(room.height * 0.46, room.height - names - time - buttons - tools)),
    );
  }

  /// Everything under the video, from the surface down: the song, the time and the buttons,
  /// what else to do with the song, and at the bottom the songs that follow.
  Widget _below(BuildContext context, Player player, Track track, Tide tide) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    // On a phone on its side, the buttons have to fit below the video.
    final isLow = _isLow(context);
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
              height: 24 + keyboard,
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
            short ? problem.short : problem.text,
            maxLines: short ? 2 : null,
            overflow: short ? TextOverflow.ellipsis : null,
            style: TextStyle(color: tide.on, fontWeight: FontWeight.w600, fontSize: short ? 13 : 15),
          ),
          // The small player has a button for this.
          if (_canRetry && !short)
            LinkText(
              'Try again',
              onTap: _retry,
              style: TextStyle(color: tide.on),
            ),
        ],
      ),
    );
  }

  // The buttons of the large player stand in deep water, so they are white.
  Widget _previous(Player player, double size, double icon, [Color ink = Colors.white]) => RoundButton(
    Glyph.previous,
    label: 'Previous song',
    ink: ink,
    size: size,
    iconSize: icon,
    onPressed: player.previous,
  );

  Widget _nextButton(Player player, double size, double icon, [Color ink = Colors.white]) => RoundButton(
    Glyph.next,
    label: 'Next song',
    ink: ink,
    size: size,
    iconSize: icon,
    onPressed: player.next,
  );

  Widget _playButton(Player player, double size, double icon, [Tide? tide]) {
    final playing = player.queue.playing;
    return RoundButton(
      playing ? Glyph.pause : Glyph.play,
      label: playing ? 'Pause' : 'Play',
      size: size,
      iconSize: icon,
      fill: tide?.on ?? Colors.white,
      ink: tide?.base ?? Tide.ink,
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
    final showsVideo = context.select<Prefs, bool>((prefs) => prefs.showsVideo);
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
              // The large player of a phone has a switch for this at the top.
              if (widget.shape == PanelShape.side)
                _tool(
                  context,
                  showsVideo ? Glyph.image : Glyph.video,
                  showsVideo ? 'Show image' : 'Show video',
                  null,
                  () => context.read<Prefs>().showsVideo = !showsVideo,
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

  Widget _tool(BuildContext context, Glyph glyph, String label, bool? isOn, VoidCallback onTap) => Expanded(
    child: MergeSemantics(
      child: Semantics(
        button: true,
        toggled: isOn,
        child: Press(
          child: Material(
            color: isOn ?? false ? Colors.white.withValues(alpha: 0.16) : Colors.transparent,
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
                      maxLines: 2,
                      textAlign: TextAlign.center,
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
                  Flexible(
                    child: Text(
                      songs.isEmpty ? 'Nothing yet' : songCount(songs.length),
                      textAlign: TextAlign.end,
                      style: TextStyle(color: p.muted),
                    ),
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
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(_time(at), style: time),
                              ),
                            ),
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(_time(_length), style: time),
                              ),
                            ),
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
