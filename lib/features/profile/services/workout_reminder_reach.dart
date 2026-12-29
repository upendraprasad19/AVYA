// Will the server's reminder before the usual workout time reach this person,
// and when (first month 2c, CLAUDE.md rule 25). Whatever promises a reminder
// asks here.

import 'package:flutter/foundation.dart';
import 'package:icanbefitter/core/services/sync_flags.dart';
import 'package:icanbefitter/core/utils/clock_text.dart';
import 'package:onesignal_flutter/onesignal_flutter.dart';

import 'morning_message_hours.dart';
import 'notification_prefs_repository.dart';

/// `early`: the reminder of its own. `morning`: the one early message in place
/// of the morning message, for whoever trains before a reminder of its own
/// would fit.
enum WorkoutReminderKind { early, morning }

/// When and as what the server reminds, by its own rule: the database function
/// `workout_reminder_open`, asked every quarter of an hour. Null = never.
/// Pinned to that function by `workout_reminder_reach_fixture.json`.
({int minute, WorkoutReminderKind kind})? workoutReminderOf({
  required Object? usual,
  required Object? wake,
  required bool morningOn,
}) {
  final time = clockOf(usual);
  if (time == null) return null;
  final training = minuteOfClock(time);
  if (training < 30) return null;
  // The first quarter hour at or after half an hour before.
  final at = ((training - 30 + 14) ~/ 15) * 15;
  // The database reads a wake-up time of `6:30` too.
  final up =
      minuteOfClock(clockOf(wake) ?? clockOf('0$wake') ?? kDefaultWakeUp);
  if (morningOn ? at > (up ~/ 15) * 15 : at >= up) {
    return (minute: at, kind: WorkoutReminderKind.early);
  }
  // The runs that send the morning messages, up to the last "Good morning".
  if (at < kMorningMessageFrom || at > 11 * 60 + 45) return null;
  return (minute: at, kind: WorkoutReminderKind.morning);
}

/// The minute of the day of the reminder that reaches [profile]'s owner on this
/// phone on a workout day, null when none can.
int? workoutReminderReaching(Map<String, dynamic> profile) {
  if (kIsWeb || !notificationsAllowed()) return null;
  final wants = NotificationPrefsRepository.emissionMap();
  bool on(String key) => wants[key]!['enabled'] != false;
  if (!on('workout_reminders')) return null;
  final reminder = workoutReminderOf(
    usual: profile['preferred_workout_time'],
    wake: profile['wake_up_time'],
    morningOn: on('morning_checkin'),
  );
  // The early message needs what this phone tells the server about the day.
  if (reminder?.kind == WorkoutReminderKind.morning &&
      !SyncFlags.dayCardsEnabled) {
    return null;
  }
  return reminder?.minute;
}

/// The phone's own switch for notifications.
bool Function() notificationsAllowed = phoneAllowsNotifications;

/// The phone's own question; it opens its settings for whoever refused before.
Future<void> Function() askToNotify = askPhoneToNotify;

@visibleForTesting
Future<void> askPhoneToNotify() async {
  try {
    await OneSignal.Notifications.requestPermission(true);
  } catch (_) {/* no answer is a no */}
}

@visibleForTesting
bool phoneAllowsNotifications() => OneSignal.Notifications.permission;
