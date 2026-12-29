import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/library.dart';
import 'icons.dart';
import 'theme.dart';

/// Import progress, drawn as a ferry on its way from Spotify. The position is the real share of songs.
class Crossing extends StatelessWidget {
  const Crossing(this.playlist, {super.key});
  final Playlist playlist;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final across = playlist.tracks - playlist.pending;
    final share = playlist.tracks == 0 ? 0.0 : across / playlist.tracks;
    final reading = playlist.status == ImportStatus.queued;
    final text = reading
        ? 'Reading the playlist from Spotify'
        : '$across of ${playlist.tracks} songs across';
    final still = MediaQuery.disableAnimationsOf(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DefaultTextStyle(
            style: Theme.of(context).textTheme.labelLarge!,
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [Text('Spotify'), Text('Mixferry')],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 10),
            child: TweenAnimationBuilder(
              tween: Tween(end: share),
              duration: still ? Duration.zero : const Duration(milliseconds: 600),
              curve: Curves.easeOut,
              builder: (context, value, ferry) => SizedBox(
                height: 28,
                child: Stack(
                  children: [
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: Container(height: 3, color: p.control),
                    ),
                    Align(
                      alignment: Alignment.bottomLeft,
                      child: FractionallySizedBox(
                        widthFactor: value,
                        child: Container(height: 3, color: p.accent),
                      ),
                    ),
                    Align(
                      alignment: Alignment(value * 2 - 1, 1),
                      child: Padding(padding: const EdgeInsets.only(bottom: 3), child: ferry),
                    ),
                  ],
                ),
              ),
              child: const Ferry(),
            ),
          ),
          Text(text, style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
          // The key restarts the clock on progress.
          _SlowNote(key: ValueKey('${playlist.status}-$across'), reading: reading),
        ],
      ),
    );
  }
}

/// Appears when nothing has moved for a while.
class _SlowNote extends StatefulWidget {
  const _SlowNote({super.key, required this.reading});
  final bool reading;

  @override
  State<_SlowNote> createState() => _SlowNoteState();
}

class _SlowNoteState extends State<_SlowNote> {
  late final Timer _timer = Timer(const Duration(seconds: 45), () => setState(() => _slow = true));
  bool _slow = false;

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_slow) return const SizedBox.shrink();
    final reason = widget.reading
        ? 'This is taking longer than usual.'
        : 'YouTube has asked us to slow down. The rest will follow, and you can play what is here.';
    final close = context.read<Library>().backend.onDevice
        ? 'Songs are found while Mixferry is open. You can close it; it goes on next time and nothing is lost.'
        : 'You can close this page; nothing is lost.';
    return Semantics(
      liveRegion: true,
      child: Text('$reason $close', style: TextStyle(color: context.palette.muted)),
    );
  }
}
