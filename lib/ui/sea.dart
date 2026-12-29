import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../state/player.dart';

/// The movement of the water. It rolls while a song plays and lies down when the music stops.
class Sea extends StatefulWidget {
  const Sea({super.key, required this.player, required this.child});
  final Player player;
  final Widget child;

  static SeaState of(BuildContext context) => context.getInheritedWidgetOfExactType<_SeaScope>()!.sea;

  @override
  State<Sea> createState() => SeaState();
}

class SeaState extends State<Sea> with SingleTickerProviderStateMixin {
  /// Half of a phone's frames are enough for slow water, and cost half the battery.
  static const _frame = Duration(milliseconds: 32);
  static const _calm = 0.4;

  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;
  final movement = _Movement();
  bool _isStill = false;

  @override
  void initState() {
    super.initState();
    widget.player.addListener(_onPlayer);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _isStill = MediaQuery.disableAnimationsOf(context);
    _onPlayer();
  }

  @override
  void dispose() {
    widget.player.removeListener(_onPlayer);
    _ticker.dispose();
    movement.dispose();
    super.dispose();
  }

  bool get _isPlaying => widget.player.track != null && widget.player.queue.playing;

  void _onPlayer() {
    if (_isStill) {
      if (_ticker.isActive) _ticker.stop();
      movement._set(0, _isPlaying ? 1 : _calm);
    } else if (_isPlaying && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _tick(Duration now) {
    final step = now - _last;
    if (step < _frame) return;
    _last = now;
    final seconds = min(step.inMicroseconds / 1e6, 0.1);
    final target = _isPlaying ? 1.0 : _calm;
    final swell = movement.swell + (target - movement.swell) * min(1, seconds * 3);
    movement._set(movement.phase + seconds * 1.1 * swell, swell);
    if (!_isPlaying && (swell - _calm).abs() < 0.01) _ticker.stop();
  }

  @override
  Widget build(BuildContext context) => _SeaScope(this, child: widget.child);
}

class _SeaScope extends InheritedWidget {
  const _SeaScope(this.sea, {required super.child});
  final SeaState sea;
  @override
  bool updateShouldNotify(_SeaScope old) => false;
}

class _Movement extends ChangeNotifier {
  double phase = 0;
  double swell = SeaState._calm;

  void _set(double phase, double swell) {
    if (this.phase == phase && this.swell == swell) return;
    this.phase = phase;
    this.swell = swell;
    notifyListeners();
  }
}

/// The form of one wave. Two sines of different lengths, so that it does not look drawn with a ruler.
class Swell {
  const Swell({this.height = 9, this.length = 290, this.start = 0});

  /// A different wave for each number.
  Swell.of(int number, {this.height = 9}) : length = 250 + (number * 37 % 5) * 20, start = number * 1.9 + 0.6;

  /// Half of the way from the lowest to the highest point.
  final double height;
  final double length;
  final double start;

  /// From 0 to twice [height], downwards.
  double at(double x, [double phase = 0, double size = 1]) =>
      height +
      height *
          size *
          (0.75 * sin(2 * pi * x / length + start + phase) +
              0.25 * sin(2 * pi * x / (length * 0.55) + start * 1.7 + phase * 1.6));
}

/// Water with a wave on top, and the ferry when there is a place for it.
class Water extends StatelessWidget {
  const Water({
    super.key,
    required this.color,
    this.swell = const Swell(),
    this.moves = false,
    this.top = 0,
    this.below = 1,
    this.ferry,
    this.ferryAt,
    this.ferryColor = Colors.black,
    this.ferryWidth = 28,
    this.child,
  });
  final Color color;
  final Swell swell;

  /// Rolls with the music. Other water keeps its form.
  final bool moves;

  /// Free space above the wave, for the ferry.
  final double top;

  /// How far the water goes on below this widget. One point closes the gap that rounding leaves
  /// before the next wave.
  final double below;

  /// Where the ferry is, from 0 to 1.
  final double Function()? ferry;

  /// Tells when [ferry] has changed.
  final Listenable? ferryAt;
  final Color ferryColor;
  final double ferryWidth;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final sea = moves ? Sea.of(context).movement : null;
    return CustomPaint(painter: _WaterPainter(this, sea, Listenable.merge([sea, ferryAt])), child: child);
  }
}

class _WaterPainter extends CustomPainter {
  _WaterPainter(this.water, this.sea, Listenable repaint) : super(repaint: repaint);
  final Water water;
  final _Movement? sea;

  static final _ferry = Path()
    ..addPolygon(const [Offset(9, 1), Offset(9, 9), Offset(16, 5)], true)
    ..addPolygon(const [Offset(1, 11), Offset(27, 11), Offset(23, 19), Offset(5, 19)], true);

  @override
  void paint(Canvas canvas, Size size) {
    final swell = water.swell;
    double surface(double x) => water.top + swell.at(x, sea?.phase ?? 0, sea?.swell ?? 1);

    if (water.ferry case final place?) {
      final x = ferryX(place(), size.width, water.ferryWidth);
      final scale = water.ferryWidth / 28;
      final reach = water.ferryWidth / 2;
      canvas
        ..save()
        ..translate(x, surface(x))
        ..rotate(atan2(surface(x + reach) - surface(x - reach), 2 * reach) * 0.6)
        ..scale(scale)
        // The keel is a little under water; the wave is drawn over it.
        ..translate(-14, -17)
        ..drawPath(_ferry, Paint()..color = water.ferryColor)
        ..restore();
    }

    final path = Path()..moveTo(0, surface(0));
    for (var x = 6.0; x < size.width + 6; x += 6) {
      path.lineTo(min(x, size.width), surface(min(x, size.width)));
    }
    path
      ..lineTo(size.width, size.height + water.below)
      ..lineTo(0, size.height + water.below)
      ..close();
    canvas.drawPath(path, Paint()..color = water.color);
  }

  @override
  bool shouldRepaint(_WaterPainter old) => true;
}

/// The ferry stays inside the picture at both ends.
double ferryX(double share, double width, double ferry) {
  final edge = ferry / 2 + 6;
  return edge + share.clamp(0.0, 1.0) * max(0, width - 2 * edge);
}

/// The other way around: which share belongs to this place.
double ferryShare(double x, double width, double ferry) {
  final edge = ferry / 2 + 6;
  return ((x - edge) / max(1, width - 2 * edge)).clamp(0.0, 1.0);
}
