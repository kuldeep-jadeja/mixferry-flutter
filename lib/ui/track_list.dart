import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/player.dart';
import 'add_panel.dart';
import 'icons.dart';
import 'theme.dart';
import 'widgets.dart';

String clock(int ms) {
  final seconds = (ms / 1000).round();
  return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}

/// The songs of a page, as a sliver.
class TrackList extends StatefulWidget {
  const TrackList({
    super.key,
    required this.tracks,
    required this.onPlay,
    this.onAdd,
    this.onRemove,
    this.onMove,
  });
  final List<Track> tracks;
  final void Function(int index) onPlay;

  /// Gives every song a button to add it to an own playlist. Answers false when it was already there.
  final Future<bool> Function(Track track, String playlistId)? onAdd;

  /// Gives every song a button to take it out of this list.
  final void Function(Track track)? onRemove;

  /// Gives every song a handle to change the order.
  final void Function(int from, int to)? onMove;

  @override
  State<TrackList> createState() => _TrackListState();
}

class _TrackListState extends State<TrackList> {
  /// With the id, so that the panel closes when an update puts another song in this row.
  (int, String)? _adding;

  @override
  Widget build(BuildContext context) {
    final tracks = widget.tracks;
    final canMove = widget.onMove != null && tracks.length > 1;
    if (!canMove) {
      return SliverList.builder(itemCount: tracks.length, itemBuilder: (_, i) => _row(i, false));
    }
    return SliverReorderableList(
      itemCount: tracks.length,
      itemBuilder: (_, i) => KeyedSubtree(key: ValueKey(tracks[i].id), child: _row(i, true)),
      proxyDecorator: (child, _, _) => Material(
        color: context.palette.surface,
        borderRadius: BorderRadius.circular(10),
        elevation: 4,
        child: child,
      ),
      onReorder: (from, gap) {
        final to = gap > from ? gap - 1 : gap;
        if (to != from) widget.onMove!(from, to);
      },
    );
  }

  Widget _row(int index, bool canMove) {
    final track = widget.tracks[index];
    final last = widget.tracks.length - 1;
    final isAdding = _adding == (index, track.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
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
                    width: 32,
                    height: 52,
                    child: Center(child: GlyphIcon(Glyph.grip, color: context.palette.muted)),
                  ),
                ),
              ),
            Expanded(
              child: _Song(track, onTap: track.canPlay ? () => widget.onPlay(index) : null),
            ),
            if (widget.onAdd != null)
              RoundButton(
                isAdding ? Glyph.close : Glyph.add,
                label: 'Add ${track.title} to a playlist',
                isOn: isAdding,
                onPressed: track.canPlay
                    ? () => setState(() => _adding = isAdding ? null : (index, track.id))
                    : null,
              ),
            if (widget.onRemove != null)
              RoundButton(
                Glyph.close,
                label: 'Take ${track.title} out of this playlist',
                onPressed: () => widget.onRemove!(track),
              ),
          ],
        ),
        if (isAdding && widget.onAdd != null)
          AddPanel(
            key: ValueKey(track.id),
            track: track,
            onAdd: (playlistId) => widget.onAdd!(track, playlistId),
          ),
      ],
    );
  }
}

class _Song extends StatelessWidget {
  const _Song(this.track, {required this.onTap});
  final Track track;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final (isCurrent, isPlaying) = context.select<Player, (bool, bool)>(
      (player) => (player.track?.id == track.id, player.queue.playing),
    );
    final state = switch (track.status) {
      TrackStatus.pending => 'Finding video',
      TrackStatus.noMatch => 'No video found',
      TrackStatus.matched when isCurrent => isPlaying ? 'Playing' : 'Paused',
      TrackStatus.matched => '',
    };
    return Semantics(
      button: true,
      selected: isCurrent,
      child: Material(
        color: isCurrent ? p.surface : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: LayoutBuilder(
            builder: (context, box) {
              final narrow = box.maxWidth < 520;
              final muted = TextStyle(
                color: p.muted,
                fontFeatures: const [FontFeature.tabularFigures()],
              );
              final stateText = Text(state, style: isCurrent ? muted.copyWith(color: p.accent) : muted);
              return Padding(
                padding: EdgeInsets.symmetric(vertical: 8, horizontal: narrow ? 4 : 12),
                child: Row(
                  children: [
                    Opacity(opacity: onTap == null ? 0.5 : 1, child: Cover(track.imageUrl)),
                    const SizedBox(width: 14),
                    Expanded(
                      flex: 3,
                      child: TwoLines(
                        track.title,
                        track.artists.join(', '),
                        titleColor: onTap == null
                            ? p.muted
                            : isCurrent
                            ? p.accent
                            : null,
                      ),
                    ),
                    const SizedBox(width: 14),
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
                    // A phone shows the length only when there is nothing else to say.
                    if (narrow)
                      state.isEmpty ? Text(clock(track.durationMs), style: muted) : stateText
                    else ...[
                      SizedBox(width: 96, child: Align(alignment: Alignment.centerRight, child: stateText)),
                      SizedBox(
                        width: 58,
                        child: Text(clock(track.durationMs), textAlign: TextAlign.right, style: muted),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
