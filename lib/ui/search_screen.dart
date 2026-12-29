import 'dart:async';

import 'package:flutter/material.dart' hide Page;
import 'package:provider/provider.dart';

import '../data/backend.dart';
import '../data/models.dart';
import '../state/library.dart';
import '../state/player.dart';
import 'theme.dart';
import 'track_list.dart';
import 'widgets.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _text = TextEditingController();
  Timer? _slowTimer;

  /// Grows with every search, so an old answer cannot land under new words.
  int _turn = 0;
  String? _query;
  SearchAnswer? _answer;
  String? _error;
  bool _slow = false;

  @override
  void dispose() {
    _turn = -1;
    _slowTimer?.cancel();
    _text.dispose();
    super.dispose();
  }

  Future<void> _search(String query) async {
    final backend = context.read<Library>().backend;
    final turn = ++_turn;
    _slowTimer?.cancel();
    _slowTimer = Timer(const Duration(seconds: 15), () => setState(() => _slow = true));
    setState(() {
      _query = query;
      _answer = null;
      _error = null;
      _slow = false;
    });
    try {
      final answer = await backend.search(query, cancelled: () => turn != _turn);
      if (turn == _turn) setState(() => _answer = answer);
    } catch (e) {
      if (turn == _turn) setState(() => _error = errorText(e));
    }
    if (turn == _turn) _slowTimer?.cancel();
  }

  @override
  Widget build(BuildContext context) {
    final backend = context.read<Library>().backend;
    final muted = TextStyle(color: context.palette.muted);
    final query = _query;
    final answer = _answer;
    final wait = backend.onDevice
        ? 'Still waiting. YouTube sometimes asks us to pause. The results will appear here.'
        : 'Still waiting. Songs are found only while the worker is running, and YouTube sometimes makes it '
              'pause. The results will appear here.';
    return Page(
      slivers: [
        const Block(child: Heading('Search')),
        Block(
          top: 24,
          child: EntryForm(
            label: 'Song or artist',
            button: 'Search',
            controller: _text,
            maxLength: 100,
            action: TextInputAction.search,
            onSubmit: () => _search(_text.text.trim()),
          ),
        ),
        if (query != null && _error != null)
          Block(
            top: 24,
            child: Problem(_error!, action: 'Try again', onAction: () => _search(query)),
          )
        else if (query != null && answer == null)
          Block(
            top: 24,
            child: Semantics(
              liveRegion: true,
              child: Text(_slow ? wait : 'Searching YouTube', style: muted),
            ),
          )
        else if (answer != null && answer.results.isEmpty)
          Block(
            top: 24,
            child: Text(
              'No songs found for “$query”. Check the spelling, or add the artist.',
              style: muted,
            ),
          )
        else if (answer != null) ...[
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
          TrackList(
            key: ValueKey(answer.id),
            tracks: answer.results,
            onAdd: (track, playlistId) =>
                backend.addSearchResult(playlistId, answer.id, track.youtubeId!),
            // One song, not the whole list: the next results are often other versions of the same song.
            onPlay: (index) => context.read<Player>().start('search', [answer.results[index]], 0),
          ),
        ],
      ],
    );
  }
}
