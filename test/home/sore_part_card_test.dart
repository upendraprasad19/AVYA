// Something hurts (first month 3d): from the missed-workout card into the profile
// and the plan, and Home's weekly question. Real widgets, services, library,
// generator and Hive. Week of Mon 9 to Sun 15 June 2031.
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/missed_question_store.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_service.dart';
import 'package:icanbefitter/core/services/no_gym/no_gym_rules.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_store.dart';
import 'package:icanbefitter/features/profile/services/plan_change.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_read_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/home/widgets/missed_question_card.dart';
import 'package:icanbefitter/features/home/widgets/sick_days_card.dart';
import 'package:icanbefitter/features/profile/services/sore_part.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import '../helpers/hive_test_setup.dart';

const mon = '2031-06-09', tue = '2031-06-10', wed = '2031-06-11', thu = '2031-06-12';
void clock(String day, String at) => setTestClockTo(DateTime.parse('${day}T$at:00+05:30'));

void main() {
  late Directory dir;

  late List<String> sent;

  setUp(() async {
    dir = await setUpHiveForTests();
    sent = [];
    SupabaseService.clientOverrideForTest = SupabaseClient('http://stub.invalid', 'k', httpClient: MockClient((r) async {
      sent.add('${r.url.pathSegments.last} ${r.body}');
      return http.Response('null', 200, headers: {'content-type': 'application/json'}, request: r);
    }));
    SyncService.pausedForSimulation = true;
    SickDaysStore.instance.debugReset();
    MissedQuestionStore.instance.debugReset();
    clock(mon, '09:00');
    final box = HiveService.instance.exerciseBox;
    for (final r in (jsonDecode(File('assets/data/exercise_library.json').readAsStringSync()) as List).cast<Map>()) {
      await box.put('${r['id'] ?? r['name']}', Map<String, dynamic>.from(r));
    }
    await HiveService.instance.userBox.put('profile', {
      'id': 'A',
      'full_name': 'Asha Rao',
      'onboarding_completed_at': '2031-05-01T10:00:00Z',
      'preferred_workout_time': '18:00',
      'primary_goal': 'build_muscle',
      'fitness_experience': 'beginner',
      'equipment_access': 'full_gym',
      'equipment_exclusions': ['cable machine'],
      'days_per_week': 3,
      'injuries': ['none'],
    });
    // Monday, Wednesday, Friday.
    await WorkoutScheduleReadService.instance.generateAndSchedule(
        goal: 'build_muscle', equipment: 'full_gym', daysPerWeek: 3, preferredDays: [0, 2, 4], startDate: DateTime(2031, 6, 9));
  });
  tearDown(() async {
    resetTestClock();
    SupabaseService.clientOverrideForTest = null;
    SyncService.pausedForSimulation = false;
    await tearDownHiveForTests(dir);
  });

  Map<String, dynamic> row(String day) =>
      Map<String, dynamic>.from(HiveService.instance.workoutBox.get('schedule_$day') as Map);
  Map<dynamic, dynamic> profile() => HiveService.instance.userBox.get('profile') as Map;
  final library = (jsonDecode(File('assets/data/exercise_library.json').readAsStringSync()) as List).cast<Map>();
  Set<String> loading(String part) => {
        for (final e in library)
          if ((e['injury_contraindications'] as List?)?.contains(part) ?? false) '${e['name']}',
      };

  /// The days whose workout loads [part].
  List<String> days(String part) => [
        for (var i = 0; i < 28; i++)
          if (row(DaySwapRules.addDays(mon, i))['exercises'] case final List list
              when list.any((e) => loading(part).contains((e as Map)['exercise_name'])))
            DaySwapRules.addDays(mon, i),
      ];

  Future<void> frames(WidgetTester t) => t.runAsync(() async {
        await t.pump();
        await Future<void>.delayed(const Duration(milliseconds: 150));
        await t.pump(const Duration(milliseconds: 400));
      });
  Future<void> pump(WidgetTester t, {double width = 390, double text = 1}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 1800);
    addTearDown(t.view.reset);
    await t.runAsync(() => t.pumpWidget(ProviderScope(
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)), child: child!),
            home: const Scaffold(
                body: SingleChildScrollView(child: Column(children: [MissedQuestionCard(), SickDaysCard()]))),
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
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
  }

  (String?, String?) answered() {
    final asked = MissedQuestionStore.instance.week(mon)!;
    return (asked.answer, asked.outcome);
  }

  Future<void> settle(WidgetTester t, bool Function() done) async {
    for (var i = 0; i < 40 && !done(); i++) {
      await frames(t);
    }
  }

  testWidgets('the knee: into the profile, out of the plan, the missed workout moves without it', (t) async {
    expect(days('knee'), contains(mon), reason: 'the missed one loads it');
    clock(tue, '09:00');
    await pump(t);
    await tap(t, 'Another reason');
    await tap(t, 'Sick or hurt');
    await tap(t, 'Something hurts');
    expect(find.text('Hamstring'), findsNothing);
    await tap(t, 'Knee');
    expect(find.textContaining('see a doctor before you train'), findsOneWidget);
    final missed = row(mon)['workout_name'];
    await tap(t, 'Yes, do it');
    await settle(t, () => answered().$2 != null);
    expect(answered(), ('hurt', 'moved'));
    expect(profile()['injuries'], ['knee']);
    expect(row(tue)['workout_name'], missed);
    expect(days('knee'), isEmpty, reason: 'the moved one too');
    expect(SickDaysStore.instance.sore, {'knee': tue});
    expect(sorePartToAsk(), isNull);
    expect(sent, contains('lock_coach_extraction_fields {"p_fields":["injuries"]}'), reason: 'the coach may not undo it');
    await end(t);
  });

  testWidgets('a plan that could not be built leaves everything as it was, and a second try works', (t) async {
    // No text where the generator needs one.
    await t.runAsync(() => HiveService.instance.userBox.put('profile', {...profile(), 'primary_goal': 5}));
    clock(tue, '09:00');
    await pump(t);
    for (final step in ['Another reason', 'Sick or hurt', 'Something hurts', 'Knee', 'Yes, do it']) {
      await tap(t, step);
    }
    expect(answered().$2, isNull);
    expect(profile()['injuries'], ['none']);
    expect(SickDaysStore.instance.sore, isEmpty);
    expect(sent.where((s) => s.startsWith('lock_coach')), isEmpty);
    SickDaysStore.instance.changeSore({'knee': '2031-06-01'});
    await t.runAsync(() => HiveService.instance.userBox.put('profile', {...profile(), 'injuries': ['knee']}));
    final providers = ProviderScope.containerOf(t.element(find.byType(MissedQuestionCard)));
    expect(await t.runAsync(() => sorePartIsFine(providers, 'knee')), isFalse);
    expect(profile()['injuries'], ['knee']);
    expect(SickDaysStore.instance.sore, {'knee': '2031-06-01'}, reason: 'asked again');
    await t.runAsync(() => HiveService.instance.userBox
        .put('profile', {...profile(), 'injuries': ['none'], 'primary_goal': 'build_muscle'}));
    SickDaysStore.instance.changeSore({});
    await tap(t, 'Yes, do it');
    await settle(t, () => answered().$2 != null);
    expect(days('knee'), isEmpty);
    await end(t);
  });

  testWidgets('somewhere else, and not now', (t) async {
    clock(tue, '09:00');
    await pump(t);
    await tap(t, 'Another reason');
    await tap(t, 'Sick or hurt');
    await tap(t, 'Something hurts');
    await tap(t, 'Somewhere else');
    for (final p in ['Hip', 'Wrist', 'Ankle', 'Elbow', 'Neck', 'Hamstring']) {
      expect(find.text(p), findsOneWidget);
    }
    await tap(t, 'Hip');
    await tap(t, 'Not now');
    expect(answered(), ('hurt', 'not_now'));
    expect(profile()['injuries'], ['none']);
    expect(SickDaysStore.instance.sore, isEmpty);
    await end(t);
  });

  testWidgets('every week: still sore asks again in a week; fine takes it out from tomorrow', (t) async {
    await t.runAsync(() => HiveService.instance.userBox.put('profile', {...profile(), 'injuries': ['shoulder', 'knee']}));
    SickDaysStore.instance.changeSore({'knee': mon});
    clock('2031-06-15', '09:00');
    expect(sorePartToAsk(), isNull, reason: 'six days');
    clock('2031-06-16', '09:00');
    await pump(t);
    expect(find.text('Is your knee still sore?'), findsOneWidget);
    await tap(t, 'Still sore');
    expect(find.byKey(const ValueKey('sore-part')), findsNothing);
    expect(SickDaysStore.instance.sore, {'knee': '2031-06-16'});
    clock('2031-06-23', '09:00');
    await end(t);
    final today = row('2031-06-23');
    await pump(t);
    await tap(t, "It's fine now");
    await settle(t, () => SickDaysStore.instance.sore.isEmpty);
    expect(profile()['injuries'], ['shoulder'], reason: 'the one of Edit Profile stays and is not asked about');
    expect(SickDaysStore.instance.sore, isEmpty);
    expect(row('2031-06-23')['exercises'], today['exercises'], reason: 'today may have begun');
    expect(find.byKey(const ValueKey('sore-part')), findsNothing);
    await end(t);
  });

  testWidgets('taken out in Edit Profile: not asked; the last one leaves none', (t) async {
    SickDaysStore.instance.changeSore({'knee': mon});
    clock('2031-06-20', '09:00');
    expect(sorePartToAsk(), isNull);
    await t.runAsync(() => HiveService.instance.userBox.put('profile', {...profile(), 'injuries': ['knee']}));
    expect(sorePartToAsk(), 'knee');
    await pump(t);
    await tap(t, "It's fine now");
    await settle(t, () => SickDaysStore.instance.sore.isEmpty);
    expect(profile()['injuries'], ['none']);
    await end(t);
  });

  testWidgets('two at once: the second sees what the first stored; switched off nothing is asked', (t) async {
    await t.runAsync(() => HiveService.instance.userBox.put('profile', {...profile(), 'injuries': ['knee']}));
    SickDaysStore.instance.changeSore({'knee': mon});
    clock(tue, '09:00');
    await pump(t);
    final providers = ProviderScope.containerOf(t.element(find.byType(MissedQuestionCard)));
    final done = await t.runAsync(() => Future.wait([
          workAroundSorePart(providers, 'shoulder', from: istMidnight(nowWall())),
          sorePartIsFine(providers, 'knee'),
        ]));
    expect(done, [true, true]);
    expect(profile()['injuries'], ['shoulder']);
    expect(SickDaysStore.instance.sore, {'shoulder': tue});
    expect(days('shoulder'), [mon], reason: 'built from Tuesday on');
    clock('2031-06-20', '09:00');
    expect(sorePartToAsk(), 'shoulder');
    await t.runAsync(() async => SickDaysStore.instance.changeSore({'shoulder': tue, 'hip': 'last week', 'neck': '20310610'}));
    expect(SickDaysStore.instance.sore, {'shoulder': tue}, reason: 'what is no day is left out');
    expect(NoGym.parse({'from': '20310610', 'until': '2031-06-12'}), isNull);
    // A change that breaks is a no, and does not stop the next one.
    final broken = await t.runAsync(() => changePlanProfile(providers, (_) => throw StateError('x'), from: nowWall()));
    expect(broken, isFalse);
    expect(await t.runAsync(() => workAroundSorePart(providers, 'knee', from: istMidnight(nowWall()))), isTrue);
    await t.runAsync(() => HiveService.instance.configBox.put(SickDaysStore.killSwitch, true));
    expect(sorePartToAsk(), isNull);
    await t.runAsync(() => HiveService.instance.configBox.delete(SickDaysStore.killSwitch));
    await end(t);
  });

  testWidgets('sick days come first, and a narrow phone with large text', (t) async {
    await t.runAsync(() => HiveService.instance.userBox.put('profile', {...profile(), 'injuries': ['lower_back']}));
    SickDaysStore.instance.changeSore({'lower_back': mon});
    clock('2031-06-16', '09:00');
    await pump(t, width: 320, text: 1.6);
    expect(find.text('Is your lower back still sore?'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.runAsync(() => SickDaysService.instance.add(isPro: false));
    await frames(t);
    expect(find.byKey(const ValueKey('sore-part')), findsNothing);
    expect(find.byKey(const ValueKey('sick-days')), findsOneWidget);
    expect(SickDaysStore.instance.sore, {'lower_back': mon}, reason: 'kept through a sick-day change');
    await end(t);
  });
}
