// Home for somebody who missed two or more workouts in a row (plan
// docs/plans/2026-12-30-welcome-back.md): the real card above the real
// missed-workout question, over real Hive and the real swap engine.
// Mon 9 to Sun 15 June 2031. The founder's case: six workouts a week, Monday
// done, Tuesday to Thursday missed, back on Friday.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/missed_question_copy.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_allowance.dart';
import 'package:icanbefitter/core/services/first_week_store.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/missed_question_store.dart';
import 'package:icanbefitter/core/services/no_gym/no_gym_service.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_service.dart';
import 'package:icanbefitter/core/services/swap_service.dart';
import 'package:icanbefitter/core/services/unfinished_workout_store.dart';
import 'package:icanbefitter/core/services/welcome_back_store.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/home/providers/missed_question_provider.dart';
import 'package:icanbefitter/features/home/providers/welcome_back_provider.dart';
import 'package:icanbefitter/features/home/widgets/missed_question_card.dart';
import 'package:icanbefitter/features/home/widgets/welcome_back_card.dart';

import '../helpers/hive_test_setup.dart';

const mon = '2031-06-09', tue = '2031-06-10', wed = '2031-06-11';
const thu = '2031-06-12', fri = '2031-06-13', sat = '2031-06-14', sun = '2031-06-15';
const nextMon = '2031-06-16', nextTue = '2031-06-17';
DateTime ist(String day, String hhmm) => DateTime.parse('${day}T$hhmm:00+05:30');

Map<String, dynamic> workout(String date, String name, {String status = 'planned'}) => {
      'date': date,
      'type': 'workout',
      'status': status,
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
  late ProviderContainer c;
  var starts = 0;
  final questions = MissedQuestionStore.instance;
  final store = WelcomeBackStore.instance;
  final card = find.byKey(const ValueKey('welcome-back'));
  final question = find.byKey(const ValueKey('missed-question'));

  setUp(() async {
    dir = await setUpHiveForTests();
    starts = 0;
    questions.debugReset();
    FirstWeekStore.instance.debugReset();
    DaySwapAllowance.debugConsumeForTests = (_) async => null;
    SwapService.debugOnPlanPushForTests = () {};
  });
  tearDown(() async {
    DaySwapAllowance.debugConsumeForTests = null;
    SwapService.debugOnPlanPushForTests = null;
    resetTestClock();
    await tearDownHiveForTests(dir);
  });

  Future<void> put(Map<String, dynamic> row) =>
      HiveService.instance.workoutBox.put('schedule_${row['date']}', row);
  Map<dynamic, dynamic> row(String day) =>
      HiveService.instance.workoutBox.get('schedule_$day') as Map;
  Future<void> trained(String day) => HiveService.instance.workoutBox.put(
      'wlog_$day', {'type': 'workout_log', 'date': day, 'workout_name': 'Push'});

  /// The founder's week; [rows] replace or add days.
  Future<void> seed(WidgetTester t, String day, String clock,
      {List<Map<String, dynamic>> rows = const [], String usual = '18:00'}) async {
    setTestClockTo(ist(day, clock));
    await t.runAsync(() async {
      await HiveService.instance.userBox.put('profile', {
        'id': 'A',
        'full_name': 'Asha Rao',
        'onboarding_completed_at': '2031-06-01T10:00:00Z',
        'preferred_workout_time': usual,
        'equipment_access': 'full_gym',
      });
      await trained(mon);
      for (final r in [
        workout(mon, 'Push', status: 'completed'),
        workout(tue, 'Pull'),
        workout(wed, 'Legs'),
        workout(thu, 'Upper'),
        workout(fri, 'Lower'),
        workout(sat, 'Arms'),
        rest(sun),
        ...rows,
      ]) {
        await put(r);
      }
    });
  }

  Future<void> pump(WidgetTester t, {double width = 390, double text = 1}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 1800);
    addTearDown(t.view.reset);
    await t.runAsync(() async {
      await t.pumpWidget(ProviderScope(
        key: UniqueKey(),
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(text)),
              child: child!),
          home: Scaffold(
            body: Consumer(builder: (context, ref, _) {
              c = ProviderScope.containerOf(context);
              return SingleChildScrollView(
                child: Column(children: [
                  WelcomeBackCard(onStart: () => starts++),
                  const MissedQuestionCard(),
                ]),
              );
            }),
          ),
        ),
      ));
      await t.pump();
      await t.pump();
    });
  }

  Future<void> tapOn(WidgetTester t, Finder what) async {
    await t.runAsync(() async {
      await t.tap(what);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      await t.pump();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await t.pump(const Duration(milliseconds: 400));
    });
  }

  Finder button(String label) => find.text(label.toUpperCase());
  Future<void> tap(WidgetTester t, String label) {
    final choice = find.text(label);
    return tapOn(t, choice.evaluate().isEmpty ? button(label) : choice);
  }

  Future<void> end(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pump(const Duration(seconds: 6));
  }

  void neither() {
    expect(card, findsNothing);
    expect(question, findsNothing);
  }

  testWidgets('the founder\'s case: what Friday shows, and START TODAY', (t) async {
    await seed(t, fri, '09:00');
    await pump(t);
    expect(find.text('Good to see you, Asha.'), findsOneWidget);
    expect(find.text('No catching up needed. Today is Lower.'), findsOneWidget);
    expect(find.text('Train today and your streak starts again.'), findsOneWidget);
    expect(button("Do Tuesday's Pull instead"), findsOneWidget);
    expect(button('What got in the way?'), findsOneWidget);
    expect(question, findsNothing);
    expect(questions.week(mon), isNull, reason: 'nothing was asked');
    await tap(t, 'Start today');
    expect(starts, 1);
    neither();
    expect(row(fri)['workout_name'], 'Lower');
    // Not trained after all: Saturday brings no second card, only the question
    // about Friday, as ever.
    setTestClockTo(ist(sat, '09:00'));
    await pump(t);
    expect(card, findsNothing);
    expect(find.text("YESTERDAY'S LOWER"), findsOneWidget);
    await end(t);
  });

  testWidgets('Do Pull instead: asked first, then the two trade places', (t) async {
    await seed(t, fri, '09:00');
    await pump(t);
    await tap(t, "Do Tuesday's Pull instead");
    expect(find.text('Do Pull today?'), findsOneWidget);
    expect(find.text('Then Lower is left out this week.'), findsOneWidget);
    await tap(t, 'Keep Lower');
    expect(find.text('Good to see you, Asha.'), findsOneWidget);
    expect(store.doneOn, isNull);
    await tap(t, "Do Tuesday's Pull instead");
    await tap(t, 'Do Pull');
    expect((row(fri)['workout_name'], row(tue)['workout_name']), ('Pull', 'Lower'));
    expect(find.text('Pull is on today.'), findsOneWidget);
    neither();
    expect(DaySwapAllowance.instance.current(mon, isPro: false).used, 0);
    // Trained: the break is over, and two more missed ones greet again.
    await t.runAsync(() async {
      await put({...row(fri).cast<String, dynamic>(), 'status': 'completed'});
      await trained(fri);
      await put(workout(nextMon, 'Push'));
      await put(workout(nextTue, 'Pull'));
    });
    setTestClockTo(ist(nextMon, '09:00'));
    await pump(t);
    expect(card, findsNothing, reason: 'only Saturday was missed');
    setTestClockTo(ist(nextTue, '09:00'));
    await pump(t);
    expect(card, findsOneWidget);
    await end(t);
  });

  testWidgets('a move that fails says so and the card stays', (t) async {
    await seed(t, fri, '09:00');
    await pump(t);
    await tap(t, "Do Tuesday's Pull instead");
    await t.runAsync(() => put(workout(tue, 'Pull', status: 'completed')));
    await tap(t, 'Do Pull');
    expect(find.text(MissedQuestionCopy.notMoved), findsOneWidget);
    expect(row(fri)['workout_name'], 'Lower');
    expect(store.doneOn, isNull);
    await end(t);
  });

  testWidgets('What got in the way?: the question about Thursday, kept over a restart', (t) async {
    await seed(t, fri, '09:00');
    await pump(t);
    await tap(t, 'What got in the way?');
    expect(card, findsNothing);
    expect(find.text("YESTERDAY'S UPPER"), findsOneWidget);
    await pump(t);
    expect(find.text(MissedQuestionCopy.question), findsOneWidget);
    await tap(t, 'No time');
    expect(find.text("It's okay, life happens, Asha. Let's get back to it today."), findsOneWidget);
    await tap(t, 'OK');
    neither();
    expect((questions.week(mon)!.missedOn, questions.week(mon)!.answer), (thu, 'no_time'));
    await end(t);
  });

  testWidgets('it takes a week that was only asked about; an answered week is not asked again', (t) async {
    await seed(t, fri, '09:00');
    await t.runAsync(() async => questions.asked(tue));
    await pump(t);
    await tap(t, 'What got in the way?');
    await tap(t, 'Too tired, or not in the mood');
    expect((questions.week(mon)!.missedOn, questions.week(mon)!.answer), (thu, 'too_tired'));
    await end(t);
  });

  testWidgets('answered earlier this week: no such button', (t) async {
    await seed(t, fri, '09:00');
    await t.runAsync(() async => questions.answer(tue, 'no_time', outcome: 'done'));
    await pump(t);
    expect(card, findsOneWidget);
    expect(button('What got in the way?'), findsNothing);
    await end(t);
  });

  testWidgets('sick, from the question: the sick days start and nothing else shows', (t) async {
    await seed(t, fri, '09:00');
    await pump(t);
    await tap(t, 'What got in the way?');
    await tap(t, 'Another reason');
    await tap(t, 'Sick or hurt');
    await tap(t, "I'm sick");
    expect(SickDaysService.instance.current(), isNotNull);
    neither();
    await end(t);
  });

  testWidgets('two taps on START TODAY in one frame start once', (t) async {
    await seed(t, fri, '09:00');
    await pump(t);
    await t.runAsync(() async {
      await t.tap(button('Start today'));
      await t.tap(button('Start today'));
      await Future<void>.delayed(const Duration(milliseconds: 60));
      await t.pump();
    });
    expect(starts, 1);
    await end(t);
  });

  testWidgets('answered elsewhere while the card stands: the button goes', (t) async {
    await seed(t, fri, '09:00');
    await pump(t);
    expect(button('What got in the way?'), findsOneWidget);
    await t.runAsync(() async {
      questions.answer(tue, 'no_time', outcome: 'done');
      await Future<void>.delayed(const Duration(milliseconds: 60));
      await t.pump();
    });
    expect(card, findsOneWidget);
    expect(button('What got in the way?'), findsNothing);
    await end(t);
  });

  testWidgets('X puts it away for this break', (t) async {
    await seed(t, fri, '09:00');
    await pump(t);
    await tapOn(t, find.byKey(const ValueKey('welcome-back-close')));
    neither();
    expect(starts, 0);
    await end(t);
  });

  testWidgets('back on the rest day: the missed one can be done at once', (t) async {
    await seed(t, sun, '09:00', rows: [workout(nextMon, 'Push')]);
    await pump(t);
    expect(find.text('No catching up needed. Today is a rest day. Next is Push tomorrow.'), findsOneWidget);
    expect(find.text('Your streak starts again with your next workout.'), findsOneWidget);
    expect(button('Start today'), findsNothing);
    await tap(t, "Do Tuesday's Pull today");
    expect((row(sun)['workout_name'], row(tue)['status']), ('Pull', 'rest'));
    neither();
    await end(t);
  });

  testWidgets('back on a Monday: today\'s workout, nothing of last week to do, last week\'s question', (t) async {
    await seed(t, nextMon, '09:00', rows: [workout(nextMon, 'Push')]);
    await pump(t);
    expect(find.text('No catching up needed. Today is Push.'), findsOneWidget);
    expect(find.textContaining('INSTEAD'), findsNothing);
    await tap(t, 'What got in the way?');
    expect(find.text("SATURDAY'S ARMS"), findsOneWidget);
    await tap(t, 'No time');
    expect(find.text("It's okay, life happens, Asha. Let's get back to it today."), findsOneWidget);
    await tap(t, 'OK');
    neither();
    expect(questions.week(mon)!.missedOn, sat);
    expect(questions.week(nextMon), isNull);
    await end(t);
  });

  testWidgets('last week\'s question answered in the morning: the evening one about today still comes', (t) async {
    await seed(t, nextMon, '09:00', rows: [workout(nextMon, 'Push')], usual: '06:30');
    await pump(t);
    await tap(t, 'What got in the way?');
    await tap(t, 'No time');
    await tap(t, 'OK');
    neither();
    setTestClockTo(ist(nextMon, '20:05'));
    await pump(t);
    expect(find.text("TODAY'S PUSH"), findsOneWidget);
    await end(t);
  });

  testWidgets('one missed: the question as before, no card', (t) async {
    await seed(t, wed, '09:00');
    await pump(t);
    expect(card, findsNothing);
    expect(find.text("YESTERDAY'S PULL"), findsOneWidget);
    await end(t);
  });

  testWidgets('a morning person at 8 PM: the question is about today', (t) async {
    await seed(t, fri, '20:05', usual: '06:30');
    await pump(t);
    expect(card, findsOneWidget);
    await tap(t, 'What got in the way?');
    expect(find.text("TODAY'S LOWER"), findsOneWidget);
    await tap(t, 'Forgot');
    expect(questions.week(mon)!.missedOn, fri);
    await end(t);
  });

  testWidgets('put away in the morning, the evening question about today still comes', (t) async {
    await seed(t, fri, '09:00', usual: '06:30');
    await pump(t);
    await tapOn(t, find.byKey(const ValueKey('welcome-back-close')));
    neither();
    setTestClockTo(ist(fri, '20:05'));
    await pump(t);
    expect(find.text("TODAY'S LOWER"), findsOneWidget);
    await end(t);
  });

  testWidgets('what comes first: today trained, unfinished, sick, no gym, switched off', (t) async {
    await seed(t, fri, '09:00');
    Future<void> hidden(String why, Future<void> Function() on, Future<void> Function() off) async {
      await t.runAsync(on);
      await pump(t);
      expect(card, findsNothing, reason: why);
      await t.runAsync(off);
      await pump(t);
      expect(card, findsOneWidget, reason: 'after: $why');
    }

    final box = HiveService.instance.workoutBox;
    await hidden('done', () => put(workout(fri, 'Lower', status: 'completed')), () => put(workout(fri, 'Lower')));
    await hidden('begun', () => box.put('exlog_${fri}_x', {'date': fri}), () => box.delete('exlog_${fri}_x'));
    await hidden('no plan', () => box.delete('schedule_$fri'), () => put(workout(fri, 'Lower')));
    await hidden('not saved', () => box.put(UnfinishedWorkoutStore.missedKey, thu),
        () => box.delete(UnfinishedWorkoutStore.missedKey));
    await hidden('switched off', () => HiveService.instance.configBox.put(WelcomeBackStore.killSwitch, true),
        () => HiveService.instance.configBox.delete(WelcomeBackStore.killSwitch));
    await hidden('no gym', () => NoGymService.instance.start(fri, 3), NoGymService.instance.gymAgain);
    await hidden('sick', () => SickDaysService.instance.add(isPro: false), SickDaysService.instance.better);
    await end(t);
  });

  testWidgets('switched off, the question is as before', (t) async {
    await seed(t, fri, '09:00');
    await t.runAsync(() => HiveService.instance.configBox.put(WelcomeBackStore.killSwitch, true));
    await pump(t);
    expect(find.text("YESTERDAY'S UPPER"), findsOneWidget);
    await end(t);
  });

  testWidgets('the first week: not before the first workout, then yes', (t) async {
    await seed(t, fri, '09:00', rows: [workout(mon, 'Push')]);
    await t.runAsync(() async {
      await HiveService.instance.workoutBox.delete('wlog_$mon');
      setTestClockTo(ist(mon, '08:00'));
      FirstWeekStore.instance.begin();
      setTestClockTo(ist(fri, '09:00'));
    });
    await pump(t);
    expect(card, findsNothing);
    expect(question, findsOneWidget, reason: 'the question is as before');
    await t.runAsync(() async {
      await trained(mon);
      await put(workout(mon, 'Push', status: 'completed'));
    });
    await pump(t);
    expect(card, findsOneWidget);
    await end(t);
  });

  testWidgets('while the card stands there is no question', (t) async {
    await seed(t, fri, '09:00');
    await pump(t);
    expect((c.read(welcomeBackProvider) != null, c.read(missedQuestionProvider)), (true, null));
    await end(t);
  });

  testWidgets('a narrow phone with large text', (t) async {
    await seed(t, fri, '09:00');
    await pump(t, width: 320, text: 2);
    expect(t.takeException(), isNull);
    await tap(t, "Do Tuesday's Pull instead");
    expect(t.takeException(), isNull);
    await end(t);
  });
}
