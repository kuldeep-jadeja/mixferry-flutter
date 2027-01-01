import 'package:flutter/material.dart' hide Page;
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/playlist_link.dart';
import '../data/backend.dart';
import '../data/models.dart';
import '../state/library.dart';
import '../state/player.dart';
import '../state/prefs.dart';
import 'icons.dart';
import 'nav.dart';
import 'sea.dart';
import 'theme.dart';
import 'widgets.dart';

String _summary(Playlist p) {
  if (p.status == ImportStatus.failed) return p.error ?? 'The import failed';
  if (p.status == ImportStatus.queued) return 'Reading from ${p.from!.source.label}';
  if (p.pending > 0) return '${p.tracks - p.pending} of ${p.tracks} songs across';
  final missing = p.noMatch > 0 ? ', ${p.noMatch} without a video' : '';
  return '${songCount(p.tracks - p.noMatch)}$missing';
}

enum _Tool { sort, add }

/// Every playlist is a wave in its own colour.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  _Tool? _open;

  void _toggle(_Tool tool) => setState(() => _open = _open == tool ? null : tool);

  @override
  Widget build(BuildContext context) {
    final library = context.watch<Library>();
    final playlists = library.playlists;
    final isEmpty = playlists != null && playlists.isEmpty;
    final problems = [
      if (library.notice != null) Problem(library.notice!, action: 'Close', onAction: library.dismissNotice),
      if (library.error != null)
        Problem(
          'Could not load your library: ${library.error}',
          action: 'Try again',
          onAction: library.refresh,
        ),
    ];
    final p = context.palette;
    final side = gutter(context);
    final head = Padding(
      padding: EdgeInsets.fromLTRB(side, MediaQuery.paddingOf(context).top + 20, side - 10, 14),
      child: isEmpty
          ? _Welcome(problems: problems)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(child: Heading('Library')),
                    if (playlists != null && playlists.length > 1)
                      RoundButton(
                        Glyph.sort,
                        label: 'Sort playlists',
                        isOn: _open == _Tool.sort,
                        onPressed: () => _toggle(_Tool.sort),
                      ),
                    RoundButton(
                      _open == _Tool.add ? Glyph.close : Glyph.add,
                      label: 'Add a playlist',
                      isOn: _open == _Tool.add,
                      iconSize: 24,
                      onPressed: () => _toggle(_Tool.add),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_open == _Tool.sort)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final sort in Sort.values)
                                Pill(
                                  sort.label,
                                  isOn: library.prefs.sort == sort,
                                  onPressed: () {
                                    library.prefs.sort = sort;
                                    _toggle(_Tool.sort);
                                  },
                                ),
                            ],
                          ),
                        ),
                      if (_open == _Tool.add) ...[
                        const SizedBox(height: 12),
                        const _ImportForm(),
                        const SizedBox(height: 20),
                        const _NewForm(),
                        const SizedBox(height: 6),
                      ],
                      ...problems,
                      // Room for the ferry of an import on the first wave.
                      if (_open != null || problems.isNotEmpty) const SizedBox(height: 26),
                    ],
                  ),
                ),
              ],
            ),
    );
    if (isEmpty) {
      return Page(
        top: p.sky,
        topFills: true,
        bottom: 0,
        slivers: [
          SliverToBoxAdapter(child: head),
          SliverFillRemaining(hasScrollBody: false, child: const OpenSea([0, 2, 4, 1])),
        ],
      );
    }
    return Page(
      top: p.sky,
      topFills: true,
      bottom: 0,
      slivers: [
        // Nothing behind it: the ferry on the first wave stands in this sky.
        SliverToBoxAdapter(child: head),
        if (playlists != null && playlists.isNotEmpty) ...[
          SliverList.builder(
            itemCount: playlists.length,
            itemBuilder: (_, i) => _PlaylistWave(
              playlists[i],
              at: i,
              tide: Tide.of(library.colourOf(playlists[i].id)),
              isFirst: i == 0,
            ),
          ),
          // The last wave goes on to the bottom.
          SliverFillRemaining(
            hasScrollBody: false,
            child: ColoredBox(
              color: Tide.of(library.colourOf(playlists.last.id)).base,
              child: const SizedBox(height: 28),
            ),
          ),
        ],
      ],
    );
  }
}

class _PlaylistWave extends StatelessWidget {
  const _PlaylistWave(this.playlist, {required this.at, required this.tide, required this.isFirst});
  final Playlist playlist;
  final int at;
  final Tide tide;
  final bool isFirst;

  @override
  Widget build(BuildContext context) {
    final p = playlist;
    final isCurrent = context.select<Player, bool>((player) => player.track != null && player.listId == p.id);
    final share = p.tracks == 0 ? 0.0 : (p.tracks - p.pending) / p.tracks;
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final side = gutter(context);
    // The cover stands a little into the next wave, which is drawn after this one.
    return Semantics(
      button: true,
      child: Press(
        child: InkWell(
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          onTap: () => context.read<Nav>().open(Nav.playlist(p.id)),
          child: RepaintBoundary(
            child: Water(
              color: tide.base,
              swell: Swell.of(at),
              moves: isCurrent,
              below: 26,
              ferry: p.isMoving ? () => share : null,
              ferryColor: isFirst
                  ? context.palette.text
                  : Tide.of(context.read<Library>().colourOf(_above(context))).on,
              ferryWidth: 40,
              child: SizedBox(
                height: 58 + 48 * scale,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: side,
                      top: 34,
                      right: side + 108,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            p.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.display(22).copyWith(color: tide.on),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _summary(p),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: tide.muted,
                              fontSize: 15,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Positioned(
                      right: side + 2,
                      top: at.isEven ? 32 : 28,
                      child: Transform.rotate(
                        angle: const [-0.07, 0.09, -0.1, 0.07, -0.05][at % 5],
                        child: Cover(p.imageUrl, size: 84, radius: 12, empty: tide.deep),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The ferry stands in front of the wave above, so it takes that one's text colour.
  String? _above(BuildContext context) => context.read<Library>().playlists!.elementAtOrNull(at - 1)?.id;
}

class _Welcome extends StatelessWidget {
  const _Welcome({required this.problems});
  final List<Widget> problems;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Heading('Bring a playlist across', size: 38),
        const SizedBox(height: 10),
        Lead(
          'Use a link from ${context.read<Library>().sourceNames('or')}. Mixferry plays the whole list here, from YouTube. '
          'No account needed.',
        ),
        const SizedBox(height: 24),
        const _ImportForm(),
        ...problems,
      ],
    ),
  );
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

  /// What is in the field now. The button names its source, so that the user sees that it was understood.
  PlaylistLink? _found;

  @override
  void initState() {
    super.initState();
    _link.addListener(_read);
  }

  void _read() => setState(() {
    final found = findPlaylistLink(_link.text);
    if (found != _found) _error = null;
    _found = found;
  });

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final library = context.read<Library>();
    final link = _found;
    if (link == null) {
      return setState(
        () => _error =
            'That is not a playlist link. Open the playlist in ${library.sourceNames('or')}, '
            'choose Share, then copy the link.',
      );
    }
    final nav = context.read<Nav>();
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      final playlist = await library.backend.requestImport(link);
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

  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim() ?? '';
    if (!mounted) return;
    if (text.isEmpty) {
      return setState(() => _error = 'There is nothing to paste. Copy a playlist link first.');
    }
    _error = null;
    _link.text = text;
  }

  @override
  Widget build(BuildContext context) => EntryForm(
    label: '${context.read<Library>().sourceNames('or')} playlist link',
    hint: 'https://…',
    inField: Padding(
      padding: const EdgeInsets.only(right: 4),
      child: _link.text.isEmpty
          ? Pill('Paste', look: Look.quiet, onPressed: _paste)
          : RoundButton(Glyph.close, label: 'Empty the field', iconSize: 18, onPressed: _link.clear),
    ),
    button: _busy
        ? 'Bringing it over'
        : _found == null
        ? 'Bring it over'
        : 'Bring it over from ${_found!.source.label}',
    controller: _link,
    keyboard: TextInputType.url,
    action: TextInputAction.go,
    plainText: true,
    busy: _busy,
    isCard: false,
    onSubmit: _submit,
    below: _error == null ? null : Problem(_error!),
  );
}

class _NewForm extends StatefulWidget {
  const _NewForm();

  @override
  State<_NewForm> createState() => _NewFormState();
}

class _NewFormState extends State<_NewForm> {
  final _name = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final library = context.read<Library>();
    final nav = context.read<Nav>();
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      final id = await library.backend.createPlaylist(_name.text.trim());
      await library.refresh();
      if (mounted) _name.clear();
      nav.open(Nav.playlist(id));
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
    label: 'Or start an empty playlist',
    hint: 'Name',
    button: 'Create',
    controller: _name,
    maxLength: 100,
    busy: _busy,
    isCard: false,
    onSubmit: _submit,
    below: _error == null ? null : Problem(_error!),
  );
}
