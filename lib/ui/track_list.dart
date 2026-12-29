import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/library.dart';
import '../state/player.dart';
import 'add_panel.dart';
import 'icons.dart';
import 'theme.dart';
import 'video_panel.dart';
import 'widgets.dart';

/// The songs of a page, as a sliver.
class TrackList extends StatefulWidget {
  const TrackList({
    super.key,
    required this.tracks,
    required this.onPlay,
    this.tide = Tide.harbour,
    this.onRemove,
    this.onMove,
    this.onChooseFailed,
  });
  final List<Track> tracks;
  final void Function(int index) onPlay;

  /// Colours the current song.
  final Tide tide;

  /// Lets the user take a song out of this list.
  final void Function(Track track)? onRemove;

  /// Gives every song a handle to change the order.
  final void Function(int from, int to)? onMove;

  /// For a choice of a video that failed after the user had closed its panel,
  /// which shows the problem otherwise.
  final void Function(Object error)? onChooseFailed;

  @override
  State<TrackList> createState() => _TrackListState();
}

enum _Panel { menu, add, video }

class _TrackListState extends State<TrackList> {
  /// With the id, so that the panel closes when an update puts another song in this row.
  (int, String, _Panel)? _open;

  /// Read once for the whole list: the rows are built outside of [build].
  String? _currentId;

  void _show(int index, Track track, _Panel? panel) =>
      setState(() => _open = panel == null ? null : (index, track.id, panel));

  @override
  Widget build(BuildContext context) {
    _currentId = context.select<Player, String?>((player) => player.track?.id);
    final tracks = widget.tracks;
    final canMove = widget.onMove != null && tracks.length > 1;
    if (!canMove) {
      return SliverList.builder(itemCount: tracks.length, itemBuilder: (_, i) => _row(i, false));
    }
    return SliverReorderableList(
      itemCount: tracks.length,
      itemBuilder: (_, i) => KeyedSubtree(key: ValueKey(tracks[i].id), child: _row(i, true)),
      proxyDecorator: (child, _, _) => Material(color: context.palette.surface, elevation: 4, child: child),
      onReorder: (from, gap) {
        final to = gap > from ? gap - 1 : gap;
        if (to != from) widget.onMove!(from, to);
      },
    );
  }

  Widget _row(int index, bool canMove) {
    final track = widget.tracks[index];
    final last = widget.tracks.length - 1;
    final open = switch (_open) {
      (final i, final id, final panel) when i == index && id == track.id => panel,
      _ => null,
    };
    final isMissing = track.status == TrackStatus.noMatch;
    final canChoose = context.read<Library>().backend.canChooseVideo(track);
    final isCurrent = _currentId == track.id;
    final side = gutter(context);

    final row = Row(
      children: [
        SizedBox(width: canMove ? side - 12 : side),
        if (canMove)
          Semantics(
            label: 'Move ${track.title}, ${index + 1} of ${last + 1}',
            customSemanticsActions: {
              if (index > 0)
                const CustomSemanticsAction(label: 'Move up'): () => widget.onMove!(index, index - 1),
              if (index < last)
                const CustomSemanticsAction(label: 'Move down'): () => widget.onMove!(index, index + 1),
            },
            child: ReorderableDragStartListener(
              index: index,
              child: SizedBox(
                width: 34,
                height: 62,
                child: Center(child: GlyphIcon(Glyph.grip, color: context.palette.muted)),
              ),
            ),
          ),
        Expanded(
          child: _Song(
            track,
            isCurrent: isCurrent,
            onTap: track.canPlay
                ? () => widget.onPlay(index)
                : canChoose && isMissing
                ? () => _show(index, track, open == _Panel.video ? null : _Panel.video)
                : null,
          ),
        ),
        if (canChoose && isMissing)
          // With little room or large letters, the words would push the title away.
          if (MediaQuery.sizeOf(context).width / MediaQuery.textScalerOf(context).scale(1) < 320)
            RoundButton(
              Glyph.search,
              label: 'Find a video for ${track.title}',
              fill: context.palette.text,
              ink: context.palette.ground,
              onPressed: () => _show(index, track, open == _Panel.video ? null : _Panel.video),
            )
          else
            Semantics(
              label: 'Find a video for ${track.title}',
              button: true,
              excludeSemantics: true,
              onTap: () => _show(index, track, open == _Panel.video ? null : _Panel.video),
              child: Pill(
                'Find video',
                look: Look.primary,
                onPressed: () => _show(index, track, open == _Panel.video ? null : _Panel.video),
              ),
            ),
        if (track.canPlay || widget.onRemove != null)
          RoundButton(
            open == null ? Glyph.more : Glyph.up,
            label: open == null ? 'More for ${track.title}' : 'Close the options for ${track.title}',
            onPressed: () => _show(index, track, open == null ? _Panel.menu : null),
          ),
        SizedBox(width: side - 12),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isCurrent) _Progress(tide: widget.tide, child: row) else row,
        if (open != null)
          Padding(
            padding: EdgeInsets.fromLTRB(side, 6, side, 14),
            child: Align(
              alignment: Alignment.centerLeft,
              child: switch (open) {
                _Panel.menu => _menu(index, track, canChoose),
                _Panel.add => AddPanel(key: ValueKey(track.id), track: track),
                _Panel.video => VideoPanel(
                  key: ValueKey(track.id),
                  track: track,
                  onChoose: (searchId, youtubeId) => _choose(index, track, searchId, youtubeId),
                ),
              },
            ),
          ),
      ],
    );
  }

  Widget _menu(int index, Track track, bool canChoose) {
    final player = context.read<Player>();
    void done(void Function() work) {
      work();
      _show(index, track, null);
    }

    return Reveal(
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          if (track.canPlay) ...[
            Pill('Play next', glyph: Glyph.playNext, onPressed: () => done(() => player.playNext(track))),
            Pill('Add to queue', glyph: Glyph.queue, onPressed: () => done(() => player.append(track))),
            Pill('Add to a playlist', glyph: Glyph.add, onPressed: () => _show(index, track, _Panel.add)),
            if (canChoose)
              Pill('Wrong video', glyph: Glyph.swap, onPressed: () => _show(index, track, _Panel.video)),
          ],
          if (widget.onRemove != null)
            Pill('Take out', glyph: Glyph.close, onPressed: () => done(() => widget.onRemove!(track))),
        ],
      ),
    );
  }

  Future<void> _choose(int index, Track track, String searchId, String youtubeId) async {
    // The user may open another panel in the meantime. That one stays open.
    bool isOpen() => mounted && _open == (index, track.id, _Panel.video);
    final onFailed = widget.onChooseFailed;
    try {
      await context.read<Library>().chooseVideo(context.read<Player>(), track, searchId, youtubeId);
    } catch (e) {
      if (isOpen()) rethrow;
      onFailed?.call(e);
    }
    if (isOpen()) _show(index, track, null);
  }
}

/// The row of the current song fills up like water while the song plays.
class _Progress extends StatelessWidget {
  const _Progress({required this.tide, required this.child});
  final Tide tide;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final player = context.read<Player>();
    final ground = context.palette.ground;
    return ColoredBox(
      color: Color.alphaBlend(tide.base.withValues(alpha: 0.16), ground),
      child: Stack(
        children: [
          Positioned.fill(
            child: ValueListenableBuilder(
              valueListenable: player.place,
              builder: (_, place, _) => FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: place.length <= 0 ? 0 : (place.at / place.length).clamp(0.0, 1.0),
                child: ColoredBox(color: Color.alphaBlend(tide.base.withValues(alpha: 0.36), ground)),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

class _Song extends StatelessWidget {
  const _Song(this.track, {required this.isCurrent, required this.onTap});
  final Track track;
  final bool isCurrent;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final about = switch (track.status) {
      TrackStatus.pending => 'Finding video',
      TrackStatus.noMatch => 'No video found',
      TrackStatus.matched => track.artists.join(', '),
    };
    final muted = TextStyle(
      color: isCurrent ? p.text : p.muted,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Semantics(
      button: true,
      selected: isCurrent,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          child: LayoutBuilder(
            builder: (context, box) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  if (track.canPlay) Cover(track.imageUrl) else const _NoCover(),
                  const SizedBox(width: 14),
                  Expanded(
                    flex: 3,
                    child: TwoLines(
                      track.title,
                      about,
                      titleColor: track.canPlay ? null : p.muted,
                      aboutColor: isCurrent ? p.text : null,
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (box.maxWidth > 640) ...[
                    Expanded(
                      flex: 2,
                      child: Text(
                        track.album ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: muted,
                      ),
                    ),
                    const SizedBox(width: 14),
                  ],
                  if (track.canPlay) Text(clock(track.durationMs), style: muted),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The empty place of a song that has no video yet.
class _NoCover extends StatelessWidget {
  const _NoCover();

  @override
  Widget build(BuildContext context) => Container(
    width: 46,
    height: 46,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: context.palette.control, width: 1.5),
    ),
  );
}
