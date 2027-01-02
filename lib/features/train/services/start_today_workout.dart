import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/train_provider.dart';
import '../widgets/readiness_sheet.dart';

/// The ONE start of today's workout from outside Train (Home's card, its day
/// sheet, the welcome-back card, the coach's first line): today's day built
/// from the stored schedule row, then the canonical
/// `beginWorkoutWithReadiness`, then the screen (diagnose 7c3e91).
Future<void> startTodayWorkout(BuildContext context, WidgetRef ref) async {
  final day = workoutDayForDate(DateTime.now());
  if (day == null) return;
  await beginWorkoutWithReadiness(context, ref, day);
  if (context.mounted) context.go('/train/active-workout');
}
