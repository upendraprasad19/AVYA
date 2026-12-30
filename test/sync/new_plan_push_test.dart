// 9b4e27: a new user's plan often never reached the server. Onboarding sent the
// schedule rows but not the plan row, and the daily sweep that sends it is put
// off 24 hours on a fresh device. Drives the real `completeOnboarding` and the
// real launch backstop against the stub PostgREST server.
@Timeout(Duration(minutes: 4))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/first_week_store.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/restore_health.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/services/sync/sched_week_rows.dart';
import 'package:icanbefitter/core/services/sync/sync_skip_index.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/onboarding/providers/onboarding_provider.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../helpers/dart_source_scan.dart';
import '../helpers/hive_test_setup.dart';
import '../helpers/sync_stub_server.dart';
import 'sync_domain_skip_harness.dart';

const _otherUserId = '6a1b24c3-eeee-ffff-0000-111111111111';

String _session(String uid) {
  final expiry = DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000;
  return jsonEncode(_sessionMap(uid, expiry));
}

Map<String, dynamic> _sessionMap(String uid, int expiry) {
  String part(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  return {
    'access_token': '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part({'exp': expiry, 'sub': uid})}.sig',
    'token_type': 'bearer',
    'expires_in': 3600,
    'expires_at': expiry,
    'refresh_token': 'refresh-1',
    'user': {
      'id': uid,
      'aud': 'authenticated',
      'role': 'authenticated',
      'app_metadata': <String, dynamic>{},
      'user_metadata': <String, dynamic>{},
      'created_at': '2026-01-01T00:00:00Z',
    },
  };
}

final _setsAt = <int?, int>{};

void main() {
  final h = SyncHarness();
  late SupabaseClient client;
  late List<List<Object?>> reloads;
  final sync = SyncService.instance;

  Future<void> signIn(String uid) => client.auth.setInitialSession(_session(uid));

  setUp(() async {
    await h.setUp();
    h.server
      ..clear()
      ..writeFailers.clear()
      ..readReplies.clear()
      ..holds.clear()
      ..pagedTables.clear()
      ..pagedTables['user_workout_plan'] = [];
    h.server.authTokenResponder = (_) => _sessionMap(
        kStubUser(client),
        DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000);
    client = h.server.client();
    SupabaseService.clientOverrideForTest = client;
    SupabaseService.instance.markInitializedForTest();
    HiveUserSession.debugCurrentUidResolverForTests = () => client.auth.currentSession?.user.id;
    debugAuthUidResolverForTests = () => client.auth.currentSession?.user.id;
    await signIn(kTestUserId);
    await HiveService.instance.configBox.put('disable_sync_push_delay', true);
    reloads = [];
    RestoreHealth.instance.bind(
      // What the server had been sent when the reload began.
      probe: () async {
        reloads.add([for (final r in h.server.writesTo('user_workout_plan')) r.rows.single['user_id']]);
        return true;
      },
      restoreAndHeal: () async {},
      busy: () => false,
    );
    RestoreHealth.instance.ownerChanged(kTestUserId, liveUid: kTestUserId);
  });

  tearDown(() async {
    OnboardingNotifier.planSendTimeout = const Duration(seconds: 20);
    SyncService.pausedForSimulation = false;
    RestoreHealth.instance.ownerChanged(null, liveUid: null);
    // The background catch-up of the last test goes on for a moment.
    await Future<void>.delayed(const Duration(milliseconds: 500));
    SupabaseService.instance.resetForTest();
    await h.tearDown();
  });

  List<StubRequest> planWrites() => h.server.writesTo('user_workout_plan');
  List<StubRequest> weekWrites() => h.server.writesTo('user_schedule_weeks');

  Future<void> until(bool Function() done, {Duration limit = const Duration(seconds: 20)}) async {
    final end = DateTime.now().add(limit);
    while (!done()) {
      if (DateTime.now().isAfter(end)) fail('timed out');
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  /// Long enough for anything already on its way to arrive.
  Future<void> settle() => Future<void>.delayed(const Duration(seconds: 2));

  Future<void> finishOnboarding([Map<String, dynamic> more = const {}]) async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final n = c.read(onboardingProvider.notifier);
    for (final MapEntry(:key, :value) in <String, dynamic>{
      'full_name': 'Recruit',
      'date_of_birth': '1995-06-15',
      'gender': 'male',
      'height_cm': 175,
      'current_weight_kg': 72,
      'target_weight_kg': 68,
      'primary_goal': 'lose_fat',
      'fitness_experience': 'beginner',
      'days_per_week': 4,
      'equipment_access': 'bodyweight',
      ...more,
    }.entries) {
      n.setAnswer(key, value);
    }
    final phase = await n.completeOnboarding();
    expect(phase, isNotNull, reason: c.read(onboardingProvider).error);
  }

  /// A phone that finished onboarding and whose plan never went up.
  Future<void> seedPlan() async {
    final wb = HiveService.instance.workoutBox;
    await wb.put('current_plan', {'phase': 1});
    await MigratedKey.write('plan_start_date', '2026-11-16');
    await MigratedKey.write('plan_end_date', '2026-12-13');
    await wb.put('schedule_2026-11-17',
        {'date': '2026-11-17', 'type': 'workout', 'status': 'planned', 'workout_name': 'Push'});
    await UserRepository.instance.setOnboarded();
  }

  Future<void> backstop() => sync.sendPlanIfCloudHasNone(kTestUserId);

  int planReads() => h.server.requests
      .where((r) => r.method == 'GET' && r.table == 'user_workout_plan')
      .length;

  // Web check O14 (D5): the workout length asked in setup is in the profile
  // before the first plan is made; without an answer nothing is stored.
  for (final minutes in [30, null]) {
    test('setup with ${minutes ?? 'no'} minutes: the first plan is sized to it',
        () async {
      await finishOnboarding({'session_duration_minutes': ?minutes});
      final p = HiveService.instance.userBox.get('profile') as Map;
      expect(p['session_duration_minutes'], minutes);
      final sets = [
        for (final k in HiveService.instance.workoutBox.keys)
          if ('$k'.startsWith('schedule_'))
            for (final e in ((HiveService.instance.workoutBox.get(k)
                    as Map)['exercises'] as List? ??
                const []))
              ((e as Map)['sets'] as num).toInt(),
      ].fold(0, (a, b) => a + b);
      _setsAt[minutes] = sets;
      if (minutes == null) expect(_setsAt[30]!, lessThan(sets));
    });
  }

  group('onboarding', () {
    test('sends the week rows and one plan row with its weeks, then reloads', () async {
      await finishOnboarding();
      expect(FirstWeekStore.instance.marks, {'started': istTodayStr()}, reason: 'first month 4');
      await until(() => reloads.isNotEmpty);
      await settle();
      expect(weekWrites(), isNotEmpty);
      final plan = planWrites().single.rows.single;
      expect(plan['user_id'], kTestUserId);
      expect(plan['weeks'], isNotEmpty);
      expect(plan['plan'], isNotNull);
      expect(reloads.first, [kTestUserId], reason: 'the plan went up before the reload began');
    });

    test('the first profile upsert fails and the retry works: the plan is sent', () async {
      var users = 0;
      h.server.writeFailers['users'] =
          (_) => ++users == 1 ? {'code': '57014', 'message': 'stub timeout'} : null;
      await finishOnboarding();
      await settle();
      expect(planWrites(), isEmpty, reason: 'no users row yet');
      await until(() => planWrites().isNotEmpty);
      await settle();
      expect(planWrites().single.rows.single['weeks'], isNotEmpty);
      expect(users, 2);
    });

    test('the account changes during the profile upsert: nothing is sent', () async {
      final held = h.server.hold('users');
      await finishOnboarding();
      await held.arrived;
      await signIn(_otherUserId);
      await HiveUserSession.openForUser(_otherUserId);
      // The second account has a plan and an owed upsert of its own.
      await seedPlan();
      await MigratedKey.write('pending_onboarding_sync', true);
      held.release();
      await settle();
      await settle();
      expect(planWrites(), isEmpty);
      expect(weekWrites(), isEmpty);
      expect(MigratedKey.read<bool>('pending_onboarding_sync'), isTrue,
          reason: 'the first account\'s upsert says nothing about this one');
    });

    test('the cloud already has a plan: onboarding does not overwrite it', () async {
      h.server.pagedTables['user_workout_plan'] = [
        {'user_id': kTestUserId}
      ];
      await finishOnboarding();
      await until(() => reloads.isNotEmpty);
      await settle();
      expect(planReads(), greaterThan(0));
      expect(planWrites(), isEmpty);
    });

    test('a send that fails does not stop the reload', () async {
      h.server.readReplies['user_workout_plan'] =
          StubReadReply(500, {'code': 'XX000', 'message': 'stub'});
      await finishOnboarding();
      await until(() => reloads.isNotEmpty);
      expect(planWrites(), isEmpty);
    });

    test('a send that hangs holds the reload no longer than its limit', () async {
      final held = h.server.hold('user_workout_plan', method: 'GET');
      OnboardingNotifier.planSendTimeout = const Duration(milliseconds: 100);
      await finishOnboarding();
      await held.arrived;
      await until(() => reloads.isNotEmpty, limit: const Duration(seconds: 5));
      held.release();
    });

    test('switch on: no plan row is sent and the reload still runs', () async {
      await HiveService.instance.configBox.put('disable_new_plan_push', true);
      await finishOnboarding();
      await until(() => reloads.isNotEmpty);
      await settle();
      expect(planWrites(), isEmpty);
    });
  });

  group('the launch backstop', () {
    test('a fresh device whose sweep was postponed, and no cloud row: the plan is sent', () async {
      await seedPlan();
      await HiveService.instance.syncBox
          .put('fresh_device_$kTestUserId', DateTime.now().toUtc().toIso8601String());
      expect(await sync.postponeFirstSweepForTest(kTestUserId), isTrue);
      await backstop();
      expect(planWrites().single.rows.single['weeks'], ['2026-11-16']);
      expect(weekWrites(), hasLength(1));
      // Confirmed, so the next launch asks nothing.
      h.server.clear();
      await backstop();
      expect(h.server.requests, isEmpty);
    });

    test('a stored "already sent" mark does not hold back a row the cloud does not have', () async {
      await seedPlan();
      await backstop();
      // The crash window: the mark is stored, the manifest is not.
      await HiveService.instance.workoutBox.delete('sched_week_manifest');
      expect(SchedWeekRows.readManifest(HiveService.instance.workoutBox), isNull);
      expect(HiveService.instance.workoutBox.get(SyncSkipDomain.planRow.indexKey), isNotNull);
      h.server.clear();
      await backstop();
      expect(planWrites(), hasLength(1));
    });

    test('the read fails: nothing is sent', () async {
      await seedPlan();
      h.server.readReplies['user_workout_plan'] =
          StubReadReply(500, {'code': 'XX000', 'message': 'stub'});
      await backstop();
      expect(planReads(), 1);
      expect(planWrites(), isEmpty);
      expect(weekWrites(), isEmpty);
    });

    test('the cloud already has a plan: it is not overwritten', () async {
      await seedPlan();
      h.server.pagedTables['user_workout_plan'] = [
        {'user_id': kTestUserId}
      ];
      await backstop();
      expect(planReads(), 1);
      expect(planWrites(), isEmpty);
      expect(weekWrites(), isEmpty);
      expect(h.server.pagedErrors, isEmpty);
    });

    test('the account changes while the read is out: nothing is sent', () async {
      await seedPlan();
      final held = h.server.hold('user_workout_plan', method: 'GET');
      final run = backstop();
      await held.arrived;
      await signIn(_otherUserId);
      await HiveUserSession.openForUser(_otherUserId);
      await seedPlan();
      held.release();
      await run;
      expect(planWrites(), isEmpty);
      expect(weekWrites(), isEmpty);
    });

    test('signed in as another account while the read is out, the boxes not yet swapped: '
        'nothing is touched', () async {
      await seedPlan();
      final wb = HiveService.instance.workoutBox;
      await wb.put(SyncSkipDomain.planRow.indexKey, {'row': 'mark'});
      final held = h.server.hold('user_workout_plan', method: 'GET');
      final run = backstop();
      await held.arrived;
      await signIn(_otherUserId);
      debugAuthUidResolverForTests = () => kTestUserId;
      held.release();
      await run;
      expect(wb.get(SyncSkipDomain.planRow.indexKey), {'row': 'mark'});
      expect(planWrites(), isEmpty);
    });

    test('a sent plan is recorded, a failed read too', () async {
      final events = <String>[];
      ErrorTelemetry.debugOnLogEventForTests = (op, {message}) => events.add(op);
      addTearDown(() => ErrorTelemetry.debugOnLogEventForTests = null);
      await seedPlan();
      h.server.readReplies['user_workout_plan'] =
          StubReadReply(500, {'code': 'XX000', 'message': 'stub'});
      await backstop();
      expect(events, contains('plan_row_read_failed'));
      expect(events, isNot(contains('plan_sent_no_cloud_row')));
      h.server.readReplies.clear();
      await backstop();
      expect(events, contains('plan_sent_no_cloud_row'));
    });

    test('no session behind the account: nothing is asked', () async {
      await seedPlan();
      // A client nobody signed in on: a read would go out with no user token.
      SupabaseService.clientOverrideForTest = h.server.client();
      HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
      debugAuthUidResolverForTests = () => kTestUserId;
      h.server.clear();
      await backstop();
      expect(planReads(), 0);
      expect(planWrites(), isEmpty);
    });

    test('the Hive boxes belong to another account: nothing is asked', () async {
      await HiveUserSession.openForUser(_otherUserId);
      debugAuthUidResolverForTests = () => _otherUserId;
      await seedPlan();
      await backstop();
      expect(planReads(), 0);
      expect(planWrites(), isEmpty);
    });

    for (final MapEntry(key: name, value: arrange) in <String, Future<void> Function()>{
      'the profile upsert is still owed': () async =>
          MigratedKey.write('pending_onboarding_sync', true),
      'onboarding is not committed': () async =>
          HiveService.instance.userBox.delete('onboarding_completed'),
      'the phone has no plan': () async =>
          HiveService.instance.workoutBox.delete('current_plan'),
      'a manifest says the cloud has the row': () async => SchedWeekRows.writeManifest(
          HiveService.instance.workoutBox, ['2026-11-16']),
      'the switch is on': () async =>
          HiveService.instance.configBox.put('disable_new_plan_push', true),
      'a simulation is running': () async => SyncService.pausedForSimulation = true,
    }.entries) {
      test('$name: no request', () async {
        await seedPlan();
        await arrange();
        h.server.clear();
        await backstop();
        expect(planReads(), 0);
        expect(planWrites(), isEmpty);
      });
    }

    test('checkAndSync calls it after the onboarding replay (source)', () {
      // checkAndSync cannot run here; this proves presence and order only.
      final src = stripDartComments(
          File('lib/core/services/sync_service.dart').readAsStringSync());
      expect(
          src,
          matches(RegExp(r'await _replayPendingOnboardingSync\(userId\);\s+'
              r'unawaited\(sendPlanIfCloudHasNone\(userId\)\);')));
    });
  });
}

/// The account the stub client is signed in as.
String kStubUser(SupabaseClient client) => client.auth.currentSession?.user.id ?? kTestUserId;
