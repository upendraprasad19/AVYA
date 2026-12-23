// Weight photo timeline, slice 4 (founder decision D15): the Monday weigh-in
// and photo switch on the notification settings screen.
//
// The row sits directly under Morning Check-in, is ON until the user turns it
// off (the server reads an absent key as SEND), is never locked for a free
// user, and its toggle hands the caller `weekly_checkin_reminder:
// {enabled: false}` (ProfileScreen's onSave writes that map through
// NotificationPrefsRepository; the repository half is pinned in
// test/contracts/notification_pro_key_scoping_test.dart).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/screens/notification_settings_screen.dart';
import 'package:icanbefitter/features/profile/widgets/profile_row.dart';

const _title = 'Monday Weigh-in & Photo';

Finder _rowOf(String title) => find.ancestor(
      of: find.text(title),
      matching: find.byWidgetPredicate(
          (w) => w.runtimeType.toString() == '_NotificationRow'),
    );

Finder _toggleOf(String title) =>
    find.descendant(of: _rowOf(title), matching: find.byType(ProfileToggle));

Future<List<Map<String, dynamic>>> _open(
  WidgetTester tester,
  Map<String, dynamic> prefs, {
  bool isPro = false,
}) async {
  final saved = <Map<String, dynamic>>[];
  // The morning row reads the profile's wake-up time (OI-737).
  await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
    home: NotificationSettingsScreen(
      notifPrefs: prefs,
      isPro: isPro,
      onSave: (m) => saved.add(<String, dynamic>{
        for (final e in m.entries)
          e.key: e.value is Map
              ? Map<String, dynamic>.from(e.value as Map)
              : e.value,
      }),
    ),
  )));
  await tester.pump();
  return saved;
}

void main() {
  // A non-empty map, so the screen uses the caller's values and its onSave
  // (an empty one makes it read and write Hive itself).
  const other = <String, dynamic>{
    'streak_alerts': <String, dynamic>{'enabled': true},
  };

  testWidgets('the row sits directly under Morning Check-in, above Workout Reminder',
      (tester) async {
    await _open(tester, other);
    expect(find.text(_title), findsOneWidget);
    final morning = tester.getTopLeft(find.text('Morning Check-in')).dy;
    final monday = tester.getTopLeft(find.text(_title)).dy;
    final workout = tester.getTopLeft(find.text('Workout Reminder')).dy;
    expect(morning < monday && monday < workout, isTrue,
        reason: 'morning=$morning monday=$monday workout=$workout');
    // No row sits between Morning Check-in and it.
    final titles = <String, double>{
      for (final t in const [
        'Streak Alerts',
        'Weekly Recap',
        'Subscription Reminders',
        'Protein Alerts',
      ])
        t: tester.getTopLeft(find.text(t)).dy,
    };
    for (final e in titles.entries) {
      expect(e.value > workout, isTrue, reason: e.key);
    }
  });

  testWidgets('ON until turned off; a free user gets a switch, not a lock',
      (tester) async {
    await _open(tester, other);
    final toggle = tester.widget<ProfileToggle>(_toggleOf(_title));
    expect(toggle.value, isTrue);
    expect(
        find.descendant(
            of: _rowOf(_title), matching: find.byIcon(Icons.lock_outline)),
        findsNothing);
  });

  testWidgets('turning it off hands the caller weekly_checkin_reminder off, and nothing else changes',
      (tester) async {
    final saved = await _open(tester, other);
    await tester.tap(_toggleOf(_title));
    await tester.pump();
    expect(saved, hasLength(1));
    expect(saved.single['weekly_checkin_reminder'],
        <String, dynamic>{'enabled': false});
    expect(saved.single['streak_alerts'], <String, dynamic>{'enabled': true});
    expect(saved.single.containsKey('morning_checkin'), isFalse);
    expect(tester.widget<ProfileToggle>(_toggleOf(_title)).value, isFalse);
    // Morning Check-in still reads ON.
    expect(tester.widget<ProfileToggle>(_toggleOf('Morning Check-in')).value,
        isTrue);

    await tester.tap(_toggleOf(_title));
    await tester.pump();
    expect(saved.last['weekly_checkin_reminder'],
        <String, dynamic>{'enabled': true});
  });

  testWidgets('a stored OFF shows OFF; turning the morning check-in off leaves it alone',
      (tester) async {
    final saved = await _open(tester, <String, dynamic>{
      'weekly_checkin_reminder': <String, dynamic>{'enabled': false},
    });
    expect(tester.widget<ProfileToggle>(_toggleOf(_title)).value, isFalse);

    await tester.tap(_toggleOf('Morning Check-in'));
    await tester.pump();
    expect(saved.single['morning_checkin'], <String, dynamic>{'enabled': false});
    expect(saved.single['weekly_checkin_reminder'],
        <String, dynamic>{'enabled': false});
  });
}
