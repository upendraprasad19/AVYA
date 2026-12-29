// The free extra week after the plan's fourth (first month 1e, plan
// docs/plans/2026-12-29-first-month-1e-after-week-four.md): when it is offered.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/service_providers.dart';
import 'package:icanbefitter/core/services/workout_read_service.dart';
import 'package:icanbefitter/core/utils/calendar_day_status.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show todayWorkoutProvider;
import 'package:icanbefitter/features/profile/providers/own_logs_back.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart'
    show subscriptionInfoProvider;

import '../services/next_card.dart' show daysAhead;
import 'phase_build_running_provider.dart';

/// The Monday the free extra week would start, or null when there is nothing
/// to offer. Never offers where `holdWeek()` would refuse to write.
final weekOfferProvider = Provider.autoDispose<DateTime?>((ref) {
  // Half a restored plan has an end date and no days.
  if (!ownLogsAreBack(ref)) return null;
  if (ref.watch(subscriptionInfoProvider).isPro) return null;
  if (ref.watch(phaseBuildRunningProvider)) return null;
  ref.watch(todayWorkoutProvider);
  if (WorkoutReadService.instance.completedWorkoutDayCount() == 0) return null;
  final schedule = ref.read(workoutScheduleReadServiceProvider);
  final end = schedule.getPlanEndDate();
  if (schedule.getPlanStartDate() == null || end == null) return null;
  final today = istMidnight(nowWall());
  // The plan's last week only: once it has ended the expired card speaks.
  final left = daysAhead(today, end);
  if (left < 0 || left > 6) return null;
  // The test holdWeek() refuses on.
  final latestHold = schedule.latestCoveredHoldDate();
  if (latestHold != null &&
      !latestHold.isBefore(schedule.normalizeToMonday(nowWall()))) {
    return null;
  }
  final monday =
      schedule.normalizeToMonday(DateTime(end.year, end.month, end.day + 1));
  // Nothing still to do, up to the end of the week it would write.
  final days = daysAhead(today, monday) + 7;
  for (var i = 0; i < days; i++) {
    final date = DateTime(today.year, today.month, today.day + i);
    final status = calendarDayStatusOf(schedule.getScheduleForDate(date),
        isPast: false, isToday: i == 0);
    if (status == CalendarDayStatus.planned) return null;
  }
  return monday;
});

/// Where the card stands: each remembers only its own booking.
enum WeekSurface { home, finish }

/// The Monday of the extra week booked from this surface's card. Forgotten with
/// the account.
class WeekBooked extends Notifier<DateTime?> {
  WeekBooked(this.surface);
  final WeekSurface surface;

  @override
  DateTime? build() {
    ref.watch(authUserIdTokenProvider);
    return null;
  }

  void mark(DateTime monday) => state = monday;
}

final weekBookedProvider = NotifierProvider.autoDispose
    .family<WeekBooked, DateTime?, WeekSurface>(WeekBooked.new);

/// Whether the card still says "booked": only until that week starts (Home
/// lives as long as the app), and not for somebody who is PRO by now. It is
/// what keeps the card after the offer has turned to null.
final weekBookedShownProvider =
    Provider.autoDispose.family<bool, WeekSurface>((ref, surface) {
  final monday = ref.watch(weekBookedProvider(surface));
  if (monday == null) return false;
  if (ref.watch(subscriptionInfoProvider).isPro) return false;
  ref.watch(todayWorkoutProvider); // the day change re-reads it
  return istMidnight(nowWall()).isBefore(monday);
});
