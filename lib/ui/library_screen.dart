import 'package:flutter/material.dart' hide Page;
import 'package:provider/provider.dart';

import '../core/spotify_link.dart';
import '../data/backend.dart';
import '../data/models.dart';
import '../state/library.dart';
import 'nav.dart';
import 'theme.dart';
import 'widgets.dart';

String _summary(Playlist p) {
  if (p.status == ImportStatus.failed) return p.error ?? 'The import failed';
  if (p.status == ImportStatus.queued) return 'Reading from Spotify';
  if (p.pending > 0) return '${p.tracks - p.pending} of ${p.tracks} songs across';
  final missing = p.noMatch > 0 ? ', ${p.noMatch} without a video' : '';
  return '${songCount(p.tracks - p.noMatch)}$missing';
}

class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final library = context.watch<Library>();
    final playlists = library.playlists;
    final isEmpty = playlists != null && playlists.isEmpty;
    return Page(
      slivers: [
        Block(child: Heading(isEmpty ? 'Bring a Spotify playlist across' : 'Library')),
        if (isEmpty)
          const Block(
            top: 8,
            child: Lead(
              'Paste a public playlist link. Mixferry finds each song on YouTube and plays the list here. '
              'No account needed.',
            ),
          ),
        const Block(top: 24, child: _ImportForm()),
        if (library.error != null)
          Block(
            top: 16,
            child: Problem(
              'Could not load your library: ${library.error}',
              action: 'Try again',
              onAction: library.refresh,
            ),
          ),
        if (playlists != null && playlists.isNotEmpty) ...[
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
          SliverList.builder(
            itemCount: playlists.length,
            itemBuilder: (_, i) => _PlaylistRow(playlists[i]),
          ),
        ],
      ],
    );
  }
}

class _PlaylistRow extends StatelessWidget {
  const _PlaylistRow(this.playlist);
  final Playlist playlist;

  @override
  Widget build(BuildContext context) {
    final p = playlist;
    final palette = context.palette;
    final wide = MediaQuery.sizeOf(context).width > 640;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => context.read<Nav>().open(Nav.playlist(p.id)),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 8, horizontal: wide ? 12 : 0),
        child: Row(
          children: [
            Cover(p.imageUrl),
            const SizedBox(width: 14),
            Expanded(
              child: TwoLines(
                p.name,
                _summary(p),
                aboutColor: p.status == ImportStatus.failed ? palette.negative : null,
              ),
            ),
            if (wide)
              SizedBox(
                width: 200,
                child: Text(
                  p.isOwn ? 'You' : p.madeBy ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: palette.muted),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ImportForm extends StatefulWidget {
  const _ImportForm();

  @override
  State<_ImportForm> createState() => _ImportFormState();
}

class _ImportFormState extends State<_ImportForm> {
  final _link = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final id = parsePlaylistLink(_link.text);
    if (id == null) {
      return setState(
        () => _error =
            'That is not a Spotify playlist link. In Spotify, use Share, then Copy link to playlist.',
      );
    }
    final library = context.read<Library>();
    final nav = context.read<Nav>();
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      final playlist = await library.backend.requestImport(id);
      await library.refresh();
      if (mounted) _link.clear();
      nav.open(Nav.playlist(playlist));
    } catch (e) {
      error = errorText(e);
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) => EntryForm(
    label: 'Spotify playlist link',
    hint: 'https://open.spotify.com/playlist/…',
    button: _busy ? 'Bringing it over' : 'Bring it over',
    controller: _link,
    keyboard: TextInputType.url,
    action: TextInputAction.go,
    plainText: true,
    busy: _busy,
    onSubmit: _submit,
    below: _error == null ? null : Problem(_error!),
  );
}
