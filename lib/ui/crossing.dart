import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/library.dart';
import 'sea.dart';
import 'theme.dart';

/// Import progress, drawn as a ferry on its way from where the playlist was. The position is the real share of songs.
class Crossing extends StatelessWidget {
  const Crossing(this.playlist, {super.key, required this.tide});
  final Playlist playlist;
  final Tide tide;

  @override
  Widget build(BuildContext context) {
    final across = playlist.tracks - playlist.pending;
    final share = playlist.tracks == 0 ? 0.0 : across / playlist.tracks;
    final reading = playlist.status == ImportStatus.queued;
    final from = playlist.from?.source.label ?? '';
    final text = reading ? 'Reading the playlist from $from' : '$across of ${playlist.tracks} songs across';
    final still = MediaQuery.disableAnimationsOf(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: ColoredBox(
        color: tide.base,
        child: TweenAnimationBuilder(
          tween: Tween(end: share),
          duration: still ? Duration.zero : const Duration(milliseconds: 600),
          curve: Curves.easeOut,
          builder: (context, value, words) => Water(
            color: tide.deep,
            swell: const Swell(height: 6, length: 210),
            top: 34,
            ferry: () => value,
            ferryColor: tide.on,
            ferryWidth: 40,
            child: words,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 58, 20, 16),
            child: DefaultTextStyle(
              style: Theme.of(context).textTheme.labelLarge!.copyWith(color: Colors.white),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [Text(from), const Text('Mixferry')],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    text,
                    style: Theme.of(context).textTheme.bodyMedium!.copyWith(
                      color: Colors.white,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  // The key restarts the clock on progress.
                  _SlowNote(key: ValueKey('${playlist.status}-$across'), reading: reading),
                ],
              ),
            ),
          ),
        ),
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
      child: Text(
        '$reason $close',
        style: Theme.of(context).textTheme.bodyMedium!.copyWith(color: Colors.white),
      ),
    );
  }
}
