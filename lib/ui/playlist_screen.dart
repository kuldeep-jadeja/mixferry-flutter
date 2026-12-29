import 'dart:async';

import 'package:flutter/material.dart' hide Page;
import 'package:provider/provider.dart';

import '../data/backend.dart';
import '../data/edits.dart';
import '../data/models.dart';
import '../state/library.dart';
import '../state/player.dart';
import 'crossing.dart';
import 'icons.dart';
import 'nav.dart';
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

  /// The song is the same everywhere, so every playlist and the player get the new video.
  Future<void> _choose(Track track, String searchId, String youtubeId) async {
    _player.replaceVideo(await _library.backend.chooseVideo(track.id, searchId, youtubeId));
    // This screen may be gone and the same playlist open again, so tell every screen.
    _library.songsChanged();
    await _library.refresh();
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

  @override
  Widget build(BuildContext context) {
    final library = context.watch<Library>();
    if (library.playlists == null) return const Page(slivers: [Block(child: Heading('Loading'))]);
    final playlist = library.find(widget.id);
    if (playlist == null) {
      return Page(
        slivers: [
          const Block(child: Heading('Playlist not found')),
          const Block(top: 8, child: Lead('It may have been removed, or it belongs to another account.')),
          Block(
            child: LinkText('Go to your library', onTap: () => context.read<Nav>().go(libraryRoute)),
          ),
        ],
      );
    }

    final tracks = _tracks;
    final own = playlist.isOwn;
    final unread = (playlist.sourceTotal ?? 0) - playlist.tracks;
    final imported = playlist.status == ImportStatus.imported;
    final error = _error ?? _loadError;
    return Page(
      slivers: [
        Block(child: _head(context, playlist)),
        if (playlist.isMoving) Block(top: 28, child: Crossing(playlist)),
        if (playlist.status == ImportStatus.failed)
          Block(top: 16, child: Problem(playlist.error ?? 'The import failed')),
        if (error != null) Block(top: 16, child: Problem(error)),
        if (!own && imported && playlist.sourceTotal == null)
          Block(
            top: 16,
            child: Notice(
              'Spotify let us read only the first ${playlist.tracks} songs. '
              'If the playlist is longer, update it again later.',
            ),
          ),
        if (imported && unread > 0)
          Block(
            top: 16,
            child: Notice(
              '$unread of ${playlist.sourceTotal} entries on Spotify are not here: removed songs, '
              'local files, podcasts, or beyond the 2000 song limit.',
            ),
          ),
        if (tracks != null && tracks.isNotEmpty) ...[
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
          TrackList(
            tracks: tracks,
            onPlay: (index) => _player.start(widget.id, tracks, index),
            onAdd: own ? null : (track, id) => library.backend.addTrack(id, track.id),
            onRemove: own
                ? (track) => _change([...tracks]..remove(track), Edit.remove(track.id))
                : null,
            onMove: own ? _move : null,
            canChoose: library.backend.canChooseVideo,
            onChoose: _choose,
            onChooseFailed: (e) {
              if (mounted) setState(() => _error = errorText(e));
            },
          ),
        ],
        if (own && tracks != null && tracks.isEmpty) ...[
          const Block(
            top: 16,
            child: Lead('No songs here yet. Search for a song, then use the plus button next to it.'),
          ),
          Block(
            child: LinkText('Search for a song', onTap: () => context.read<Nav>().open(searchRoute)),
          ),
        ],
      ],
    );
  }

  Widget _head(BuildContext context, Playlist playlist) {
    final tracks = _tracks;
    final canPlay = tracks?.any((t) => t.canPlay) ?? false;
    final about = [
      if (playlist.madeBy != null) 'By ${playlist.madeBy}.',
      if (tracks != null && tracks.isNotEmpty)
        '${songCount(tracks.length)}, ${longTime(tracks.fold(0, (sum, t) => sum + t.durationMs))}',
    ].join(' ');
    final narrow = MediaQuery.sizeOf(context).width <= 640;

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
              Pill('Cancel', look: Look.quiet, onPressed: () => setState(() => _renaming = false)),
            ],
          )
        : Heading(playlist.name);
    final line = Text(about, style: TextStyle(color: context.palette.muted));
    final actions = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        Pill(
          'Play',
          look: Look.primary,
          glyph: Glyph.play,
          onPressed: canPlay ? () => _player.start(widget.id, tracks!, null, shuffled: false) : null,
        ),
        Pill(
          'Shuffle',
          glyph: Glyph.shuffle,
          onPressed: canPlay ? () => _player.start(widget.id, tracks!, null, shuffled: true) : null,
        ),
        if (playlist.isOwn)
          Pill(
            'Rename',
            look: Look.quiet,
            onPressed: _renaming
                ? null
                : () => setState(() {
                    _name.text = playlist.title ?? '';
                    _renaming = true;
                  }),
          )
        else
          Pill(
            playlist.status == ImportStatus.failed ? 'Try again' : 'Update from Spotify',
            look: Look.quiet,
            onPressed: playlist.isMoving
                ? null
                : () => _act(() async {
                    await _library.backend.requestImport(playlist.spotifyId!);
                    await _library.refresh();
                  }),
          ),
        if (_removing) ...[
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
          Pill('Keep it', look: Look.quiet, onPressed: () => setState(() => _removing = false)),
        ] else
          Pill('Remove', look: Look.quiet, onPressed: () => setState(() => _removing = true)),
      ],
    );

    final cover = Cover(playlist.imageUrl, size: narrow ? 88 : 168, radius: 8);
    if (narrow) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_renaming)
            title
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                cover,
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [title, const SizedBox(height: 4), line],
                  ),
                ),
              ],
            ),
          const SizedBox(height: 16),
          actions,
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        cover,
        const SizedBox(width: 24),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [title, const SizedBox(height: 4), line, const SizedBox(height: 16), actions],
          ),
        ),
      ],
    );
  }
}
