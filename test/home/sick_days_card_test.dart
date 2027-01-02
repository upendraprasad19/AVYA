// Sick days on Home (first month 3b): from the missed-workout card in, the card
// while they last, the week strip and Train's row. Real widgets, service and
// Hive. Week of Mon 9 to Sun 15 June 2031.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/missed_question_store.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_rules.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_service.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_store.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/home/widgets/missed_question_card.dart';
import 'package:icanbefitter/features/home/widgets/sick_days_card.dart';
import 'package:icanbefitter/features/home/widgets/weekly_calendar.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/finisher_show_context.dart';

import '../helpers/hive_test_setup.dart';

const mon = '2031-06-09', tue = '2031-06-10', wed = '2031-06-11', thu = '2031-06-12';
void clock(String day, String at) => setTestClockTo(DateTime.parse('${day}T$at:00+05:30'));

Map<String, dynamic> workout(String date, String name) => {
      'date': date,
      'type': 'workout',
      'status': 'planned',
      'workout_name': name,
      'exercises': [
        {'exercise_name': 'Row', 'sets': 3}
      ],
    };

void main() {
  late Directory dir;
  late ProviderContainer c;

  setUp(() async {
    dir = await setUpHiveForTests();
    SickDaysStore.instance.debugReset();
    MissedQuestionStore.instance.debugReset();
    await HiveService.instance.userBox.put('profile', {
      'id': 'A',
      'full_name': 'Asha Rao',
      'onboarding_completed_at': '2031-05-01T10:00:00Z',
      'preferred_workout_time': '18:00',
    });
    for (final (d, n) in [(mon, 'Push'), (tue, 'Pull'), (wed, 'Legs'), (thu, 'Upper')]) {
      await HiveService.instance.workoutBox.put('schedule_$d', workout(d, n));
    }
  });
  tearDown(() async {
    resetTestClock();
    await tearDownHiveForTests(dir);
  });

  Map<dynamic, dynamic> row(String day) => HiveService.instance.workoutBox.get('schedule_$day') as Map;

  Future<void> frames(WidgetTester t) => t.runAsync(() async {
        await t.pump();
        await Future<void>.delayed(const Duration(milliseconds: 60));
        await t.pump(const Duration(milliseconds: 400));
      });
  Future<void> pump(WidgetTester t, {double width = 390, double text = 1}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 1600);
    addTearDown(t.view.reset);
    await t.runAsync(() => t.pumpWidget(ProviderScope(
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)), child: child!),
            home: Scaffold(
              body: Consumer(builder: (context, ref, _) {
                c = ProviderScope.containerOf(context);
                return const SingleChildScrollView(
                    child: Column(children: [MissedQuestionCard(), SickDaysCard(), WeeklyCalendar()]));
              }),
            ),
          ),
        )));
    await frames(t);
  }

  Future<void> tap(WidgetTester t, String label) async {
    final choice = find.text(label);
    await t.runAsync(() => t.tap(choice.evaluate().isEmpty ? find.text(label.toUpperCase()) : choice));
    await frames(t);
  }

  Future<void> end(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  }

  testWidgets('from the question to three sick days, and back', (t) async {
    clock(tue, '09:00');
    await pump(t);
    await tap(t, 'Another reason');
    await tap(t, 'Sick or hurt');
    expect(find.textContaining('see a doctor before you train again'), findsOneWidget);
    expect(find.textContaining('Your streak is protected.'), findsOneWidget, reason: 'said before the tap');
    await tap(t, "I'm sick");
    expect(find.byKey(const ValueKey('missed-question')), findsNothing);
    expect(find.text('Until Thursday, 12 Jun'), findsOneWidget);
    final asked = MissedQuestionStore.instance.week(mon)!;
    expect((asked.answer, asked.outcome), ('sick', 'done'));
    for (final d in [tue, wed, thu]) {
      expect(isSickRestRow(Map<String, dynamic>.from(row(d))), isTrue, reason: d);
    }
    expect(row(mon)['workout_name'], 'Push', reason: 'the missed day follows its own rule');
    expect(find.text('S'), findsNWidgets(5), reason: 'three days beside the two of the weekend');
    expect(c.read(aiInsightProvider), 'Sick day. Rest and get well.');

    await tap(t, "I'm better");
    expect(find.byKey(const ValueKey('sick-days')), findsNothing);
    expect([tue, wed, thu].map((d) => row(d)['workout_name']), ['Pull', 'Legs', 'Upper']);
    expect(find.text('S'), findsNWidgets(2));
    await end(t);
  });

  testWidgets('the last day asks; three more', (t) async {
    clock(tue, '09:00');
    await t.runAsync(() => SickDaysService.instance.add(isPro: false));
    clock(thu, '09:00');
    await pump(t);
    expect(find.text('Still unwell?'), findsOneWidget);
    await tap(t, '3 more days');
    expect(find.text('Until Sunday, 15 Jun'), findsOneWidget);
    expect(find.text('Still unwell?'), findsNothing);
    await end(t);
  });

  testWidgets('protected days used up: said, and the day is marked but never red', (t) async {
    await t.runAsync(() async {
      SickDaysStore.instance.change({
        for (var i = 20; i < 27; i++) '2031-05-$i': const SickDay(isProtected: true),
      });
    });
    clock(tue, '09:00');
    await pump(t);
    await tap(t, 'Another reason');
    await tap(t, 'Sick or hurt');
    expect(find.textContaining('Your protected days are used up'), findsOneWidget);
    await tap(t, "I'm sick");
    expect(row(tue)['workout_name'], 'Pull');
    clock(wed, '09:00');
    c.invalidate(calendarWeekProvider);
    await frames(t);
    // Monday was missed and is drawn so; Tuesday was sick.
    expect(find.byIcon(Icons.remove), findsOneWidget);
    expect(find.text('S'), findsNWidgets(5));
    final day = workoutDayDataFromScheduleRow(Map<String, dynamic>.from(row(tue)),
        w: 1, finisherContext: FinisherShowContextReader.read());
    expect((day.isSick, day.isRest, day.name), (true, false, 'PULL'));
    // Trained after all.
    await t.runAsync(() => HiveService.instance.workoutBox.put('schedule_$tue', {...row(tue), 'status': 'completed'}));
    c.invalidate(calendarWeekProvider);
    await frames(t);
    expect(find.text('S'), findsNWidgets(4));
    await end(t);
  });

  testWidgets('switched off: no way in', (t) async {
    clock(tue, '09:00');
    await t.runAsync(() => HiveService.instance.configBox.put(SickDaysStore.killSwitch, true));
    await pump(t);
    await tap(t, 'Another reason');
    expect(find.text('What was it?'), findsOneWidget);
    await tap(t, 'Sick or hurt');
    expect(find.text("I'M SICK"), findsNothing);
    expect(find.text('Where?'), findsOneWidget, reason: 'what hurts can still be said');
    await end(t);
  });

  testWidgets('a narrow phone with large text', (t) async {
    clock(tue, '09:00');
    await t.runAsync(() => SickDaysService.instance.add(isPro: false));
    clock(thu, '09:00');
    await pump(t, width: 320, text: 1.6);
    expect(t.takeException(), isNull);
    await end(t);
  });

  test('Home hides the streak warning on sick days', () {
    final home = File('lib/features/home/screens/home_screen.dart').readAsStringSync();
    expect(home, contains('const SickDaysCard(),'));
    expect(home, contains('ref.watch(sickSpanProvider) != null) {\n      return const SizedBox.shrink();'));
  });
}
