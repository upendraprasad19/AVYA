// The free user's Sunday recap and this week's aim on Home (first month 5).
// Real screens, services and Hive. Week of Mon 9 to Sun 15 June 2031.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/target_history_service.dart';
import 'package:icanbefitter/core/services/weekly_aim_store.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/home/widgets/weekly_aim_card.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/screens/week_recap_screen.dart';
import 'package:icanbefitter/features/profile/services/week_recap.dart';
import 'package:icanbefitter/features/profile/services/workout_reminder_reach.dart';
import 'package:icanbefitter/features/train/providers/finish_rank_provider.dart';
import 'package:icanbefitter/features/train/providers/phase_build_running_provider.dart';
import 'package:icanbefitter/features/train/services/finish_moments.dart';

import '../helpers/hive_test_setup.dart';

const mon = '2031-06-09', tue = '2031-06-10', wed = '2031-06-11', thu = '2031-06-12', fri = '2031-06-13';
const sat = '2031-06-14', sun = '2031-06-15', next = '2031-06-16', nextWed = '2031-06-18', nextSun = '2031-06-22';

Map<String, dynamic> workout(String date, String name, {bool done = false, int week = 1}) => {
      'date': date,
      'week': week,
      'phase': 1,
      'type': 'workout',
      'status': done ? 'completed' : 'planned',
      'workout_name': name,
      'exercises': [
        {'exercise_name': 'Bench Press', 'sets': 3, 'reps': '8-10', 'rest_seconds': 90}
      ],
      if (done) 'completed_at': '${date}T18:00:00',
    };
Map<String, dynamic> rest(String date, {int week = 1}) => {
      'date': date,
      'week': week,
      'phase': 1,
      'type': 'rest',
      'status': 'rest',
      'workout_name': 'Rest Day',
      'exercises': <Map<String, dynamic>>[],
    };

class _Plan extends SubscriptionInfoNotifier {
  _Plan(this._isPro);
  final bool _isPro;
  @override
  SubscriptionInfoData build() => SubscriptionInfoData(isPro: _isPro);
}

void main() {
  late Directory dir;
  final store = WeeklyAimStore.instance;
  final hive = HiveService.instance;
  FinishRankRow? rank;

  void clock(String day, [String at = '20:05']) => setTestClockTo(DateTime.parse('${day}T$at:00+05:30'));
  Future<void> put(Map<String, dynamic> row) => hive.workoutBox.put('schedule_${row['date']}', row);
  Future<void> lift(String day, String name, List<(double?, int)> sets) => hive.workoutBox.put('exlog_${day}_$name', {
        'date': day,
        'exercise_name': name,
        'logging_type': sets.first.$1 == null ? 'bodyweight_reps' : 'weight_reps',
        'sets': [
          for (final (kg, reps) in sets) {'weight_kg': ?kg, 'reps': reps}
        ],
        'set_number': sets.length,
      });
  Future<void> eat(String day, int protein) => hive.nutritionBox.put('nlog_$day', {
        'date': day,
        'meal_type': 'lunch',
        'total_calories': 1900,
        'total_protein': protein,
        'total_carbs': 200,
        'total_fat': 60,
      });

  setUp(() async {
    dir = await setUpHiveForTests();
    SyncService.pausedForSimulation = true;
    store.debugReset();
    notificationsAllowed = () => false;
    rank = (title: 'Seaman 1st Class', have: 3, need: 7, line: '4 more streak days and you are promoted.');
    clock(sun);
    await hive.userBox.put('profile', {
      'id': 'A',
      'full_name': 'Asha Rao',
      'preferred_workout_time': '18:00',
      'onboarding_completed_at': '2031-06-09T04:00:00Z',
    });
    await hive.userBox.put(TargetHistoryService.boxKey, [
      {'from': mon, 'calories': 2000, 'protein': 140, 'carbs': 220, 'fat': 60, 'at_ms': 1}
    ]);
    for (final d in [tue, thu, sat, sun]) {
      await put(rest(d));
    }
    await put(workout(next, 'Push', week: 2));
    await put(rest('2031-06-17', week: 2));
    await put(workout(nextWed, 'Pull', week: 2));
  });
  tearDown(() async {
    notificationsAllowed = phoneAllowsNotifications;
    SyncService.pausedForSimulation = false;
    resetTestClock();
    await tearDownHiveForTests(dir);
  });

  /// Three workouts, food on five days, protein on Monday and Friday.
  Future<void> goodWeek() async {
    for (final (d, n) in [(mon, 'Push'), (wed, 'Pull'), (fri, 'Legs')]) {
      await put(workout(d, n, done: true));
    }
    await lift(mon, 'Air Squat', [(null, 12)]);
    await lift(mon, 'Bench Press', [(35, 10), (40, 8), (40, 6)]);
    await lift(wed, 'Push-ups', [(null, 45)]);
    await eat(mon, 126);
    await eat(tue, 125);
    await eat(wed, 90);
    await eat(fri, 140);
    await eat(sun, 150);
  }

  Future<void> frames(WidgetTester t, [int n = 3]) => t.runAsync(() async {
        for (var i = 0; i < n; i++) {
          await t.pump(const Duration(milliseconds: 400));
          await Future<void>.delayed(const Duration(milliseconds: 60));
        }
        await t.pump(const Duration(milliseconds: 400));
      });
  Future<void> pump(WidgetTester t, Widget page,
      {double width = 390, double text = 1, bool pro = false, bool building = false}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 1600);
    addTearDown(t.view.reset);
    final router = GoRouter(initialLocation: '/profile/recap', routes: [
      GoRoute(path: '/profile/recap', builder: (_, _) => page),
      for (final p in ['/home', '/profile'])
        GoRoute(path: p, builder: (_, _) => Scaffold(body: Text('at $p'))),
    ]);
    addTearDown(router.dispose);
    await t.runAsync(() => t.pumpWidget(ProviderScope(
          key: UniqueKey(),
          overrides: [
            subscriptionInfoProvider.overrideWith(() => _Plan(pro)),
            finishRankProvider.overrideWith((ref) => rank),
            phaseBuildRunningProvider.overrideWith((ref) => building),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)), child: child!),
          ),
        )));
    await frames(t);
  }

  Future<void> recap(WidgetTester t, {double width = 390, double text = 1, bool pro = false, bool building = false}) =>
      pump(t, const WeekRecapScreen(), width: width, text: text, pro: pro, building: building);
  Future<void> home(WidgetTester t, {bool pro = false}) =>
      pump(t, const Scaffold(body: SingleChildScrollView(child: WeeklyAimCard())), pro: pro);
  Future<void> tap(WidgetTester t, String label) async {
    await t.runAsync(() async {
      await t.ensureVisible(find.text(label));
      await t.tap(find.text(label));
    });
    await frames(t);
  }

  /// Every text on the screen, rich text included.
  String said() => [
        for (final w in find.byType(RichText).evaluate()) (w.widget as RichText).text.toPlainText()
      ].join('\n');
  Future<void> end(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
  }

  testWidgets('a good first week: the numbers, and protein as the aim', (t) async {
    await t.runAsync(goodWeek);
    await recap(t);
    final all = said();
    expect(all, contains('3 of 3. That is how it starts.'));
    for (final s in ['40 kg', 'BEST LIFT', 'Bench Press, 8 reps', '5/7', 'MEALS', '2/7', 'PROTEIN']) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
    expect(find.text('days so far'), findsNWidgets(2));
    expect(find.text('4 more streak days and you are promoted.'), findsOneWidget);
    expect(find.text('ONE THING FOR NEXT WEEK'), findsOneWidget);
    expect(find.text('Protein on 4 days'), findsOneWidget);
    expect(find.text('You are at 2 so far this week. Your daily 140 g stays the same.'), findsOneWidget,
        reason: "Sunday's own food does not count yet");
    notificationsAllowed = () => true;
    await tap(t, "I'LL AIM FOR THIS");
    expect(store.aims[next]!.toJson(), {'k': 'protein', 'g': 4});
    expect(find.text("IT'S SET"), findsOneWidget);
    expect(find.text('It sits on your Home from tomorrow. Your daily 140 g stays the same.'), findsOneWidget);
    expect(find.text('Not this week'), findsNothing);
    await tap(t, 'SEE IT ON HOME');
    expect(find.text('at /home'), findsOneWidget);
    await end(t);
  });

  testWidgets('a quiet week: no red, one workout, and the reminder only when it comes', (t) async {
    await t.runAsync(() async {
      for (final (d, n) in [(mon, 'Push'), (wed, 'Pull'), (fri, 'Legs')]) {
        await put(workout(d, n));
      }
      await eat(tue, 60);
    });
    await recap(t);
    expect(said(), contains('A quiet week. Your plan is still here.'));
    expect(find.text('3'), findsOneWidget);
    expect(find.text('still waiting'), findsOneWidget);
    expect(find.text('TO RESTART'), findsOneWidget);
    expect(find.text('Your first workout starts the count.'), findsOneWidget);
    expect(find.text('One workout, Monday'), findsOneWidget);
    expect(find.textContaining(RegExp(r"^Push at 6:00 PM, \d+ minutes?\. That's all I'm asking for\.$")), findsOneWidget);
    await tap(t, 'Not this week');
    expect(find.text('Fine. No aim this week.'), findsOneWidget);
    expect(store.aims, isEmpty);
    await recap(t);
    notificationsAllowed = () => true;
    await tap(t, "I'M IN");
    expect(find.text('SEE YOU MONDAY'), findsOneWidget);
    expect(find.text("I'll remind you at 5:30 PM. That's all I'm asking for."), findsOneWidget);
    notificationsAllowed = () => false;
    await recap(t);
    expect(find.text("It sits on your Home from tomorrow. That's all I'm asking for."), findsOneWidget);
    await end(t);
  });

  testWidgets('a workout begun and not finished is still a quiet week: no best lift', (t) async {
    await t.runAsync(() async {
      await put(workout(mon, 'Push'));
      await lift(mon, 'Bench Press', [(20, 5)]);
      await eat(tue, 60);
    });
    await recap(t);
    expect(said(), contains('A quiet week. Your plan is still here.'));
    expect(find.textContaining('Bench Press'), findsNothing);
    await end(t);
  });

  testWidgets('sick today: nothing is still open', (t) async {
    await t.runAsync(() async {
      await put(workout(mon, 'Push', done: true));
      await put({...workout(sun, 'Pull'), 'reason': 'sick'});
      await lift(mon, 'Bench Press', [(20, 5)]);
    });
    await recap(t);
    expect(said(), contains('1 of 2.'));
    expect(said(), isNot(contains('still open today')));
    await end(t);
  });

  testWidgets('body weight only, and a workout still open today', (t) async {
    await t.runAsync(() async {
      await put(workout(mon, 'Push', done: true));
      await put(workout(sun, 'Pull'));
      await lift(mon, 'Push-ups', [(null, 12), (null, 15)]);
    });
    await recap(t);
    expect(said(), contains('1 of 2. One is still open today.'));
    expect(find.text('BEST SET'), findsOneWidget);
    expect(find.text('15 reps'), findsOneWidget);
    expect(find.text('Push-ups'), findsOneWidget);
    await end(t);
  });

  testWidgets('the next Sunday opens with the result; protein is there, so the next workout is the aim', (t) async {
    await t.runAsync(() async {
      await goodWeek();
      store.take(next, const WeeklyAim(kind: AimKind.protein, goal: 4));
      await put(workout(next, 'Push', done: true, week: 2));
      await put(workout(nextWed, 'Pull', done: true, week: 2));
      await lift(fri, 'Deadlift', [(60, 5)]);
      await lift(next, 'Bench Press', [(42.5, 8)]);
      for (final d in [next, '2031-06-17', nextWed, '2031-06-19', '2031-06-20']) {
        await eat(d, 130);
      }
      await put(workout('2031-06-23', 'Legs', week: 3));
    });
    clock(nextSun);
    rank = (title: 'Seaman 1st Class', have: 6, need: 7, line: '1 more streak day and you are promoted.');
    await recap(t);
    expect(said(), contains('You said 4 days. You have 5.'));
    expect(find.text('AIM MET'), findsOneWidget);
    expect(find.text('5/4'), findsOneWidget);
    expect(find.text('42.5 kg'), findsOneWidget);
    expect(find.text("Monday's Legs"), findsOneWidget);
    expect(find.text('One more streak day, and Seaman 1st Class is yours.'), findsOneWidget);
    await tap(t, "I'LL AIM FOR THIS");
    expect(find.text('Finish Monday and Seaman 1st Class is yours.'), findsOneWidget);
    expect(store.aims['2031-06-23']!.workout, 'Legs');
    await end(t);
  });

  testWidgets('a full week that is not the first', (t) async {
    await t.runAsync(() async {
      await goodWeek();
      await lift('2031-06-04', 'Bench Press', [(30, 8)]);
    });
    await recap(t);
    expect(said(), contains('3 of 3. A full week.'));
    await end(t);
  });

  test('a workout aim: that workout on another day, or that day under another name', () {
    const aim = WeeklyAim(kind: AimKind.workout, goal: 1, day: next, workout: 'Push');
    bool met(Map<String, String> done) => aimResultOf(
        aim, (days: const [], done: done.length, planned: 3, meals: 0, protein: null, doneNames: done)).met;
    expect([met({nextWed: 'Push'}), met({next: 'Full Body A'}), met({nextWed: 'Pull'})], [true, true, false]);
    final long = 'a' * 100;
    final cut = WeeklyAim(kind: AimKind.workout, goal: 1, day: next, workout: WeeklyAimStore.shortName(long));
    expect(aimResultOf(cut, (days: const [], done: 1, planned: 3, meals: 0, protein: null, doneNames: {nextWed: long})).met, isTrue);
  });

  testWidgets('not met: said without red, and a smaller aim', (t) async {
    await t.runAsync(() async {
      await goodWeek();
      store.take(next, const WeeklyAim(kind: AimKind.protein, goal: 4));
      await put(workout(next, 'Push', done: true, week: 2));
      await eat(next, 140);
      await eat(nextSun, 140);
    });
    clock(nextSun);
    await recap(t);
    expect(said(), contains('You said 4 days. You have 1 so far.'));
    expect(find.text('LAST AIM'), findsOneWidget);
    expect(find.text('Protein on 2 days'), findsOneWidget);
    clock('2031-06-23', '09:00');
    await recap(t);
    expect(said(), contains('You said 4 days. You have 2.'), reason: 'settled on Monday');
    expect(find.text('ONE THING FOR THIS WEEK'), findsOneWidget);
    expect(find.text('Protein on 3 days'), findsOneWidget);
    expect(find.text('You had 2 last week. Your daily 140 g stays the same.'), findsOneWidget);
    expect(find.text('days'), findsNWidgets(2));
    clock('2031-06-24', '09:00');
    await recap(t);
    expect(said(), contains('You said 4 days. You have 2.'));
    expect(find.text('ONE THING FOR THIS WEEK'), findsNothing, reason: 'the week has begun');
    await end(t);
  });

  testWidgets('PRO, switched off, or not here that week: no numbers', (t) async {
    await t.runAsync(goodWeek);
    await recap(t, pro: true);
    expect(find.text('Your week is in Reports'), findsOneWidget);
    await t.runAsync(() => hive.configBox.put(WeeklyAimStore.killSwitch, true));
    await recap(t);
    expect(find.text('Your week is in Reports'), findsOneWidget);
    await t.runAsync(() => hive.configBox.delete(WeeklyAimStore.killSwitch));
    clock(wed);
    for (var i = 2; i < 9; i++) {
      await t.runAsync(() => put({...rest('2031-06-0$i'), 'reason': 'pre_onboarding'}));
    }
    await recap(t);
    expect(find.text('Your first recap comes on Sunday'), findsOneWidget, reason: 'joined this week');
    await end(t);
  });

  testWidgets('a day before joining is spoken so, not as rest', (t) async {
    await t.runAsync(goodWeek);
    final tue = DateTime.parse(mon).add(const Duration(days: 1)).toIso8601String().substring(0, 10);
    await t.runAsync(() => put({...rest(tue), 'reason': 'pre_onboarding'}));
    await recap(t);
    expect(find.bySemanticsLabel(RegExp('joined later')), findsOneWidget);
    await end(t);
  });

  testWidgets('a phase being built: no aim is asked', (t) async {
    await t.runAsync(goodWeek);
    await recap(t, building: true);
    expect(find.text('5/7'), findsOneWidget);
    expect(find.text('ONE THING FOR NEXT WEEK'), findsNothing);
    await end(t);
  });

  testWidgets('Home: the grams that make the day, and nothing for others', (t) async {
    await t.runAsync(() async {
      store.take(next, const WeeklyAim(kind: AimKind.protein, goal: 4));
      await eat(next, 130);
      await eat('2031-06-17', 130);
      await eat(nextWed, 68);
    });
    await home(t);
    expect(find.text("THIS WEEK'S AIM"), findsNothing, reason: 'it starts on Monday');
    clock(nextWed, '14:00');
    await home(t);
    expect(find.text('Protein on 4 days'), findsOneWidget);
    expect(find.text('2/4'), findsOneWidget);
    expect(find.text('58 g more today makes it 3.'), findsOneWidget);
    await t.runAsync(() => eat(nextWed, 126));
    await home(t);
    expect(find.text('2/4'), findsOneWidget);
    expect(find.text('Today is there. It counts once the day is over.'), findsOneWidget);
    await home(t, pro: true);
    expect(find.text("THIS WEEK'S AIM"), findsNothing);
    await end(t);
  });

  testWidgets('Home: a workout aim follows the workout', (t) async {
    await t.runAsync(() async =>
        store.take(next, const WeeklyAim(kind: AimKind.workout, goal: 1, day: next, workout: 'Push')));
    clock(next, '09:00');
    await home(t);
    expect(find.text("Monday's Push"), findsOneWidget);
    expect(find.text('Push is today.'), findsOneWidget);
    await t.runAsync(() async {
      await put(rest(next, week: 2));
      await put(workout('2031-06-17', 'Push', week: 2));
    });
    await home(t);
    expect(find.text('Push is tomorrow.'), findsOneWidget);
    await t.runAsync(() => put(workout('2031-06-17', 'Push', done: true, week: 2)));
    clock('2031-06-17');
    await home(t);
    expect(find.text('1/1'), findsOneWidget, reason: 'done on another day');
    expect(find.text('Done. Well kept.'), findsOneWidget);
    await end(t);
  });

  testWidgets('a sick day that keeps its workout is not offered, nor named', (t) async {
    await t.runAsync(() async {
      await put({...workout(next, 'Push', week: 2), 'reason': 'sick'});
      await eat(tue, 60);
    });
    await recap(t);
    expect(find.text('One workout, Wednesday'), findsOneWidget);
    await t.runAsync(() async =>
        store.take(next, const WeeklyAim(kind: AimKind.workout, goal: 1, day: nextWed, workout: 'Pull')));
    clock(next, '09:00');
    await home(t);
    expect(find.textContaining('Push is'), findsNothing);
    expect(find.text('Pull is on Wednesday.'), findsOneWidget);
    await end(t);
  });

  testWidgets('a narrow phone with large text', (t) async {
    await t.runAsync(goodWeek);
    await recap(t, width: 320, text: 1.6);
    expect(t.takeException(), isNull);
    await t.runAsync(() async => store.take(mon, const WeeklyAim(kind: AimKind.protein, goal: 4)));
    await recap(t, width: 320, text: 1.6);
    expect(t.takeException(), isNull);
    await end(t);
  });
}
