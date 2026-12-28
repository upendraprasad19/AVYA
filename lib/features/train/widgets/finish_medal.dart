// The "First Rep" medal on the finish screen (first month 1c): AVYA's seal made
// large, in three gold tones, with the badge name and the date engraved round
// it. It lands once, with one vibration.

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';

class FinishMedal extends StatefulWidget {
  const FinishMedal({
    super.key,
    required this.engraving,
    required this.earnedBy,
  });

  /// The words round the medal ("FIRST REP · 28 DEC 2026").
  final String engraving;

  /// What earned it (the session's summary): the medal lands once per object,
  /// so returning from REVIEW WORKOUT shows it still and silent.
  final Object earnedBy;

  static const double size = 138;

  @override
  State<FinishMedal> createState() => _FinishMedalState();
}

class _FinishMedalState extends State<FinishMedal>
    with SingleTickerProviderStateMixin {
  static Object? _landed;

  late final AnimationController _land = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
  );

  late final CurvedAnimation _curve =
      CurvedAnimation(parent: _land, curve: Curves.easeOutBack);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_land.isAnimating || _land.isCompleted) return;
    if (identical(_landed, widget.earnedBy)) {
      _land.value = 1;
      return;
    }
    _landed = widget.earnedBy;
    HapticFeedback.mediumImpact();
    if (MediaQuery.disableAnimationsOf(context)) {
      _land.value = 1;
    } else {
      _land.forward();
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _land.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '${widget.engraving} medal',
      image: true,
      child: FadeTransition(
        opacity: _land,
        child: ScaleTransition(
          scale: Tween<double>(begin: 1.35, end: 1).animate(_curve),
          child: CustomPaint(
            size: const Size.square(FinishMedal.size),
            painter: _MedalPainter(widget.engraving),
          ),
        ),
      ),
    );
  }
}

class _MedalPainter extends CustomPainter {
  const _MedalPainter(this.engraving);
  final String engraving;

  @override
  void paint(Canvas canvas, Size size) {
    // Drawn on the design's 150-unit square.
    canvas.scale(size.width / 150);
    const c = Offset(75, 75);
    final box = Rect.fromCircle(center: c, radius: 72);
    final metal = const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        AppColors.accentHi,
        AppColors.accent,
        AppColors.accentDeep,
        AppColors.accentHi,
      ],
      stops: [0, 0.38, 0.72, 1],
    ).createShader(box);
    Paint ring(double width) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..shader = metal;
    Paint line(double width, double alpha) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..color = AppColors.accent.withValues(alpha: alpha);

    canvas.drawCircle(c, 72, Paint()..color = AppColors.bgRaise);
    canvas.drawCircle(c, 72, ring(4));
    for (var i = 0; i < 72; i++) {
      final a = i * 5 * pi / 180;
      final inner = i % 6 == 0 ? 63.0 : 65.5;
      final dir = Offset(sin(a), -cos(a));
      canvas.drawLine(c + dir * inner, c + dir * 68.5, line(0.9, 0.55));
    }

    // The words, twice round, one letter at a time.
    final words = '$engraving  ·  '.toUpperCase();
    final letters = (words + words).characters.toList();
    final step = 2 * pi / letters.length;
    for (var i = 0; i < letters.length; i++) {
      if (letters[i] == ' ') continue;
      final glyph = TextPainter(
        text: TextSpan(
          text: letters[i],
          style: AppTypography.mono.copyWith(
            fontSize: 8,
            color: AppColors.accent,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(i * step);
      glyph.paint(canvas, Offset(-glyph.width / 2, -55 - glyph.height / 2));
      canvas.restore();
      glyph.dispose();
    }

    canvas.drawCircle(c, 43, ring(1.6));
    canvas.drawCircle(c, 40, line(0.7, 0.3));

    const icon = Icons.fitness_center;
    final mark = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontSize: 55,
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          foreground: Paint()..shader = metal,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    mark.paint(canvas, c - Offset(mark.width / 2, mark.height / 2));
    mark.dispose();
  }

  @override
  bool shouldRepaint(_MedalPainter old) => old.engraving != engraving;
}
