import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide Page;
import 'package:provider/provider.dart';

import '../data/backend.dart';
import '../state/library.dart';
import '../state/prefs.dart';
import 'account_view.dart';
import 'icons.dart';
import 'theme.dart';
import 'widgets.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final prefs = context.watch<Prefs>();
    final backend = context.read<Library>().backend;
    final sky = context.palette.sky;
    return Page(
      top: sky,
      slivers: [
        SliverToBoxAdapter(
          child: PageHead(color: sky, child: const Heading('Settings')),
        ),
        const Block(top: 4, child: Subheading('Light or dark')),
        Block(
          top: 12,
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (mode, label) in const [
                (ThemeMode.system, 'Like this phone'),
                (ThemeMode.light, 'Light'),
                (ThemeMode.dark, 'Dark'),
              ])
                Pill(label, isOn: prefs.theme == mode, onPressed: () => prefs.theme = mode),
            ],
          ),
        ),
        if (backend.accounts != null) ...[
          const Block(top: 32, child: Subheading('Account')),
          const Block(top: 8, child: AccountView()),
        ],
        if (backend.backUp != null) ...[
          const Block(top: 32, child: Subheading('Your library')),
          const Block(
            top: 6,
            child: Lead('It is only on this phone. Save a copy before you change phones or remove the app.'),
          ),
          const Block(top: 14, child: _Backup()),
        ],
        if (prefs.recent.isNotEmpty) ...[
          const Block(top: 32, child: Subheading('Last searches')),
          Block(top: 12, child: Pill('Forget them', onPressed: prefs.forgetSearches)),
        ],
        const Block(top: 32, child: Subheading('About')),
        const Block(
          top: 6,
          child: Lead(
            'Videos come from YouTube and play in its own player. '
            'Mixferry does not belong to YouTube or Spotify.',
          ),
        ),
        Block(
          top: 14,
          child: Pill(
            'Licences',
            onPressed: () => showLicensePage(
              context: context,
              applicationName: 'Mixferry',
              applicationIcon: const Padding(padding: EdgeInsets.all(12), child: Mark(size: 56)),
            ),
          ),
        ),
      ],
    );
  }
}

class _Backup extends StatefulWidget {
  const _Backup();

  @override
  State<_Backup> createState() => _BackupState();
}

class _BackupState extends State<_Backup> {
  bool _busy = false;
  String? _message;
  String? _error;

  /// [work] answers with the message to show, or null when the user changed their mind.
  Future<void> _run(Future<String?> Function() work) async {
    setState(() {
      _busy = true;
      _message = _error = null;
    });
    String? message, error;
    try {
      message = await work();
    } catch (e) {
      debugPrint('Backup: $e');
      error = e is UserError ? e.message : 'The file could not be opened or saved.';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = message;
      _error = error;
    });
  }

  Future<String?> _save() async {
    final text = await context.read<Library>().backend.backUp!();
    final day = DateTime.now().toIso8601String().substring(0, 10);
    final place = await FilePicker.saveFile(
      fileName: 'mixferry-$day.json',
      bytes: utf8.encode(text),
      mimeType: 'application/json',
    );
    // A browser saves the file without telling where.
    return place == null && !kIsWeb ? null : 'Your library is saved.';
  }

  Future<String?> _restore() async {
    final library = context.read<Library>();
    // Any file: some phones do not know the kind of a .json file and would not let it be chosen.
    final file = await FilePicker.pickFile();
    if (file == null) return null;
    final count = await library.backend.restore!(utf8.decode(await file.readAsBytes(), allowMalformed: true));
    library.songsChanged();
    await library.refresh();
    return switch (count) {
      0 => 'The playlists in that file are already here. They were not changed.',
      1 => '1 playlist is back.',
      _ => '$count playlists are back.',
    };
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          Pill('Save a copy', look: Look.primary, onPressed: _busy ? null : () => _run(_save)),
          Pill('Bring a copy back', onPressed: _busy ? null : () => _run(_restore)),
        ],
      ),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Problem(_error!)),
      if (_message != null)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Semantics(liveRegion: true, child: Text(_message!)),
        ),
    ],
  );
}
