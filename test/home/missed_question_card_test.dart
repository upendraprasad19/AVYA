// Home's question about a missed workout (first month 3a): the real card over
// real Hive, the real swap engine and the real store.
// Week of Mon 9 to Sun 15 June 2031.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/missed_question_copy.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_allowance.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/missed_question_store.dart';
import 'package:icanbefitter/core/services/swap_service.dart';
import 'package:icanbefitter/core/services/unfinished_workout_store.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/home/providers/missed_question_provider.dart';
import 'package:icanbefitter/features/home/widgets/missed_question_card.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/services/workout_reminder_reach.dart';

import '../helpers/hive_test_setup.dart';

const mon = '2031-06-09', tue = '2031-06-10', wed = '2031-06-11';
DateTime ist(String day, String hhmm) => DateTime.parse('${day}T$hhmm:00+05:30');

Map<String, dynamic> workout(String date, String name) => {
      'date': date,
      'type': 'workout',
      'status': 'planned',
      'workout_name': name,
      'exercises': [
        {'exercise_name': 'Row', 'sets': 3}
      ],
    };
Map<String, dynamic> rest(String date) => {
      'date': date,
      'type': 'rest',
      'status': 'rest',
      'workout_name': 'Rest Day',
      'exercises': <Map<String, dynamic>>[],
    };

void main() {
  late Directory dir;
  final store = MissedQuestionStore.instance;
  final card = find.byKey(const ValueKey('missed-question'));
  late ProviderContainer c;

  setUp(() async {
    dir = await setUpHiveForTests();
    store.debugReset();
    DaySwapAllowance.debugConsumeForTests = (_) async => null;
    SwapService.debugOnPlanPushForTests = () {};
    notificationsAllowed = () => true;
  });
  tearDown(() async {
    notificationsAllowed = phoneAllowsNotifications;
    DaySwapAllowance.debugConsumeForTests = null;
    SwapService.debugOnPlanPushForTests = null;
    resetTestClock();
    await tearDownHiveForTests(dir);
  });

  Future<void> put(Map<String, dynamic> row) =>
      HiveService.instance.workoutBox.put('schedule_${row['date']}', row);
  Map<dynamic, dynamic> row(String day) =>
      HiveService.instance.workoutBox.get('schedule_$day') as Map;

  /// Monday's Push was missed; [rows] are the other days.
  Future<void> seed(WidgetTester t, String day, String clock, List<Map<String, dynamic>> rows,
      {String? usual, String name = 'Asha Rao'}) async {
    setTestClockTo(ist(day, clock));
    await t.runAsync(() async {
      await HiveService.instance.userBox.put('profile', {
        'id': 'A',
        'full_name': name,
        'onboarding_completed_at': '2031-06-01T10:00:00Z',
        'preferred_workout_time': ?usual,
      });
      await put(workout(mon, 'Push'));
      for (final r in rows) {
        await put(r);
      }
    });
  }

  /// Everything that may write to Hive runs in the real zone ([real]): a write
  /// begun under the fake clock never ends, and closing Hive would wait for it.
  Future<void> pump(WidgetTester t,
      {double width = 390, double text = 1, bool real = true}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 1400);
    addTearDown(t.view.reset);
    Future<void> run() async {
      await t.pumpWidget(ProviderScope(
      key: UniqueKey(),
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)), child: child!),
        home: Scaffold(
          body: Consumer(builder: (context, ref, _) {
            c = ProviderScope.containerOf(context);
            return const SingleChildScrollView(child: MissedQuestionCard());
          }),
        ),
      ),
      ));
      await t.pump();
      await t.pump();
    }

    await (real ? t.runAsync(run) : run());
  }

  Future<void> frames(WidgetTester t) => t.runAsync(() async {
        await t.pump();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await t.pump(const Duration(milliseconds: 400));
      });

  Future<void> tapOn(WidgetTester t, Finder what) async {
    await t.runAsync(() async {
      await t.tap(what);
      await Future<void>.delayed(const Duration(milliseconds: 60));
    });
    await frames(t);
  }

  /// A choice as written, or a button, which prints capitals.
  Future<void> tap(WidgetTester t, String label) {
    final choice = find.text(label);
    return tapOn(t, choice.evaluate().isEmpty ? find.text(label.toUpperCase()) : choice);
  }

  Finder button(String label) => find.text(label.toUpperCase());

  Future<void> end(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pump(const Duration(seconds: 6));
  }

  testWidgets('evening, tomorrow is rest: moved there, no move spent', (t) async {
    await seed(t, mon, '20:05', [rest(tue), workout(wed, 'Pull')], usual: '06:30');
    await pump(t);
    expect(find.text("TODAY'S PUSH"), findsOneWidget);
    expect(find.text(MissedQuestionCopy.question), findsOneWidget);
    expect(store.week(mon)!.missedOn, mon, reason: 'shown takes the week');
    await tap(t, 'No time');
    expect(find.text('Tomorrow is your rest day. Do Push then?'), findsOneWidget);
    expect(button("I'll do it tonight"), findsOneWidget);
    await tap(t, 'Move to tomorrow');
    expect(row(tue)['workout_name'], 'Push');
    expect(row(mon)['status'], 'rest');
    expect(card, findsNothing);
    expect(find.text('Push is on tomorrow.'), findsOneWidget);
    expect((store.week(mon)!.answer, store.week(mon)!.outcome), ('no_time', 'moved'));
    expect(DaySwapAllowance.instance.current(mon, isPro: false).used, 0);
    await end(t);
  });

  testWidgets('the evening answers that move nothing', (t) async {
    await seed(t, mon, '20:05', [rest(tue)], usual: '06:30');
    await pump(t);
    await tap(t, 'Too tired, or not in the mood');
    expect(find.textContaining('remind you'), findsNothing, reason: 'only for who forgot');
    await tap(t, "I'll do it tonight");
    expect(card, findsNothing);
    expect((store.week(mon)!.answer, store.week(mon)!.outcome), ('too_tired', 'tonight'));
    expect(row(mon)['workout_name'], 'Push');
    await end(t);
  });

  testWidgets('evening, tomorrow is a workout: nothing is offered', (t) async {
    await seed(t, mon, '20:05', [workout(tue, 'Pull'), rest(wed)], usual: '06:30');
    await pump(t);
    await tap(t, 'No time');
    expect(find.text("It's okay, life happens, Asha. Let's get back to it tomorrow."), findsOneWidget);
    expect(button('Move to tomorrow'), findsNothing);
    await tap(t, 'OK');
    expect(card, findsNothing);
    expect(store.week(mon)!.outcome, 'done');
    await end(t);
  });

  testWidgets('it comes at 8 PM while Home is open', (t) async {
    await seed(t, mon, '19:59', [rest(tue)], usual: '06:30');
    await pump(t, real: false);
    expect(card, findsNothing);
    expect(store.week(mon), isNull);
    setTestClockTo(ist(mon, '20:00').add(const Duration(seconds: 1)));
    await t.binding.delayed(const Duration(seconds: 62));
    await frames(t);
    expect(card, findsOneWidget);
    await end(t);
  });

  testWidgets('next morning, today is rest: moved to today', (t) async {
    await seed(t, tue, '09:00', [rest(tue), workout(wed, 'Pull')], usual: '18:00');
    await pump(t);
    expect(find.text("YESTERDAY'S PUSH"), findsOneWidget);
    await tap(t, 'No time');
    expect(find.text("Today is your rest day. Do Monday's Push this evening?"), findsOneWidget);
    expect(button("I'll do it tonight"), findsNothing);
    await tap(t, 'Move to today');
    expect(row(tue)['workout_name'], 'Push');
    expect(row(mon)[DaySwapRules.rescuedIntoKey], tue);
    expect(find.text('Push is on today.'), findsOneWidget);
    await end(t);
  });

  testWidgets('no usual time: mornings or evenings first, no time is saved', (t) async {
    await seed(t, tue, '09:00', [rest(tue)]);
    await pump(t);
    expect(find.text(MissedQuestionCopy.partQuestion), findsOneWidget);
    expect(find.text(MissedQuestionCopy.question), findsNothing);
    await tap(t, 'Mornings');
    expect(store.partOfDay, 'morning');
    await tap(t, 'No time');
    expect(find.text("Today is your rest day. Do Monday's Push today?"), findsOneWidget);
    expect(c.read(userProfileProvider)['preferred_workout_time'], isNull);
    await tap(t, 'Not this time');
    expect(store.week(mon)!.outcome, 'not_now');
    await end(t);
  });

  testWidgets('forgot, the time is kept: a reminder is promised', (t) async {
    await seed(t, tue, '09:00', [workout(tue, 'Pull')], usual: '18:00');
    await pump(t);
    await tap(t, 'Forgot');
    expect(find.text('6:00 PM. Still right?'), findsOneWidget);
    await tap(t, 'Keep it');
    expect(find.text("It's okay, life happens, Asha. Let's get back to it today."), findsOneWidget);
    expect(find.text("I'll remind you at 5:30 PM on workout days."), findsOneWidget);
    await end(t);
  });

  testWidgets('forgot, a new time: saved, and no promise the phone cannot keep', (t) async {
    notificationsAllowed = () => false;
    await seed(t, tue, '09:00', [rest(tue)], usual: '18:00');
    await pump(t);
    await tap(t, 'Forgot');
    await tap(t, 'Change');
    await tap(t, '7:00 AM');
    expect(c.read(userProfileProvider)['preferred_workout_time'], '07:00');
    expect(find.text("Today is your rest day. Do Monday's Push today?"), findsOneWidget);
    expect(find.textContaining('remind you'), findsNothing);
    await end(t);
  });

  testWidgets('a changed time does not take the evening card away', (t) async {
    await seed(t, mon, '20:05', [rest(tue)], usual: '06:30');
    await pump(t);
    await tap(t, 'Forgot');
    await tap(t, 'Change');
    await tap(t, '6:00 PM');
    expect(find.text('Tomorrow is your rest day. Do Push then?'), findsOneWidget);
    await end(t);
  });

  testWidgets('forgot without a time asks for one, from the list too', (t) async {
    await seed(t, tue, '09:00', [rest(tue)]);
    await pump(t);
    await tap(t, 'Evenings');
    await tap(t, 'Forgot');
    expect(find.text(MissedQuestionCopy.whichTime), findsOneWidget);
    await tap(t, 'Pick a time');
    await tap(t, '6:15 AM');
    expect(c.read(userProfileProvider)['preferred_workout_time'], '06:15');
    await end(t);
  });

  testWidgets('the words are counted as the server counts them', (t) async {
    await seed(t, tue, '09:00', [rest(tue), rest(wed), workout('2031-06-12', 'Legs')], usual: '18:00');
    await pump(t);
    await tap(t, 'Another reason');
    // 100 letters to the eye, 200 code points.
    await t.enterText(find.byType(TextField), 'की' * 100);
    await t.pump();
    expect(find.text('200/200'), findsOneWidget);
    await t.enterText(find.byType(TextField), '${'की' * 100}क');
    await t.pump();
    expect(find.text('200/200'), findsOneWidget, reason: 'the field shows what is kept');
    await tap(t, 'Send');
    expect(store.week(mon)!.note, 'की' * 100);
    await end(t);
  });

  testWidgets('a sick day that keeps its workout is not the day to come back on', (t) async {
    await seed(t, tue, '09:00', [
      rest(tue), {...workout(wed, 'Pull'), 'reason': 'sick'}, workout('2031-06-12', 'Legs'), //
    ], usual: '18:00');
    await pump(t);
    await tap(t, 'Another reason');
    await t.enterText(find.byType(TextField), 'exam');
    await t.pump();
    await tap(t, 'Send');
    expect(find.text('Stay strong, Asha. Come back stronger on Thursday.'), findsOneWidget);
    await end(t);
  });

  testWidgets('something else: the words are kept, nothing moves', (t) async {
    await seed(t, tue, '09:00', [rest(tue), rest(wed), workout('2031-06-12', 'Legs')], usual: '18:00');
    await pump(t);
    await tap(t, 'Another reason');
    await tap(t, 'Send');
    expect(store.week(mon)!.answer, isNull, reason: 'nothing typed yet');
    await t.enterText(find.byType(TextField), ' ${'x' * 250}');
    await t.pump();
    await tap(t, 'Send');
    expect(store.week(mon)!.note!.length, lessThanOrEqualTo(200));
    expect(find.text('Stay strong, Asha. Come back stronger on Thursday.'), findsOneWidget);
    expect(row(mon)['workout_name'], 'Push');
    await tap(t, 'OK');
    expect(card, findsNothing);
    await end(t);
  });

  testWidgets('closed: said once, not asked again this week', (t) async {
    await seed(t, tue, '09:00', [workout(tue, 'Pull')], usual: '18:00');
    await pump(t);
    await tapOn(t, find.byKey(const ValueKey('missed-question-close')));
    expect(find.text(MissedQuestionCopy.closed), findsOneWidget);
    expect(card, findsNothing);
    expect((store.week(mon)!.answer, store.week(mon)!.outcome), ('closed', 'done'));
    setTestClockTo(ist(wed, '09:00')); // Tuesday missed too
    c.invalidate(missedQuestionProvider);
    await frames(t);
    expect(card, findsNothing);
    await end(t);
  });

  testWidgets('a closed app goes on where it was', (t) async {
    await seed(t, tue, '09:00', [rest(tue)], usual: '18:00');
    await t.runAsync(() async => store.answer(mon, MissedAnswer.tooTired));
    await pump(t);
    expect(button('Move to today'), findsOneWidget);
    await tapOn(t, find.byKey(const ValueKey('missed-question-close')));
    expect(store.week(mon)!.outcome, 'not_now');
    await end(t);
  });

  testWidgets('silent: switched off, no profile, an unfinished workout', (t) async {
    await seed(t, tue, '09:00', [rest(tue)], usual: '18:00');
    await pump(t);
    bool asks() {
      c.invalidate(userProfileProvider);
      c.invalidate(missedQuestionProvider);
      return c.read(missedQuestionProvider) != null;
    }

    expect(asks(), isTrue);
    await t.runAsync(() => HiveService.instance.configBox.put(MissedQuestionStore.killSwitch, true));
    expect(asks(), isFalse);
    await t.runAsync(() => HiveService.instance.configBox.delete(MissedQuestionStore.killSwitch));
    await t.runAsync(() => HiveService.instance.workoutBox.put(UnfinishedWorkoutStore.missedKey, mon));
    expect(asks(), isFalse, reason: 'Home says already that it was not saved');
    await t.runAsync(() => HiveService.instance.workoutBox.delete(UnfinishedWorkoutStore.missedKey));
    expect(asks(), isTrue);
    await t.runAsync(() => HiveService.instance.userBox.delete('profile'));
    expect(asks(), isFalse);
    await end(t);
  });

  testWidgets('a narrow phone with large text', (t) async {
    await seed(t, mon, '20:05', [rest(tue)], usual: '06:30');
    await pump(t, width: 320, text: 1.6);
    await tap(t, 'Forgot');
    await tap(t, 'Change');
    expect(t.takeException(), isNull);
    await end(t);
  });

  test('Home shows it in the place of the streak warning', () {
    final home = File('lib/features/home/screens/home_screen.dart').readAsStringSync();
    final card = home.indexOf('const MissedQuestionCard(),');
    expect(card, greaterThan(0));
    expect(card, lessThan(home.indexOf('_buildStreakWarning(ref),')));
    expect(
        home,
        contains('Widget _buildStreakWarning(WidgetRef ref) {\n'
            '    if (ref.watch(welcomeBackProvider) != null ||\n'
            '        ref.watch(missedQuestionProvider) != null ||\n'
            '        ref.watch(sickSpanProvider) != null) {\n'
            '      return const SizedBox.shrink();'));
  });
}
