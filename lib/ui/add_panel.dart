import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/backend.dart';
import '../data/models.dart';
import '../state/library.dart';
import 'theme.dart';
import 'widgets.dart';

/// Opens under a song, inside the page: YouTube allows nothing on top of its player, so no pop-up.
class AddPanel extends StatefulWidget {
  const AddPanel({super.key, required this.track, required this.onAdd});
  final Track track;
  final Future<bool> Function(String playlistId) onAdd;

  @override
  State<AddPanel> createState() => _AddPanelState();
}

class _AddPanelState extends State<AddPanel> {
  final _name = TextEditingController();
  bool _busy = false;
  String? _message;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.ensureVisible(
        context,
        duration: const Duration(milliseconds: 200),
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _add(String name, Future<String> Function() playlist) async {
    final library = context.read<Library>();
    setState(() {
      _busy = true;
      _message = _error = null;
    });
    String? message, error;
    try {
      final added = await widget.onAdd(await playlist());
      message = added ? 'Added to $name.' : 'Already in $name.';
    } catch (e) {
      error = errorText(e);
    }
    // Also after an error: a new playlist may exist although the song did not get in.
    await library.refresh();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = message;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<Library>();
    final own = library.playlists?.where((p) => p.isOwn).toList() ?? const [];
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 12),
      child: EntryForm(
        label: 'New playlist',
        hint: 'Name',
        button: 'Create and add',
        controller: _name,
        maxLength: 100,
        busy: _busy,
        onSubmit: () {
          final name = _name.text.trim();
          _add(name, () async {
            final id = await library.backend.createPlaylist(name);
            _name.clear();
            return id;
          });
        },
        above: own.isEmpty
            ? null
            : Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Semantics(
                  label: 'Add ${widget.track.title} to',
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final p in own)
                        Pill(p.name, onPressed: _busy ? null : () => _add(p.name, () async => p.id)),
                    ],
                  ),
                ),
              ),
        below: _error != null
            ? Problem(_error!)
            : _message != null
            ? Semantics(
                liveRegion: true,
                child: Text(_message!, style: TextStyle(color: context.palette.text)),
              )
            : null,
      ),
    );
  }
}
