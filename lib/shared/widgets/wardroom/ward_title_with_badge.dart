import 'package:flutter/material.dart';
import 'package:icanbefitter/core/utils/text_room.dart';

/// The title line of a tab: the title, and a badge (the streak) at its right.
/// The badge grows with the system text and never shrinks, so with large text
/// on a narrow phone it left a title that shrinks to its room a quarter of its
/// size: there it stands below the title (OI-715, diagnose `7b2e5d`).
class WardTitleWithBadge extends StatelessWidget {
  const WardTitleWithBadge({
    super.key,
    required this.title,
    required this.badge,
    this.gap = 8,
  });

  /// Gets the room the badge leaves, or the whole width.
  final Widget title;
  final Widget badge;

  /// The room between the two on one line.
  final double gap;

  @override
  Widget build(BuildContext context) {
    if (textRoomIsTight(context)) {
      return SizedBox(
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [title, const SizedBox(height: 6), badge],
        ),
      );
    }
    return Row(
      children: [Expanded(child: title), SizedBox(width: gap), badge],
    );
  }
}
