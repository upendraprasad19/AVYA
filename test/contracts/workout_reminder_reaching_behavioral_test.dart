// First month 2c: whom the app promises a reminder. The time rule itself is pinned to the database by
// workout_reminder_reach_parity_test.dart; here what stands before it: the phone's switch, the person's switches and
// the day cards the early message needs.

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/features/profile/services/notification_prefs_repository.dart';
import 'package:icanbefitter/features/profile/services/workout_reminder_reach.dart';

import '../features/train/log_exercise/card_harness.dart';

void main() {
  const evening = {'preferred_workout_time': '18:00', 'wake_up_time': '07:00:00'};
  const dawn = {'preferred_workout_time': '06:00', 'wake_up_time': '07:00:00'};

  Future<void> given(WidgetTester tester, {Map<String, bool> off = const {}, bool cardsOff = false}) async {
    notificationsAllowed = () => true;
    addTearDown(() => notificationsAllowed = phoneAllowsNotifications);
    await ensureHive(tester);
    await tester.runAsync(() async {
      await HiveService.instance.userBox.put(NotificationPrefsRepository.hiveKey, {
        for (final e in off.entries) e.key: {'enabled': e.value},
      });
      await HiveService.instance.configBox.put('disable_day_cards', cardsOff);
    });
    addTearDown(() => tester.runAsync(() => HiveService.instance.configBox.delete('disable_day_cards')));
  }

  testWidgets('both kinds are promised, at the quarter the server sends', (tester) async {
    await given(tester);
    expect(workoutReminderReaching(evening), 17 * 60 + 30);
    expect(workoutReminderReaching(dawn), 5 * 60 + 30);
    expect(workoutReminderReaching({...evening, 'preferred_workout_time': '18:10'}), 17 * 60 + 45);
    expect(workoutReminderReaching(const {}), isNull);
  });

  testWidgets('notifications off on the phone: nothing is promised', (tester) async {
    await given(tester);
    notificationsAllowed = () => false;
    expect(workoutReminderReaching(evening), isNull);
    // The real switch, with no plugin to answer, is a no.
    notificationsAllowed = phoneAllowsNotifications;
    expect(workoutReminderReaching(evening), isNull);
  });

  testWidgets('workout reminders switched off: nothing', (tester) async {
    await given(tester, off: {'workout_reminders': false});
    expect(workoutReminderReaching(evening), isNull);
    expect(workoutReminderReaching(dawn), isNull);
  });

  testWidgets('the morning message switched off decides like the server', (tester) async {
    // 07:30 with a wake-up time of 07:00: the reminder and the wake-up time fall together.
    const together = {'preferred_workout_time': '07:30', 'wake_up_time': '07:00:00'};
    await given(tester, cardsOff: true);
    expect(workoutReminderReaching(together), isNull, reason: 'only the early message, which needs the day cards');
    await given(tester, off: {'morning_checkin': false}, cardsOff: true);
    expect(workoutReminderReaching(together), 7 * 60, reason: 'a reminder of its own');
  });

  testWidgets('without day cards the early message cannot come; the ordinary reminder can', (tester) async {
    await given(tester, cardsOff: true);
    expect(workoutReminderReaching(dawn), isNull);
    expect(workoutReminderReaching(evening), 17 * 60 + 30);
  });
}
