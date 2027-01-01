import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:icanbefitter/core/theme/colors.dart';

/// The moving compass in the circle beside "Aye Captain" (founder 2027-01-01):
/// a level ring, two rings turning inside it, one needle. Always there and
/// always moving; while the coach works ([thinking]) the rings turn faster and
/// the needle searches. Decoration only: a screen reader hears nothing of it.
///
/// It stands still off the tab (`TickerMode`) and when the phone asks for no
/// animations.
class CoachCompass extends StatefulWidget {
  const CoachCompass({super.key, required this.thinking, this.size = 52});

  final bool thinking;
  final double size;

  @override
  State<CoachCompass> createState() => _CoachCompassState();
}

class _CoachCompassState extends State<CoachCompass>
    with SingleTickerProviderStateMixin {
  final CompassMotion _motion = CompassMotion();
  late final Ticker _ticker = createTicker(_onTick);
  Duration _last = Duration.zero;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (still && _ticker.isActive) {
      _ticker.stop();
    } else if (!still && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _onTick(Duration elapsed) {
    final dt = (elapsed - _last).inMicroseconds / 1e6;
    // 30 pictures a second are enough for 52 dp.
    if (dt < 1 / 31) return;
    _last = elapsed;
    _motion.advance(dt, thinking: widget.thinking);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          color: AppColors.bg.withValues(alpha: 0.82),
          shape: BoxShape.circle,
          border: Border.all(color: AppColors.accent, width: 1.5),
        ),
        child: CustomPaint(painter: CoachCompassPainter(_motion)),
      ),
    ),
  );
}

/// Where the rings and the needle are. Moved by time steps, never worked out
/// from a start time: a change of speed then never makes them jump.
@visibleForTesting
class CompassMotion extends ChangeNotifier {
  /// Each ring's turn round the upright axis.
  final List<double> turns = [0.4, 2.1, 4.0];

  /// 0 at rest, 1 while the coach works.
  double spin = 0;
  double _time = 0;

  /// The needle points up and to the left, at the ship in the picture.
  double get heading =>
      -0.42 + spin * math.sin(_time * 2.3) * 1.5 + math.sin(_time * 0.9) * 0.03;

  /// How far each ring leans out of level.
  List<double> get leans {
    final lift = math.max(spin, 0.8);
    return [
      0.001,
      0.07 + lift * 0.95 + math.sin(_time * 0.5 + 2) * 0.03,
      0.13 + lift * 1.3 + math.sin(_time * 0.5 + 4) * 0.03,
    ];
  }

  static const List<double> _speeds = [0.16, -0.22, 0.3];

  void advance(double seconds, {required bool thinking}) {
    final dt = seconds.clamp(0.0, 0.1); // back from the background: no leap
    _time += dt;
    spin += ((thinking ? 1 : 0) - spin) * math.min(1, dt * (thinking ? 4 : 2));
    for (var i = 0; i < 3; i++) {
      turns[i] += dt * _speeds[i] * (3.4 + spin * 9);
    }
    notifyListeners();
  }
}

@visibleForTesting
class CoachCompassPainter extends CustomPainter {
  CoachCompassPainter(this.motion) : super(repaint: motion);

  final CompassMotion motion;

  static const int _segments = 40;
  static const List<double> _radii = [1, 0.83, 0.68];
  static final double _cos = math.cos(0.5), _sin = math.sin(0.5);

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide * 0.43;
    final c = size.center(Offset.zero);

    // A point of the compass (x right, y up, z away) on the circle, seen from
    // above at an angle, and how far away it is.
    (Offset, double) at(double x, double y, double z) {
      final up = y * _cos + z * _sin, far = z * _cos - y * _sin;
      final s = 4.2 / (4.2 + far);
      return (Offset(c.dx + x * r * s, c.dy - up * r * s), far);
    }

    final faces = <_Face>[];
    final glow = Paint()
      ..style = PaintingStyle.stroke
      ..blendMode = BlendMode.plus;
    final leans = motion.leans;
    for (var i = 0; i < 3; i++) {
      final lean = leans[i], turn = motion.turns[i], rr = _radii[i];
      final n = (
        math.sin(lean) * math.cos(turn),
        math.cos(lean),
        math.sin(lean) * math.sin(turn),
      );
      final l = math.sqrt(n.$2 * n.$2 + n.$1 * n.$1);
      final ax = n.$2 / l, ay = -n.$1 / l;
      final bx = -n.$3 * ay, by = n.$3 * ax, bz = n.$1 * ay - n.$2 * ax;
      final h = i == 0 ? 0.042 : 0.03;
      final line = Path();
      Offset? a0, b0;
      double z0 = 0;
      var shade0 = 0.0;
      for (var j = 0; j <= _segments; j++) {
        final q = j / _segments * 2 * math.pi;
        final cq = math.cos(q), sq = math.sin(q);
        final x = ax * cq + bx * sq, y = ay * cq + by * sq, z = bz * sq;
        final (a, za) = at(
          x * rr + n.$1 * h,
          y * rr + n.$2 * h,
          z * rr + n.$3 * h,
        );
        final (b, _) = at(
          x * rr - n.$1 * h,
          y * rr - n.$2 * h,
          z * rr - n.$3 * h,
        );
        final shade = math
            .pow(0.5 + 0.5 * (x * 0.45 + y * 0.55 - z * 0.5), 3)
            .toDouble();
        final mid = Offset.lerp(a, b, 0.5)!;
        if (j == 0) {
          line.moveTo(mid.dx, mid.dy);
        } else {
          line.lineTo(mid.dx, mid.dy);
          final near = (0.82 - 0.3 * za).clamp(0.45, 1.0);
          final color = Color.lerp(
            AppColors.bg,
            Color.lerp(
              AppColors.compassRingDim,
              AppColors.compassRingLit,
              shade0,
            ),
            (0.72 + 0.28 * shade0) * near,
          )!;
          faces
            ..add(_Face((z0 + za) / 2, a0!, a, b, color))
            ..add(_Face((z0 + za) / 2, a0, b, b0!, color));
        }
        a0 = a;
        b0 = b;
        z0 = za;
        shade0 = shade;
      }
      canvas
        ..drawPath(
          line,
          glow
            ..color = AppColors.compassGlow.withValues(alpha: 0.06)
            ..strokeWidth = size.shortestSide * 0.09,
        )
        ..drawPath(
          line,
          glow
            ..color = AppColors.compassGlow.withValues(alpha: 0.1)
            ..strokeWidth = size.shortestSide * 0.045,
        );
    }
    faces.sort((a, b) => b.z.compareTo(a.z));

    // The needle, on top so it reads at this size: gold towards the ship.
    final yaw = motion.heading, sx = math.sin(yaw), sz = math.cos(yaw);
    final tip = at(sx * 0.83, 0, sz * 0.83).$1;
    final tail = at(-sx * 0.65, 0, -sz * 0.65).$1;
    final right = at(sz * 0.19, 0, -sx * 0.19).$1;
    final left = at(-sz * 0.19, 0, sx * 0.19).$1;
    final top = at(0, 0.13, 0).$1;
    faces
      ..add(_Face(0, tip, left, top, AppColors.compassNeedle[0]))
      ..add(_Face(0, tip, top, right, AppColors.compassNeedle[1]))
      ..add(_Face(0, tail, left, top, AppColors.compassNeedle[2]))
      ..add(_Face(0, tail, top, right, AppColors.compassNeedle[3]));

    final points = Float32List(faces.length * 6);
    final colors = Int32List(faces.length * 3);
    for (var i = 0; i < faces.length; i++) {
      final f = faces[i];
      points
        ..[i * 6] = f.a.dx
        ..[i * 6 + 1] = f.a.dy
        ..[i * 6 + 2] = f.b.dx
        ..[i * 6 + 3] = f.b.dy
        ..[i * 6 + 4] = f.c.dx
        ..[i * 6 + 5] = f.c.dy;
      colors.fillRange(i * 3, i * 3 + 3, f.color.toARGB32());
    }
    final mesh = ui.Vertices.raw(VertexMode.triangles, points, colors: colors);
    canvas.drawVertices(mesh, BlendMode.dst, Paint());
    mesh.dispose();
  }

  @override
  bool shouldRepaint(CoachCompassPainter old) => old.motion != motion;
}

/// One triangle and how far away it is.
class _Face {
  const _Face(this.z, this.a, this.b, this.c, this.color);

  final double z;
  final Offset a, b, c;
  final Color color;
}
