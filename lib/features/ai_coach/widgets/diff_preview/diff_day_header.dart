import 'package:flutter/material.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/text_room.dart';

/// The first line of a day in the coach's plan previews: the day, the workout
/// and, for a day that is skipped or replaced, its [badge]. With large text on
/// a narrow phone the badge goes under the name, which then keeps its words:
/// it is what the user is asked to confirm (OI-715).
class DiffDayHeader extends StatelessWidget {
  const DiffDayHeader({
    super.key,
    required this.day,
    required this.name,
    required this.nameStyle,
    this.badge,
  });

  final Widget day;
  final String name;
  final TextStyle nameStyle;
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    // The previews stand in the coach's bubble, narrower than the screen.
    final tight = textRoomIsTight(context, needs: 300);
    final line = Row(
      children: [
        day,
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            name,
            style: nameStyle,
            maxLines: tight ? null : 1,
            overflow: tight ? null : TextOverflow.ellipsis,
          ),
        ),
        if (!tight && badge != null) badge!,
      ],
    );
    if (!tight || badge == null) return line;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [line, const SizedBox(height: 4), badge!],
    );
  }
}

/// What happens to a day, in one word: SKIP (DONE), REPLACES, MOVE ...
class DiffBadge extends StatelessWidget {
  const DiffBadge(this.label, this.color, {super.key});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          label,
          style: AppTypography.body.copyWith(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              color: color,
              letterSpacing: 0.5),
        ),
      );
}
