// AS6e-1c (plan docs/plans/athlete-state-as6e1b-review-app.md): from the rows a
// user has on the phone to what the server is asked, over the real
// `callFunction` and HTTP, and what the app makes of the answer.
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/health_write_service.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_history_provider.dart';
import 'package:icanbefitter/features/profile/providers/captains_log_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/providers/progress_review_inputs_provider.dart';
import 'package:icanbefitter/features/profile/providers/progress_review_provider.dart';
import 'package:icanbefitter/features/profile/services/captains_log.dart';
import 'package:icanbefitter/features/profile/services/profile_target_recompute.dart';
import 'package:icanbefitter/features/profile/services/progress_review_answer.dart';
import 'package:icanbefitter/features/profile/services/progress_review_findings.dart';
import 'package:icanbefitter/features/profile/services/progress_review_view.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import '../helpers/captains_log_fixture.dart' show kTargets, mealRow;
import '../helpers/hive_test_setup.dart';

const _other = '7a1b2c3d-1111-2222-3333-444444444444';

class _Week extends CalendarWeekNotifier {
  @override
  List<CalendarDayData> build() => <CalendarDayData>[];
}

/// An answer that is not one of the function's.
class _Raw {
  const _Raw(this.body, this.type);
  final String body;
  final ContentType type;
}

class _Token extends Notifier<String> {
  @override
  String build() => kTestUserId;
  void set(String t) => state = t;
}

Map<String, dynamic> _review({String? period, bool reduced = false}) => {
      'contract_version': 1,
      'reduced': reduced,
      'findings': [
        {'id': 'f1', 'code': 'training_days', 'kind': 'win', 'values': {'days': [1]}},
      ],
      'wins': [
        {'finding_id': 'f1', 'text': 'Your usual training days: {{days}}.'},
      ],
      'watchouts': <Object>[],
      'notes': <Object>[],
      'next_four_weeks': <Object>[],
      'period_key': ?period,
      if (period != null) 'created_at': '2027-01-04T06:30:00.000Z',
    };

Map<String, dynamic> _state(String tier, {bool done = false, String? stored}) =>
    {
      'status': 'state',
      'reduced': false,
      'period': tier == 'pro' ? 'pro_2027-01' : 'free_lifetime',
      'done': done,
      'review': stored == null ? null : _review(period: stored),
    };

final _written = {
  'status': 'ready', 'stored': true, 'review': _review(period: 'free_lifetime'), //
};

void main() {
  late Directory tmp;
  late HttpServer server;
  late ProviderContainer c;
  final token = NotifierProvider<_Token, String>(_Token.new);
  // What the server was asked, and what it answers next (the last one stays).
  final asked = <Map<String, dynamic>>[];
  final answers = <Object>[];
  Completer<void>? hold;
  var restored = true;
  final events = <String>[];
  final reports = <String>[];

  String key(int day) => dayKeyOf(DateTime.utc(2027, 1, 4 + day));

  Future<void> setProfile([Map<String, dynamic> more = const {}]) {
    final p = {
      'current_weight_kg': 80.0,
      'height_cm': 175.0,
      'date_of_birth': '2000-06-01',
      'gender': 'male',
      'primary_goal': 'lose_fat',
      'target_weight_kg': 74.0,
      'lifestyle_activity': 'desk_job',
      'days_per_week': 4,
      'pace_preference': 'balanced',
      ...more,
    };
    return HiveService.instance.userBox.put(
        'profile', {...p, ...?recomputeDerivedTargets(p, now: nowWall())});
  }

  /// Four weeks: two meals a day, a weigh-in a day losing 0.4 kg a week, and
  /// eight weeks of training on Mondays and Thursdays.
  Future<void> live() async {
    await HiveService.instance.nutritionBox.putAll({
      for (var d = -28; d < 0; d++) ...{
        'nlog_l_$d': mealRow(key(d), 'lunch', ['Rice'], kcal: 900, protein: 50),
        'nlog_d_$d': mealRow(key(d), 'dinner', ['Roti'], kcal: 900, protein: 50),
      },
    });
    await HiveService.instance.healthBox.putAll({
      for (var d = -27; d < 0; d++)
        'weight_${key(d)}': {
          'type': 'weight_log', 'date': key(d), 'weight_kg': 80 - (d + 27) * .057, //
        },
    });
    await HiveService.instance.workoutBox.putAll({
      for (var w = 1; w <= 8; w++)
        for (final d in [-7 * w, -7 * w + 3])
          'wlog_$d': {
            'type': 'workout_log',
            'date': key(d),
            'completed_at': '${key(d)}T19:10:00+05:30',
          },
    });
  }

  Future<void> signIn(String uid) async {
    final client =
        SupabaseClient('http://127.0.0.1:${server.port}', 'stub-anon-key');
    await client.auth.setInitialSession(jsonEncode({
      'access_token': 'token-of-$uid',
      'token_type': 'bearer',
      'expires_in': 3600,
      'expires_at': DateTime.now()
              .add(const Duration(hours: 1))
              .millisecondsSinceEpoch ~/
          1000,
      'refresh_token': 'stub-refresh-token',
      'user': {
        'id': uid,
        'aud': 'authenticated',
        'app_metadata': <String, dynamic>{},
        'user_metadata': <String, dynamic>{},
        'created_at': '2026-01-01T00:00:00Z',
      },
    }));
    SupabaseService.clientOverrideForTest = client;
  }

  setUp(() async {
    tmp = await setUpHiveForTests();
    HttpOverrides.global = null;
    asked.clear();
    answers.clear();
    events.clear();
    reports.clear();
    hold = null;
    restored = true;
    ErrorTelemetry.debugOnLogEventForTests =
        (op, {message}) => events.add('$op:$message');
    ErrorTelemetry.debugOnRecordNonFatalForTests =
        (e, st, {required reason, extra}) => reports.add('$reason $e');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final body = await utf8.decoder.bind(req).join();
      if (!req.uri.path.endsWith('/functions/v1/progress-review')) {
        req.response.statusCode = 404;
        return req.response.close();
      }
      asked.add(jsonDecode(body) as Map<String, dynamic>);
      final answer = answers.length > 1 ? answers.removeAt(0) : answers.single;
      await hold?.future;
      if (answer is _Raw) {
        req.response.headers.contentType = answer.type;
        req.response.write(answer.body);
        return req.response.close();
      }
      final (status, data) = answer is (int, Object) ? answer : (200, answer);
      req.response.statusCode = status;
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode(data));
      return req.response.close();
    });
    await signIn(kTestUserId);
    SyncService.pausedForSimulation = true;
    HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
    SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
    setTestClockTo(DateTime.utc(2027, 1, 4, 6, 30)); // a Monday, noon IST
    await HiveService.instance.userBox.put('target_history', kTargets);
    await setProfile();
    await live();
    c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWith((ref) => ref.watch(token)),
      calendarWeekProvider.overrideWith(_Week.new),
    ]);
  });

  tearDown(() async {
    c.dispose();
    debugFailCaptainsLogKind = null;
    debugResetCaptainsLogReports();
    ErrorTelemetry.debugOnLogEventForTests = null;
    ErrorTelemetry.debugOnRecordNonFatalForTests = null;
    SupabaseService.clientOverrideForTest = null;
    if (hold?.isCompleted == false) hold!.complete();
    await server.close(force: true);
    SyncService.pausedForSimulation = false;
    SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
    HiveUserSession.debugCurrentUidResolverForTests = null;
    resetTestClock();
    await tearDownHiveForTests(tmp);
  });

  /// The facts as they are now. The restore of whoever is signed in is done,
  /// unless [restored] is false: a change of account takes the marker away.
  ReviewInputs inputs() {
    SyncService.instance.debugSetRestoreSettledUserIdForTest(
        restored ? HiveUserSession.currentOwnerFullId : null);
    c
      ..invalidate(progressReviewInputsProvider)
      ..invalidate(userProfileProvider)
      ..invalidate(weightHistoryProvider)
      ..invalidate(nutritionHistoryProvider);
    return c.read(progressReviewInputsProvider);
  }

  ReviewView view() => reviewViewOf(inputs(), c.read(progressReviewProvider));
  Future<void> open() =>
      c.read(progressReviewProvider.notifier).open(inputs());
  Future<bool> ask({bool yes = false, String owner = kTestUserId, String? parts}) =>
      c.read(progressReviewProvider.notifier).ask(inputs(),
          yes: yes ? (owner: owner, parts: parts ?? readyPartsOf(view())) : null);
  List<Object?> asks() => [for (final a in asked) a['ask']];
  List<Object?> codes(Map<String, dynamic> request) =>
      [for (final f in request['findings'] as List) (f as Map)['code']];

  group('the facts', () {
    test('four weeks of rows: what the server is asked', () async {
      final read = inputs() as ReviewInputsRead;
      expect(read.flags, isEmpty);
      expect((read.profileGap, read.partFailed), (false, false));
      expect(read.material.parts, {
        ReviewPart.goal, ReviewPart.trainingDays, ReviewPart.foodLog, //
        ReviewPart.protein,
      });
      answers.add(_state('free'));
      await open();
      answers[0] = _written;
      expect(await ask(yes: true), isTrue);
      final request = asked.last;
      expect(request.keys, {
        'contract_version', 'ask', 'for_user', 'findings', 'safety_flags', //
        'sections',
      });
      expect(asked.first.keys, isNot(contains('sections')),
          reason: 'where the user stands is asked without them');
      expect(request['for_user'], kTestUserId);
      expect(request['safety_flags'], isEmpty);
      expect(codes(request), [
        'goal_on_track', 'training_days', 'logging_good', 'protein_short', //
        'weight_down',
      ]);
      expect((request['findings'] as List)[1], {
        'code': 'training_days',
        'values': {'days': [1, 4]},
      });
    });

    test('nothing before the logs are back: nothing is worked out or asked',
        () async {
      restored = false;
      expect(inputs(), isA<ReviewInputsWaiting>());
      expect(c.exists(captainsLogProvider), isFalse);
      answers.add(_state('free'));
      await open();
      expect(await ask(yes: true), isFalse);
      expect(asked, isEmpty);
    });

    test('a gap in the profile', () async {
      for (final (more, gap) in <(Map<String, dynamic>, bool)>[
        ({'date_of_birth': null}, true),
        ({'height_cm': null}, true),
        ({'current_weight_kg': null}, false), // there are weigh-ins
        ({'date_of_birth': '2012-01-01'}, false),
      ]) {
        await setProfile(more);
        final read = inputs() as ReviewInputsRead;
        expect(read.profileGap, gap, reason: '$more');
        expect(read.flags.isEmpty, more.containsKey('current_weight_kg'));
      }
      await HiveService.instance.healthBox.clear();
      await setProfile({'current_weight_kg': null});
      expect((inputs() as ReviewInputsRead).profileGap, isTrue);
    });

    test('an entry a review looks at that fails takes the button; one it does '
        'not look at does not', () async {
      answers.add(_state('pro'));
      await open();
      expect(view().canAsk, isTrue);
      for (final kind in CaptainsLogKind.values) {
        debugFailCaptainsLogKind = kind;
        expect(
            view().canAsk,
            !const [
              CaptainsLogKind.trainingDays, CaptainsLogKind.liftProgress, //
              CaptainsLogKind.usualSleep, CaptainsLogKind.usualSteps,
            ].contains(kind),
            reason: kind.name);
      }
    });

    test('facts that cannot be read: failed, and reported', () {
      final broken = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWith((ref) => ref.watch(token)),
        calendarWeekProvider.overrideWith(_Week.new),
        nutritionHistoryProvider
            .overrideWith((ref) => throw StateError('born 2000-06-01')),
      ]);
      addTearDown(broken.dispose);
      expect(broken.read(progressReviewInputsProvider),
          isA<ReviewInputsFailed>());
      expect(
          reports.where((r) => r.startsWith('progress_review_inputs')).single,
          isNot(contains('2000-06-01')));
    });
  });

  group('the six sections', () {
    DateTime at(int day) => DateTime.utc(2027, 1, 4 + day, 6, 30);
    Map<String, Object?> sent() => {
          for (final l in asked.last['sections'] as List)
            if (l case {'code': final String code, 'values': final Object v})
              switch (code) {
                'body_tape' => '$code ${(v as Map)['site']}',
                'strength_lift' => '$code ${(v as Map)['lift']}',
                _ => code,
              }: v,
        };

    /// Mondays and Thursdays of eight weeks with a plan; the last three
    /// Thursdays were left out. Every row but the plan's goes through its writer.
    Future<void> train() async {
      final hive = HiveService.instance;
      await hive.exerciseBox.putAll({
        'E001': {
          'id': 'E001', 'name': 'Barbell Bench Press', //
          'primary_muscles': ['Chest'], 'exercise_type': ['compound'],
          'logging_type': 'weight_reps',
        },
        'E051': {
          'id': 'E051', 'name': 'Standing Calf Raise', //
          'primary_muscles': ['Calves (Gastrocnemius)'],
          'exercise_type': ['isolation'], 'logging_type': 'weight_reps',
        },
      });
      for (var w = 1; w <= 8; w++) {
        for (final d in [-7 * w, -7 * w + 3]) {
          final left = d == -4 || d == -11 || d == -18;
          await hive.workoutBox.put('schedule_${key(d)}', {
            'date': key(d),
            'type': 'workout',
            'status': left ? 'planned' : 'completed',
            'exercises': [
              {'exercise_id': 'E001', 'exercise_name': 'Barbell Bench Press', 'sets': 4},
              {'exercise_id': 'E051', 'exercise_name': 'Standing Calf Raise', 'sets': 3},
            ],
          });
          if (left) {
            await hive.workoutBox.delete('wlog_$d');
            continue;
          }
          for (final (name, id, sets, kg) in [
            ('barbell bench press', 'E001', 4, w > 3 ? 60.0 : 65.0),
            ('Standing Calf Raise', 'E051', 1, 40.0),
            if (w == 2) ('My Own Move', null, 2, 10.0),
          ]) {
            final r = await WorkoutWriteService.instance.logExercise(
                date: at(d),
                exerciseName: name,
                exerciseId: id,
                sets: [
                  for (var i = 0; i < sets; i++)
                    ExerciseSet(
                        weightKg: kg,
                        reps: 8,
                        loggedAtMs: at(d).millisecondsSinceEpoch + i * 90000),
                ],
                source: WriteSource.activeWorkout);
            expect(r.success, isTrue);
          }
        }
      }
      for (final (day, waist) in [(-200, 95.0), (-3, 90.5)]) {
        final r = await HealthWriteService.instance.logMeasurements(
            date: at(day), sites: {'waist': waist}, source: WriteSource.manual);
        expect(r.success, isTrue);
      }
      await hive.userBox.put('progress_photo_index', [
        for (final (i, day) in const [(2, '2026-12-30'), (1, '2026-07-01')])
          {
            'id': '$i$i$i$i$i$i$i$i-1111-4111-8111-111111111111',
            'storage_path': '$kTestUserId/$day.jpg',
            'body_area': 'front',
            'taken_at': '${day}T06:30:00Z',
          },
      ]);
    }

    Future<void> write() async {
      answers.add(_state('free'));
      await open();
      answers[0] = _written;
      expect(await ask(yes: true), isTrue);
    }

    test('from the rows on the phone to what the server is asked', () async {
      await train();
      await write();
      expect(sent(), {
        'train_done': {'done': 13, 'planned': 16, 'weeks': 8},
        'train_best_week': {'monday': '2026-12-07', 'done': 2, 'planned': 2},
        'strength_lift Standing Calf Raise': isNotNull,
        'strength_lift Barbell Bench Press': {
          'lift': 'Barbell Bench Press',
          'from': {'kg': 60, 'reps': 8},
          'to': {'kg': 65, 'reps': 8},
          'record': 65,
          'record_day': '2026-12-14',
        },
        'muscle_sets': {
          'groups': [
            {'group': 'Chest', 'done': 5, 'planned': 8},
            {'group': 'Calves', 'done': 1, 'planned': 6},
          ],
        },
        'muscle_behind': {'group': 'Calves', 'done': 1, 'planned': 6},
        'muscle_unknown': {'sets': 2},
        'body_weight': {
          'from_kg': 80, 'from_day': '2026-12-08', //
          'to_kg': 78.52, 'to_day': '2027-01-03',
        },
        'body_tape waist': {
          'site': 'waist', 'from_cm': 95, 'from_day': '2026-06-18', //
          'to_cm': 90.5, 'to_day': '2027-01-01',
        },
        'body_photos': {
          'then_id': '11111111-1111-4111-8111-111111111111',
          'then_day': '2026-07-01',
          'now_id': '22222222-1111-4111-8111-111111111111',
          'now_day': '2026-12-30',
        },
        'food_kcal': {'kcal': 1800, 'full_days': 28, 'target_kcal': 2000},
        'food_protein': {'grams': 100, 'target_grams': 120},
        'food_weekend': {'weekday_kcal': 1800, 'weekend_kcal': 1800},
      });
    });

    test('a flag of the phone: nothing of the body and of food leaves it',
        () async {
      await train();
      await setProfile({'date_of_birth': '2012-01-01'});
      answers.add({
        'status': 'ready', 'stored': false, 'review': _review(reduced: true), //
      });
      expect(await ask(), isTrue);
      expect(sent().keys, {
        'train_done', 'train_best_week', //
        'strength_lift Standing Calf Raise', 'muscle_sets',
        'strength_lift Barbell Bench Press',
        'muscle_behind', 'muscle_unknown',
      });
    });

    test('the plan rows of a restored phone hold no exercises: no muscle line',
        () async {
      await train();
      final box = HiveService.instance.workoutBox;
      for (final day in [key(-7), key(-14)]) {
        final row = Map.of(box.get('schedule_$day') as Map)..remove('exercises');
        await box.put('schedule_$day', row);
      }
      await write();
      expect(sent().keys.where((k) => k.startsWith('muscle')), isEmpty);
      expect(sent()['train_done'], {'done': 13, 'planned': 16, 'weeks': 8});
    });

    test('a server from before them: asked once more without, and the review '
        'is there', () async {
      answers.add(_state('free'));
      await open();
      answers
        ..clear()
        ..addAll([
          (400, {'error': 'bad_request', 'request_id': 'x'}),
          _written,
        ]);
      expect(await ask(yes: true), isTrue);
      expect(asks(), ['status', 'free_review', 'free_review']);
      expect([for (final a in asked.skip(1)) a.containsKey('sections')],
          [true, false]);
      expect({...asked[1]}..remove('sections'), asked[2]);
      expect(view().stage, ReviewStage.done);
    });

    test('any other refusal, or an answer that was lost: sent once', () async {
      for (final answer in <Object>[
        (400, {'error': 'bad_finding'}),
        (409, {'error': 'other_user'}),
        (500, {'error': 'internal_error'}),
        (503, {'error': 'try_later'}),
      ]) {
        asked.clear();
        answers
          ..clear()
          ..add(_state('free'));
        await open();
        answers[0] = answer;
        await ask(yes: true);
        expect(asks(), ['status', 'free_review'], reason: '$answer');
      }
    });
  });

  group('the free user', () {
    test('is not asked for the one review without a yes', () async {
      answers.add(_state('free'));
      expect(view().stage, ReviewStage.checking);
      expect(await ask(yes: true), isFalse, reason: 'the server has not answered');
      await open();
      expect((view().stage, view().canAsk, view().asksFirst),
          (ReviewStage.parts, true, true));
      expect(await ask(), isFalse);
      expect(asks(), ['status']);
      answers[0] = _written;
      expect(await ask(yes: true), isTrue);
      expect(asks(), ['status', 'free_review']);
      expect((view().stage, view().canAsk), (ReviewStage.done, false));
      expect(view().review!.periodKey, 'free_lifetime');
      expect(events.where((e) => e.startsWith('progress_review_')),
          ['progress_review_asked:ready']);
      expect(await ask(yes: true), isFalse);
      expect(asked, hasLength(2));
    });

    test('whose PRO ended while the screen was open: the sheet, then the yes',
        () async {
      answers.add(_state('pro', stored: 'pro_2026-11'));
      await open();
      expect((view().stage, view().asksFirst), (ReviewStage.older, false));
      answers[0] = {'status': 'confirm_free'};
      expect(await ask(), isTrue);
      expect((view().stage, view().canAsk, view().asksFirst),
          (ReviewStage.older, true, true));
      expect(view().review!.periodKey, 'pro_2026-11');
      expect(asks(), ['status', 'review']);
    });
  });

  test('the yes counts for the account and the very parts of the sheet',
      () async {
    answers.add(_state('free'));
    await open();
    expect(await ask(yes: true, owner: _other), isFalse);
    final names = readyPartsOf(view()).split(' ');
    expect(names, hasLength(view().ready.length));
    for (final other in [
      names.skip(1).join(' '),
      // As many, but not the same.
      [...names.skip(1), 'another'].join(' '),
    ]) {
      expect(await ask(yes: true, parts: other), isFalse, reason: other);
    }
    expect(asks(), ['status']);
  });

  test('a PRO user: no sheet, two taps are one request', () async {
    answers.add(_state('pro'));
    await open();
    hold = Completer();
    answers[0] = {
      'status': 'ready', 'stored': true, 'review': _review(period: 'pro_2027-01'), //
    };
    final first = ask();
    expect((view().stage, view().busy), (ReviewStage.parts, true),
        reason: 'what the review is written from stays on the screen');
    expect(await ask(), isFalse);
    await open(); // the screen was closed and opened
    hold!.complete();
    expect(await first, isTrue);
    expect(asks(), ['status', 'review']);
    expect((view().stage, view().busy), (ReviewStage.done, false));
    expect(c.read(progressReviewProvider).standing!.pro, isTrue);
  });

  group('a flagged user', () {
    test('by the phone: the server is not asked where they stand, and gets no '
        'goal, weight or food', () async {
      await setProfile({'date_of_birth': '2012-01-01'});
      await open();
      expect(asked, isEmpty);
      expect((view().stage, view().canAsk, view().asksFirst),
          (ReviewStage.parts, true, false));
      answers.add({
        'status': 'ready', 'stored': false, 'review': _review(reduced: true), //
      });
      expect(await ask(), isTrue);
      expect(asked.single['ask'], 'review');
      expect(asked.single['safety_flags'], ['minor']);
      expect(codes(asked.single), ['training_days']);
      expect((view().stage, view().review!.reduced), (ReviewStage.passing, true));
      expect(events.last, 'progress_review_asked:ready',
          reason: 'that somebody is flagged is written nowhere');
      await open();
      expect(view().stage, ReviewStage.passing, reason: 'opened again');
    });

    test('by the server alone: the same, and it is not kept as a flag of the '
        'phone', () async {
      answers.add({'status': 'state', 'reduced': true});
      await open();
      expect((view().stage, view().reduced), (ReviewStage.parts, true));
      answers[0] = {'status': 'insufficient_data', 'reduced': true};
      expect(await ask(), isTrue);
      expect(codes(asked.last), hasLength(5),
          reason: 'its flag can be gone by now; it reduces a review itself');
      expect(asked.last['safety_flags'], isEmpty);
      expect(view().reduced, isTrue);
      expect(events.last, 'progress_review_asked:refused');
      expect((view().stage, view().problem),
          (ReviewStage.problem, ReviewProblem.refused));
      answers[0] = _state('free');
      await open();
      expect((view().stage, view().reduced), (ReviewStage.parts, false));
    });

    test('whom the server no longer flags: no sheet from what a reduced review '
        'holds; where they stand is asked again, then all of it is sent',
        () async {
      answers.add({'status': 'state', 'reduced': true});
      await open();
      answers[0] = {'status': 'confirm_free'};
      expect(await ask(), isTrue);
      expect((view().stage, view().canAsk), (ReviewStage.checking, false));
      answers[0] = _state('free');
      await open();
      answers[0] = _written;
      expect(await ask(yes: true), isTrue);
      expect(asks(), ['status', 'review', 'status', 'free_review']);
      expect(codes(asked.last), hasLength(5));
    });

    test('whom the server flags from the tap on: their review is shown as a '
        'reduced one', () async {
      answers.add(_state('free'));
      await open();
      answers[0] = {
        'status': 'ready', 'stored': false, 'review': _review(reduced: true), //
      };
      await ask(yes: true);
      expect((view().stage, view().reduced, view().review?.reduced),
          (ReviewStage.passing, true, true));
    });

    test('who becomes one before the tap: the request says so', () async {
      answers.add(_state('pro'));
      await open();
      await setProfile({'date_of_birth': '2012-01-01'});
      expect(await ask(), isTrue);
      expect(asked.last['safety_flags'], ['minor']);
      expect(codes(asked.last), ['training_days']);
    });

    test('who becomes one while a request runs: its answer is not shown',
        () async {
      answers.add(_state('free'));
      await open();
      hold = Completer();
      answers[0] = _written;
      final running = ask(yes: true);
      await setProfile({'date_of_birth': '2012-01-01'});
      expect(view().reduced, isTrue);
      hold!.complete();
      await running;
      expect((view().stage, view().review), (ReviewStage.parts, null));
      expect(view().asksFirst, isFalse);
    });
  });

  test('a review that was not saved is shown, and can be asked for again',
      () async {
    answers.add(_state('free'));
    await open();
    answers[0] = {'status': 'ready', 'stored': false, 'review': _review()};
    await ask(yes: true);
    expect((view().stage, view().canAsk, view().asksFirst),
        (ReviewStage.passing, true, true));
    answers[0] = _state('free');
    await open();
    expect(view().stage, ReviewStage.passing);
    answers[0] = _state('free', done: true, stored: 'free_lifetime');
    await open();
    expect(view().stage, ReviewStage.done, reason: 'written on another phone');
  });

  group('the way there', () {
    test('a gateway error: one send; TRY AGAIN finds a review that was written '
        'all the same', () async {
      answers.add(_state('free'));
      await open();
      for (final status in [502, 503, 504, 500]) {
        answers[0] = (status, {'message': 'bad gateway'});
        asked.clear();
        expect(await ask(yes: true), isTrue, reason: '$status');
        expect(asked, hasLength(1), reason: '$status');
        expect((view().stage, view().problem, view().canAsk),
            (ReviewStage.problem, ReviewProblem.unreachable, false));
        expect(await ask(yes: true), isFalse);
        answers[0] = _state('free');
        await open();
      }
      expect(reports, hasLength(4));
      expect(reports.first, startsWith('progress_review_send '));
      answers[0] = _state('free', done: true, stored: 'free_lifetime');
      await open();
      expect(view().stage, ReviewStage.done);
    });

    test('the review of a PRO user is sent once too', () async {
      answers.add(_state('pro'));
      await open();
      answers[0] = (502, {'message': 'bad gateway'});
      asked.clear();
      expect(await ask(), isTrue);
      expect(asks(), ['review']);
      expect(reports.single, startsWith('progress_review_send '));
    });

    test('the question where the user stands is sent again, but not when the '
        'function itself said later', () async {
      answers
        ..add((502, {'message': 'bad gateway'}))
        ..add(_state('free'));
      await open();
      expect(asked, hasLength(2));
      expect(view().stage, ReviewStage.parts);
      asked.clear();
      answers[0] = (503, {'error': 'try_later', 'request_id': 'x'});
      await open();
      expect(asked, hasLength(1), reason: 'the database is slow');
      expect(view().problem, ReviewProblem.unreachable);
    });

    test('what was shown is gone while it is asked again: the server may show '
        'less now', () async {
      answers.add(_state('pro', stored: 'pro_2026-11'));
      await open();
      expect(view().stage, ReviewStage.older);
      hold = Completer();
      final running = open();
      expect((view().stage, view().review, view().canAsk),
          (ReviewStage.checking, null, false));
      hold!.complete();
      await running;
      expect(view().stage, ReviewStage.older);
      // The question is lost: the problem, and after it what is known.
      answers[0] = (500, {'error': 'internal'});
      await open();
      expect(view().stage, ReviewStage.problem);
      expect(reports.single, startsWith('progress_review_send '),
          reason: 'the server answered, with an error');
      expect(c.read(progressReviewProvider).standing!.review, isNotNull);
    });

    test('a problem is gone as soon as the question is sent again', () async {
      answers.add((500, {'error': 'internal'}));
      await open();
      expect(view().stage, ReviewStage.problem);
      hold = Completer();
      final running = open();
      expect((view().stage, view().busy), (ReviewStage.checking, true));
      hold!.complete();
      await running;
    });

    test('an answer that is none: unreachable, and nothing of it is reported',
        () async {
      answers.add(_Raw('<html>Somebody lost 5 kg</html>', ContentType.json));
      await open();
      expect(view().problem, ReviewProblem.unreachable);
      expect(reports.single, startsWith('progress_review_send '));
      expect(reports.single, isNot(contains('kg')));
      answers[0] = _Raw('Somebody lost 5 kg', ContentType.text);
      await open();
      expect(view().problem, ReviewProblem.unreachable);
      expect(reports.join(), isNot(contains('kg')));
    });

    test('no server at all, and no session on this phone', () async {
      answers.add(_state('free'));
      await open();
      final port = server.port;
      await server.close(force: true);
      // The review somebody asked for is reported; the question alone, which
      // Home sends at a start, is no error on a phone without a network.
      expect(await ask(yes: true), isTrue);
      expect(reports.single, startsWith('progress_review_send '));
      reports.clear();
      await open();
      expect(view().problem, ReviewProblem.unreachable);
      expect(reports, isEmpty);
      final signedOut =
          SupabaseClient('http://127.0.0.1:$port', 'stub-anon-key');
      SupabaseService.clientOverrideForTest = signedOut;
      await open();
      expect(view().problem, ReviewProblem.signIn);
    });

    test('what the server refuses is reported with its closed code, once',
        () async {
      answers.add((409, {'error': 'other_user', 'request_id': 'x'}));
      await open();
      expect(view().problem, ReviewProblem.refused);
      expect(reports.single,
          allOf(startsWith('progress_review_refused '), endsWith('other_user')));
      expect(events, isEmpty);
    });
  });

  group('another account', () {
    Future<void> change() async {
      await HiveUserSession.openForUser(_other);
      HiveUserSession.debugCurrentUidResolverForTests = () => _other;
      await signIn(_other);
      c.read(token.notifier).set(_other);
    }

    test('while the question runs, and while a review is written: nothing of '
        'the first one is there, and the second one\'s button works', () async {
      for (final during in ['status', 'free_review']) {
        c.read(token.notifier).set(kTestUserId);
        await HiveUserSession.openForUser(kTestUserId);
        HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
        await signIn(kTestUserId);
        c.invalidate(progressReviewProvider);
        asked.clear();
        answers
          ..clear()
          ..add(_state('free'));
        if (during == 'free_review') await open();
        hold = Completer();
        answers[0] = during == 'status'
            ? _state('free', done: true, stored: 'free_lifetime')
            : _written;
        final running = during == 'status' ? open() : ask(yes: true);
        for (var i = 0; i < 400 && asked.lastOrNull?['ask'] != during; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        expect(asked.last['ask'], during);
        await change();
        final fresh = c.read(progressReviewProvider);
        expect((fresh.owner, fresh.standing, fresh.busy), (_other, null, false));
        hold!.complete();
        await running;
        expect(c.read(progressReviewProvider).standing, isNull, reason: during);
        expect(c.read(progressReviewProvider).busy, isFalse);

        await setProfile();
        await live();
        answers[0] = _state('pro');
        await open();
        expect(asked.last['for_user'], _other);
        expect(view().canAsk, isTrue);
      }
    });

    test('signed out, and in again as the same user, while a question runs: its '
        'answer belongs to the last time', () async {
      answers.add(_state('free', done: true, stored: 'free_lifetime'));
      hold = Completer();
      final running = open();
      c.read(token.notifier).set('<anon>');
      expect(c.read(progressReviewProvider).owner, isNull);
      c.read(token.notifier).set(kTestUserId);
      expect(c.read(progressReviewProvider).owner, kTestUserId);
      hold!.complete();
      await running;
      expect(c.read(progressReviewProvider).standing, isNull);
    });

    test('the token goes and nobody looks before the answer is there', () async {
      answers.add(_state('free', done: true, stored: 'free_lifetime'));
      hold = Completer();
      final running = open();
      c.read(token.notifier).set('<anon>');
      hold!.complete();
      await running;
      expect(c.read(progressReviewProvider).standing, isNull);
      expect(c.read(progressReviewProvider).owner, isNull);
    });

    test('the boxes closed for a moment, the same sign-in: it can ask again',
        () async {
      answers.add(_state('free'));
      hold = Completer();
      final running = open();
      await HiveUserSession.openForUser(_other);
      hold!.complete();
      await running;
      await HiveUserSession.openForUser(kTestUserId);
      final state = c.read(progressReviewProvider);
      expect((state.standing, state.busy), (null, false));
      await open();
      expect(view().canAsk, isTrue);
    });

    test('the facts of the first one, still held by the screen: the second one '
        'sends nothing', () async {
      answers.add(_state('pro'));
      final first = inputs();
      await change();
      await setProfile();
      await live();
      await c.read(progressReviewProvider.notifier).open(first);
      expect(asked, isEmpty);
      await open();
      expect(asked.single['for_user'], _other);
      expect(await c.read(progressReviewProvider.notifier).ask(first), isFalse);
      expect(asked, hasLength(1));
      expect(await ask(), isTrue);
    });

    test('the boxes of one and the token of the other: nothing is asked',
        () async {
      answers.add(_state('pro'));
      await open();
      final read = inputs();
      await HiveUserSession.openForUser(_other);
      expect(await c.read(progressReviewProvider.notifier).ask(read), isFalse);
      await c.read(progressReviewProvider.notifier).open(read);
      // Nobody at all: no box and no token.
      await HiveUserSession.closeAll();
      c.read(token.notifier).set('<anon>');
      expect(await c.read(progressReviewProvider.notifier).ask(read), isFalse);
      await c.read(progressReviewProvider.notifier).open(read);
      expect(asks(), ['status']);
    });
  });

  group('all stored reviews', () {
    final two = {
      'status': 'list',
      'reviews': [_review(period: 'pro_2027-01'), _review(period: 'pro_2026-11')],
    };

    /// The answer the page has now; null while there is none.
    ReviewAnswer? held() {
      final v = c.read(progressReviewListProvider);
      return v.isLoading ? null : v.value;
    }

    /// The page is open: what it watches lives.
    Future<ReviewAnswer?> openPage() {
      inputs();
      final sub = c.listen(progressReviewListProvider, (_, _) {});
      addTearDown(sub.close);
      return c.read(progressReviewListProvider.future);
    }

    test('one question with nothing of the user in it; asked anew by the next '
        'visit', () async {
      answers.add(two);
      final page = c.listen(progressReviewListProvider, (_, _) {});
      final a = await c.read(progressReviewListProvider.future);
      expect([for (final r in (a! as ReviewList).reviews) r.doc?.periodKey],
          ['pro_2027-01', 'pro_2026-11']);
      expect(asked.single, {
        'contract_version': 1,
        'ask': 'list',
        'for_user': kTestUserId,
        'findings': <Object>[],
        'safety_flags': <Object>[],
      });
      page.close();
      await c.pump();
      await openPage();
      expect(asks(), ['list', 'list']);
      expect(events, isEmpty);
    });

    test('a flag of the phone: nothing is asked; one that comes takes the answer '
        'away, one that goes asks anew', () async {
      answers.add(two);
      await setProfile({'date_of_birth': '2012-01-01'});
      expect(await openPage(), isNull);
      expect(asked, isEmpty);
      await setProfile();
      expect((inputs() as ReviewInputsRead).flags, isEmpty);
      hold = Completer();
      expect(held(), isNull, reason: 'being asked');
      hold!.complete();
      expect(await c.read(progressReviewListProvider.future), isA<ReviewList>());
      expect(asks(), ['list']);
      await setProfile({'date_of_birth': '2012-01-01'});
      expect((inputs() as ReviewInputsRead).flags, ['minor']);
      expect(await c.read(progressReviewListProvider.future), isNull);
      expect(asks(), ['list']);
    });

    test('flagged by the server alone, and a server that does not know the '
        'question', () async {
      answers.add({'status': 'state', 'reduced': true});
      final a = await openPage();
      expect((a! as ReviewStanding).reduced, isTrue);
      answers[0] = (400, {'error': 'bad_request', 'request_id': 'x'});
      c.invalidate(progressReviewListProvider);
      final b = await c.read(progressReviewListProvider.future);
      expect((b! as ReviewNone).problem, ReviewProblem.refused);
    });

    test('it is sent again after a gateway error; a phone without a network is '
        'no error', () async {
      answers
        ..add((502, {'message': 'bad gateway'}))
        ..add(two);
      expect(await openPage(), isA<ReviewList>());
      expect(asks(), ['list', 'list']);
      expect(reports, isEmpty);
      await server.close(force: true);
      c.invalidate(progressReviewListProvider);
      final a = await c.read(progressReviewListProvider.future);
      expect((a! as ReviewNone).problem, ReviewProblem.unreachable);
      expect(reports, isEmpty);
    });

    test('another account while it runs: the answer is nobody\'s, and theirs is '
        'asked', () async {
      answers.add(two);
      hold = Completer();
      unawaited(openPage());
      for (var i = 0; i < 400 && asked.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      await HiveUserSession.openForUser(_other);
      HiveUserSession.debugCurrentUidResolverForTests = () => _other;
      await signIn(_other);
      c.read(token.notifier).set(_other);
      expect(held(), isNull);
      hold!.complete();
      answers[0] = {'status': 'list', 'reviews': <Object>[]};
      await setProfile();
      await live();
      inputs();
      final a = await c.read(progressReviewListProvider.future);
      expect((a! as ReviewList).reviews, isEmpty);
      expect([for (final a in asked) a['for_user']], [kTestUserId, _other]);
    });

    test('the boxes of one and the token of the other: nothing is asked',
        () async {
      answers.add(two);
      inputs();
      c.read(token.notifier).set(_other);
      expect(await openPage(), isNull);
      expect(asked, isEmpty);
    });
  });

  test('the server says that there are more: beside where the user stands, and '
      'beside the review it just wrote', () async {
    answers.add({..._state('pro', stored: 'pro_2026-11'), 'several': true});
    await open();
    expect((view().stage, view().several), (ReviewStage.older, true));
    for (final several in [true, null]) {
      answers[0] = _state('pro', stored: 'pro_2026-11');
      await open();
      expect(view().several, isFalse);
      answers[0] = {
        'status': 'ready', 'stored': true, 'several': ?several, //
        'review': _review(period: 'pro_2027-01'),
      };
      await ask();
      expect((view().stage, view().several),
          (ReviewStage.done, several ?? false));
    }
    // The free one was asked for by a phone that thought the user was PRO.
    answers[0] = {..._state('pro', stored: 'pro_2026-11'), 'several': true};
    await open();
    answers[0] = {'status': 'confirm_free'};
    await ask();
    expect((view().stage, view().several, view().asksFirst),
        (ReviewStage.older, true, true));
  });
}
