import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/backend.dart';
import '../data/models.dart';
import '../state/library.dart';
import 'theme.dart';
import 'track_list.dart';
import 'widgets.dart';

/// Lets the user pick the video of a song, when the search found none or the wrong one.
/// Opens under the song, inside the page, for the same reason as the panel that adds songs.
class VideoPanel extends StatefulWidget {
  const VideoPanel({super.key, required this.track, required this.onChoose});
  final Track track;
  final Future<void> Function(String searchId, String youtubeId) onChoose;

  @override
  State<VideoPanel> createState() => _VideoPanelState();
}

class _VideoPanelState extends State<VideoPanel> {
  late final _text = TextEditingController(text: _firstWords());
  Timer? _slowTimer;

  /// Grows with every search, so an old answer cannot land under new words.
  int _turn = 0;
  SearchAnswer? _answer;
  String? _error;
  bool _slow = false;
  bool _busy = false;

  String _firstWords() {
    final words = '${widget.track.title} ${widget.track.artists.firstOrNull ?? ''}'.trim();
    return words.length > 100 ? words.substring(0, 100) : words;
  }

  @override
  void initState() {
    super.initState();
    unawaited(_search());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.ensureVisible(
        context,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 200),
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  @override
  void dispose() {
    _turn = -1;
    _slowTimer?.cancel();
    _text.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final backend = context.read<Library>().backend;
    final turn = ++_turn;
    _slowTimer?.cancel();
    _slowTimer = Timer(const Duration(seconds: 15), () => setState(() => _slow = true));
    _answer = null;
    _error = null;
    _slow = false;
    try {
      final answer = await backend.search(
        _text.text.trim(),
        videos: true,
        cancelled: () => turn != _turn,
      );
      if (turn == _turn) setState(() => _answer = answer);
    } catch (e) {
      if (turn == _turn) setState(() => _error = errorText(e));
    }
    if (turn == _turn) _slowTimer?.cancel();
  }

  Future<void> _choose(Track video) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      await widget.onChoose(_answer!.id, video.youtubeId!);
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
  Widget build(BuildContext context) {
    final muted = TextStyle(color: context.palette.muted);
    final results = _answer?.results;
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 12),
      child: EntryForm(
        label: 'Choose the right video',
        button: 'Search',
        controller: _text,
        maxLength: 100,
        action: TextInputAction.search,
        busy: _busy,
        onSubmit: () => setState(() => unawaited(_search())),
        below: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('On Spotify this song is ${clock(widget.track.durationMs)} long.', style: muted),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Problem(_error!)),
            if (results == null && _error == null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    _slow
                        ? 'Still waiting. YouTube sometimes asks us to pause. The videos will appear here.'
                        : 'Searching YouTube',
                    style: muted,
                  ),
                ),
              )
            else if (results != null && results.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('No videos found. Try other words.', style: muted),
              )
            else if (results != null) ...[
              const SizedBox(height: 8),
              for (final video in results)
                _Video(
                  video,
                  isInUse: video.youtubeId == widget.track.youtubeId,
                  onTap: _busy ? null : () => _choose(video),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Video extends StatelessWidget {
  const _Video(this.video, {required this.isInUse, required this.onTap});
  final Track video;
  final bool isInUse;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      button: true,
      selected: isInUse,
      child: Material(
        color: isInUse ? p.active : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: isInUse ? null : onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            child: Row(
              children: [
                Cover(video.imageUrl),
                const SizedBox(width: 12),
                Expanded(child: TwoLines(video.title, video.artists.join(', '))),
                const SizedBox(width: 12),
                Text(
                  isInUse ? 'In use' : clock(video.durationMs),
                  style: TextStyle(
                    color: isInUse ? p.accent : p.muted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
