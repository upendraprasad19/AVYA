// The session the finish screen's next-workout card names (first month 1d).

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/service_providers.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show CalendarDayStatus, calendarDayStatusOf, nextSessionProvider, todayWorkoutProvider;

import '../services/next_card.dart';

typedef NextCard = ({DateTime date, String name, String focus, int days});

/// Today when today still stands planned (a session finished after midnight or
/// resumed from an earlier day is saved there, not on today), else Home's next
/// session. Null when none stands in the coming two weeks.
final nextCardProvider = Provider.autoDispose<NextCard?>((ref) {
  if (ref.watch(authUserIdTokenProvider) == '<anon>') return null;
  ref.watch(todayWorkoutProvider);
  final next = ref.watch(nextSessionProvider);
  final schedule = ref.read(workoutScheduleReadServiceProvider);
  final today = istMidnight(nowWall());
  final todayRow = schedule.getScheduleForDate(today);
  final todayName = todayRow?['workout_name'];
  final ({DateTime date, String name})? session =
      calendarDayStatusOf(todayRow, isPast: false, isToday: true) ==
                  CalendarDayStatus.planned &&
              todayName is String &&
              todayName.trim().isNotEmpty
          ? (date: today, name: todayName.trim())
          : next;
  if (session == null) return null;
  final focus = schedule.getScheduleForDate(session.date)?['workout_focus'];
  return (
    date: session.date,
    name: session.name,
    focus: focus is String ? focus.trim() : '',
    days: daysAhead(today, session.date),
  );
});
