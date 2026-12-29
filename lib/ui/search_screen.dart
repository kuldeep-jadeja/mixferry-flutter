import 'package:flutter/material.dart' hide Page;
import 'package:provider/provider.dart';

import '../state/library.dart';
import '../state/player.dart';
import '../state/prefs.dart';
import '../state/search.dart';
import 'icons.dart';
import 'theme.dart';
import 'track_list.dart';
import 'widgets.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  late final _text = TextEditingController(text: context.read<Search>().query);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _start(String words) {
    _text.text = words;
    context.read<Search>().start(words);
  }

  @override
  Widget build(BuildContext context) {
    final search = context.watch<Search>();
    final recent = context.watch<Prefs>().recent;
    final onDevice = context.read<Library>().backend.onDevice;
    final p = context.palette;
    final muted = Theme.of(context).textTheme.bodyLarge!.copyWith(color: p.muted);
    final query = search.query;
    final answer = search.answer;
    final wait = onDevice
        ? 'Still waiting. YouTube sometimes asks us to pause. The results will appear here.'
        : 'Still waiting. Songs are found only while the worker is running, and YouTube sometimes makes it '
              'pause. The results will appear here.';
    final form = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Heading('Search'),
        const SizedBox(height: 14),
        EntryForm(
          label: 'Song or artist',
          button: 'Search',
          glyph: Glyph.search,
          controller: _text,
          maxLength: 100,
          action: TextInputAction.search,
          isCard: false,
          onSubmit: () => search.start(_text.text.trim()),
        ),
      ],
    );
    if (query == null) {
      return Page(
        top: p.sky,
        topFills: true,
        bottom: 0,
        slivers: [
          Block(top: MediaQuery.paddingOf(context).top + 20, child: form),
          if (recent.isNotEmpty)
            Block(
              top: 20,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [for (final words in recent) Pill(words, onPressed: () => _start(words))],
              ),
            )
          else
            const Block(top: 16, child: Lead('Find a song on YouTube, play it, or keep it in a playlist.')),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
          const SliverFillRemaining(hasScrollBody: false, child: OpenSea([5, 3, 7])),
        ],
      );
    }
    return Page(
      top: p.sky,
      slivers: [
        SliverToBoxAdapter(
          child: PageHead(color: p.sky, child: form),
        ),
        if (search.error != null)
          Block(
            top: 12,
            child: Problem(search.error!, action: 'Try again', onAction: () => search.start(query)),
          )
        else if (answer == null)
          Block(
            top: 12,
            child: Semantics(
              liveRegion: true,
              child: Text(search.isSlow ? wait : 'Searching YouTube', style: muted),
            ),
          )
        else if (answer.results.isEmpty)
          Block(
            top: 12,
            child: Text('No songs found for “$query”. Check the spelling, or add the artist.', style: muted),
          )
        else
          TrackList(
            key: ValueKey(answer.id),
            tracks: answer.results,
            // One song, not the whole list: the next results are often other versions of the same song.
            onPlay: (index) => context.read<Player>().start('search', [answer.results[index]], 0),
          ),
        if (answer != null || search.error != null)
          Block(
            top: 12,
            child: Pill(
              'Clear results',
              onPressed: () {
                _text.clear();
                search.clear();
              },
            ),
          ),
      ],
    );
  }
}
