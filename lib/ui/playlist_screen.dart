import 'dart:async';

import 'package:flutter/material.dart' hide Page;
import 'package:provider/provider.dart';

import '../core/playlist_link.dart';
import '../core/text.dart';
import '../data/backend.dart';
import '../data/edits.dart';
import '../data/models.dart';
import '../state/library.dart';
import '../state/player.dart';
import 'crossing.dart';
import 'icons.dart';
import 'nav.dart';
import 'sea.dart';
import 'theme.dart';
import 'track_list.dart';
import 'widgets.dart';

String longTime(int ms) {
  final minutes = (ms / 60000).round();
  return minutes < 60 ? '$minutes min' : '${minutes ~/ 60} h ${minutes % 60} min';
}

class PlaylistScreen extends StatefulWidget {
  const PlaylistScreen(this.id, {super.key});
  final String id;

  @override
  State<PlaylistScreen> createState() => _PlaylistScreenState();
}

class _PlaylistScreenState extends State<PlaylistScreen> {
  late final Library _library = context.read<Library>();
  late final Player _player = context.read<Player>();
  final _name = TextEditingController();

  List<Track>? _tracks;
  String? _error;
  String? _loadError;
  bool _removing = false;
  bool _renaming = false;
  bool _showsMore = false;

  /// Words to look for in this playlist. Null while the field is closed.
  String? _filter;

  /// What the songs were loaded for. They are loaded again each time the counts change.
  String? _version;
  int _load = 0;

  @override
  void initState() {
    super.initState();
    _library.addListener(_onLibrary);
    _onLibrary();
  }

  @override
  void dispose() {
    _library.removeListener(_onLibrary);
    _name.dispose();
    super.dispose();
  }

  void _onLibrary() {
    final p = _library.find(widget.id);
    if (p == null) return;
    final version = '${p.status}-${p.tracks}-${p.pending}-${_library.revision}';
    if (version == _version) return;
    _version = version;
    unawaited(_reload());
  }

  Future<void> _reload() async {
    final load = ++_load;
    bool isOld() => !mounted || load != _load;
    try {
      // Edits from an earlier visit may still be on their way.
      await _library.edits.unsaved(widget.id);
    } catch (e) {
      if (!isOld()) setState(() => _error = errorText(e));
    }
    try {
      final rows = await _library.backend.fetchTracks(widget.id);
      // While edits are being saved, this answer may not have them yet. Saving ends with a reload.
      if (isOld() || _library.edits.unsaved(widget.id) != null) return;
      setState(() {
        _tracks = rows;
        _loadError = null;
      });
      _player.sync(widget.id, rows);
    } catch (e) {
      if (!isOld()) setState(() => _loadError = errorText(e));
    }
  }

  Future<void> _act(Future<void> Function() work) async {
    setState(() => _error = null);
    try {
      await work();
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  /// Shows an edit at once and saves it behind the scenes. After an error, the reload brings the old list back.
  void _change(List<Track> list, Edit edit) {
    setState(() {
      _tracks = list;
      _error = null;
    });
    _player.sync(widget.id, list);
    final saving = _library.edits.save(widget.id, edit);
    if (saving == null) return;
    unawaited(() async {
      try {
        await saving;
      } catch (e) {
        if (mounted) setState(() => _error = errorText(e));
      }
      if (mounted) await _reload();
      // The library shows the number of songs, and the picture of the first one.
      await _library.refresh();
    }());
  }

  void _move(int from, int to) {
    final track = _tracks![from];
    final others = [..._tracks!]..removeAt(from);
    final before = to < others.length ? others[to].id : null;
    _change(others..insert(to, track), Edit.move(track.id, before));
  }

  void _rename() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    _act(() async {
      await _library.backend.renamePlaylist(widget.id, name);
      await _library.refresh();
      if (mounted) setState(() => _renaming = false);
    });
  }

  void _toggleFilter() => setState(() => _filter = _filter == null ? '' : null);

  List<Track> _found(List<Track> tracks) {
    final words = normalize(_filter ?? '');
    if (words.isEmpty) return tracks;
    return [
      for (final t in tracks)
        if (normalize('${t.title} ${t.artists.join(' ')}').contains(words)) t,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<Library>();
    final sky = context.palette.sky;
    if (library.playlists == null) {
      return Page(
        top: sky,
        slivers: [
          SliverToBoxAdapter(
            child: PageHead(color: sky, child: const Heading('Loading')),
          ),
        ],
      );
    }
    final playlist = library.find(widget.id);
    if (playlist == null) {
      return Page(
        top: sky,
        slivers: [
          SliverToBoxAdapter(
            child: PageHead(color: sky, child: const Heading('Playlist not found')),
          ),
          const Block(top: 8, child: Lead('It may have been removed, or it belongs to another account.')),
          Block(child: LinkText('Go to your library', onTap: () => context.read<Nav>().go(libraryRoute))),
        ],
      );
    }

    final tide = Tide.of(library.colourOf(playlist.id));
    final tracks = _tracks;
    final shown = tracks == null ? null : _found(tracks);
    final isFiltered = shown?.length != tracks?.length;
    final own = playlist.isOwn;
    final unread = (playlist.sourceTotal ?? 0) - playlist.tracks;
    final imported = playlist.status == ImportStatus.imported;
    final error = _error ?? _loadError;
    return Page(
      top: tide.base,
      isDark: tide.isDark,
      slivers: [
        SliverToBoxAdapter(child: _head(context, playlist, tide)),
        Block(top: 4, child: _actions(playlist)),
        if (_filter != null)
          Block(
            top: 14,
            child: Semantics(
              label: 'Find in this playlist',
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: TextField(
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  style: Theme.of(context).textTheme.bodyLarge,
                  decoration: const InputDecoration(hintText: 'Song or artist'),
                  onChanged: (words) => setState(() => _filter = words),
                ),
              ),
            ),
          ),
        if (playlist.isMoving) Block(top: 20, child: Crossing(playlist, tide: tide)),
        if (playlist.status == ImportStatus.failed)
          Block(top: 16, child: Problem(playlist.error ?? 'The import failed')),
        if (error != null) Block(top: 16, child: Problem(error)),
        if (!own && imported && playlist.sourceTotal == null)
          Block(
            top: 16,
            child: Notice(
              '${playlist.from!.source.label} let us read only the first ${playlist.tracks} songs. '
              'If the playlist is longer, update it again later.',
            ),
          ),
        if (imported && unread > 0)
          Block(
            top: 16,
            child: Notice(switch (playlist.from?.source) {
              Source.youtube =>
                '$unread of ${playlist.sourceTotal} entries on YouTube are not here: private or removed '
                    'videos, live streams, or beyond the 2000 song limit.',
              _ =>
                '$unread of ${playlist.sourceTotal} entries on Spotify are not here: removed songs, '
                    'local files, podcasts, or beyond the 2000 song limit.',
            }),
          ),
        if (shown != null && shown.isNotEmpty) ...[
          const SliverToBoxAdapter(child: SizedBox(height: 14)),
          TrackList(
            tracks: shown,
            tide: tide,
            // The whole playlist goes on after this song, also when only a part of it is shown.
            onPlay: (index) =>
                _player.start(widget.id, tracks!, isFiltered ? tracks.indexOf(shown[index]) : index),
            onRemove: own ? (track) => _change([...tracks!]..remove(track), Edit.remove(track.id)) : null,
            onMove: own && !isFiltered ? _move : null,
            onChooseFailed: (e) {
              if (mounted) setState(() => _error = errorText(e));
            },
          ),
        ] else if (tracks != null && tracks.isNotEmpty)
          Block(top: 20, child: Lead('No song here matches “$_filter”.')),
        if (own && tracks != null && tracks.isEmpty) ...[
          const Block(
            top: 20,
            child: Lead('No songs here yet. Search for one, then choose Add to a playlist.'),
          ),
          Block(
            top: 14,
            child: Pill(
              'Search for a song',
              glyph: Glyph.search,
              look: Look.primary,
              onPressed: () => context.read<Nav>().open(searchRoute),
            ),
          ),
        ],
      ],
    );
  }

  Widget _head(BuildContext context, Playlist playlist, Tide tide) {
    final tracks = _tracks;
    final about = [
      if (tracks != null && tracks.isNotEmpty)
        '${songCount(tracks.length)}, ${longTime(tracks.fold(0, (sum, t) => sum + t.durationMs))}',
      if (playlist.madeBy != null) 'By ${playlist.madeBy}',
    ];
    final side = gutter(context);
    final wide = MediaQuery.sizeOf(context).width > 640;
    final cover = wide ? 176.0 : 116.0;

    final title = _renaming
        ? Row(
            children: [
              Expanded(
                child: Semantics(
                  label: 'Playlist name',
                  child: TextField(
                    controller: _name,
                    autofocus: true,
                    maxLength: 100,
                    decoration: const InputDecoration(counterText: ''),
                    onSubmitted: (_) => _rename(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Pill('Save', look: Look.primary, onPressed: _rename),
            ],
          )
        : Heading(playlist.name, color: tide.on, size: wide ? 46 : 32, maxLines: 3);
    final button = _headButton(tide);

    return ColoredBox(
      color: tide.base,
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(side - 12, MediaQuery.paddingOf(context).top + 8, side - 12, 0),
                child: Row(
                  children: [
                    button(Glyph.back, 'Back', () => Navigator.of(context).maybePop()),
                    const Spacer(),
                    if (_filter != null || (tracks != null && tracks.length > 8))
                      button(Glyph.search, 'Find in this playlist', _toggleFilter, _filter != null),
                    button(
                      Glyph.more,
                      'Playlist options',
                      () => setState(() {
                        _showsMore = !_showsMore;
                        _removing = _renaming = false;
                      }),
                      _showsMore,
                    ),
                  ],
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(minHeight: cover - 28),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(side, 6, _renaming ? side : side + cover + 18, 6),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.end,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      title,
                      const SizedBox(height: 6),
                      for (final line in about)
                        Text(
                          line,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: tide.muted, fontSize: 15, height: 21 / 15),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 30),
            ],
          ),
          if (!_renaming)
            Positioned(
              right: side + 2,
              bottom: 6,
              child: Transform.rotate(
                angle: 0.07,
                child: Cover(playlist.imageUrl, size: cover, radius: 14, empty: tide.deep),
              ),
            ),
          // The cover stands in the water where the songs begin.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Water(
              color: context.palette.ground,
              swell: const Swell(length: 300, start: 2.2),
              child: const SizedBox(height: 26),
            ),
          ),
        ],
      ),
    );
  }

  Widget Function(Glyph, String, VoidCallback, [bool?]) _headButton(Tide tide) =>
      (glyph, label, onPressed, [isOn]) =>
          RoundButton(glyph, label: label, iconSize: 22, ink: tide.on, isOn: isOn, onPressed: onPressed);

  Widget _actions(Playlist playlist) {
    final canPlay = _tracks?.any((t) => t.canPlay) ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Pill(
              'Play',
              look: Look.primary,
              glyph: Glyph.play,
              onPressed: canPlay ? () => _player.start(widget.id, _tracks!, null, shuffled: false) : null,
            ),
            Pill(
              'Shuffle',
              glyph: Glyph.shuffle,
              onPressed: canPlay ? () => _player.start(widget.id, _tracks!, null, shuffled: true) : null,
            ),
            if (playlist.status == ImportStatus.failed) Pill('Try again', onPressed: _update),
          ],
        ),
        if (_showsMore) ...[const SizedBox(height: 8), _options(playlist)],
      ],
    );
  }

  void _update() => _act(() async {
    await _library.backend.requestImport(_library.find(widget.id)!.from!);
    await _library.refresh();
    if (mounted) setState(() => _showsMore = false);
  });

  Widget _options(Playlist playlist) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: _removing
        ? [
            Pill(
              'Remove it',
              look: Look.danger,
              onPressed: () => _act(() async {
                final nav = context.read<Nav>();
                await _library.backend.removePlaylist(widget.id);
                nav.go(libraryRoute);
                await _library.refresh();
              }),
            ),
            Pill('Keep it', onPressed: () => setState(() => _removing = false)),
          ]
        : [
            if (playlist.isOwn)
              Pill(
                'Rename',
                onPressed: () => setState(() {
                  _name.text = playlist.title ?? '';
                  _renaming = true;
                  _showsMore = false;
                }),
              )
            else
              Pill(
                'Update from ${playlist.from!.source.label}',
                onPressed: playlist.isMoving ? null : _update,
              ),
            Pill('Remove', onPressed: () => setState(() => _removing = true)),
          ],
  );
}
