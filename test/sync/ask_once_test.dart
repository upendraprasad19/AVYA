// Scale phase 4b (docs/plans/scale4-startup-sync.md): one app start asks the server each question once. The real services
// against the stub server; requests are counted.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/launch_reload.dart';
import 'package:icanbefitter/core/services/rank_service.dart';
import 'package:icanbefitter/core/services/subscription_service.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/screens/splash_screen.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/sync_stub_server.dart';
import 'sync_domain_skip_harness.dart';

const _down = StubReadReply(500, {'message': 'stub', 'code': 'XX000'});
const _other = 'bbbbbbbb-0000-4000-8000-00000000000b';

void main() {
  final h = SyncHarness();
  final subscription = SubscriptionService.instance;

  Future<void> signIn([String uid = kTestUserId]) async {
    final expiry = DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000;
    String part(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
    await SupabaseService.clientOverrideForTest!.auth.setInitialSession(jsonEncode({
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
    }));
  }

  setUp(() async {
    await h.setUp();
    h.server.readReplies.clear();
    h.server.getResponders.clear();
    h.server.functionResponders.clear();
    h.server.clear();
    SupabaseService.instance.markInitializedForTest();
    RankService.instance.debugForgetConfirmed();
    subscription.debugSetAnswered(null, DateTime.now());
    SyncService.instance.launchReload.reset();
    await signIn();
  });
  tearDown(() async {
    RankService.instance.debugForgetConfirmed();
    subscription.debugSetAnswered(null, DateTime.now());
    SyncService.instance.launchReload.reset();
    SupabaseService.instance.resetForTest();
    await h.tearDown();
  });

  int reads(String table) =>
      h.server.requests.where((r) => r.method == 'GET' && r.path.endsWith('/rest/v1/$table')).length;
  Future<void> flag(String key) => HiveService.instance.configBox.put(key, true);

  group('the rank check', () {
    /// What `rankEvaluationInputs` needs to have an answer.
    Future<void> trained() async {
      await HiveService.instance.userBox.put('profile', {
        'primary_goal': 'build_muscle',
        'onboarding_completed_at': '2026-01-01T00:00:00Z',
      });
      await HiveService.instance.userBox.put('progress', {
        'total_workouts_done': 1,
        'current_streak_days': 1,
        'last_workout_date': '2026-12-01',
      });
      SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
    }

    tearDown(() => SyncService.instance.debugSetRestoreSettledUserIdForTest(null));
    Future<void> check() => RankService.instance.evaluateAndPromote();

    test('the second one of an app start asks nothing', () async {
      await trained();
      await check();
      expect(reads('rank_promotions'), 1);
      expect(reads('user_profile'), 1);
      await check();
      expect(reads('rank_promotions'), 1);
      expect(reads('user_profile'), 1);
    });

    test('a higher rank asks again, and is written', () async {
      await trained();
      await check();
      final today = DateTime.parse('${istTodayStr()}T00:00:00Z');
      for (var i = 0; i < 9; i++) {
        final date = today.subtract(Duration(days: i)).toIso8601String().substring(0, 10);
        await HiveService.instance.workoutBox.put('schedule_$date', {
          'date': date, 'status': 'completed', 'type': 'workout', 'workout_name': 'Push',
        });
        await HiveService.instance.workoutBox.put('wlog_$date', {'date': date, 'type': 'workout_log', 'workout_name': 'Push'});
      }
      expect(WorkoutRepository.instance.currentStreak(), greaterThanOrEqualTo(7));
      await check();
      expect(reads('rank_promotions'), 2);
      final written = h.server.writesTo('rank_promotions').expand((w) => w.rows).map((row) => row['rank_code']);
      expect(written, containsAll(['SD2', 'SD1']));
    });

    test('a failed one confirms nothing', () async {
      await trained();
      h.server.readReplies['user_profile'] = _down;
      await check();
      h.server.readReplies.clear();
      await check();
      expect(reads('rank_promotions'), 2);
    });

    test('another account asks for itself', () async {
      await trained();
      await check();
      HiveUserSession.debugCurrentUidResolverForTests = () => _other;
      await signIn(_other);
      await HiveUserSession.openForUser(_other);
      await trained();
      SyncService.instance.debugSetRestoreSettledUserIdForTest(_other);
      await check();
      expect(reads('rank_promotions'), 2);
    });

    test('switched off: asks each time', () async {
      await flag('disable_ask_once');
      await trained();
      await check();
      await check();
      expect(reads('rank_promotions'), 2);
    });
  });

  group('the subscription at the end of a restore', () {
    test('not when the logo screen just got the answer, also when that was "none"', () async {
      await subscription.refreshFromSupabase();
      expect(reads('subscriptions'), 1);
      await subscription.refreshUnlessJustAnswered();
      expect(reads('subscriptions'), 1);
    });

    test('a payment or the paywall always asks', () async {
      await subscription.refreshFromSupabase();
      await subscription.refreshFromSupabase();
      expect(reads('subscriptions'), 2);
    });

    test('a failed refresh is no answer', () async {
      h.server.readReplies['subscriptions'] = _down;
      await subscription.refreshFromSupabase();
      h.server.readReplies.clear();
      await subscription.refreshUnlessJustAnswered();
      expect(reads('subscriptions'), 2);
    });

    test('older than two minutes, from the future, of another account, or switched off: it asks', () async {
      final now = DateTime.now();
      var asked = 0;
      Future<void> expectAsks(String why) async {
        await subscription.refreshUnlessJustAnswered();
        expect(reads('subscriptions'), ++asked, reason: why);
      }

      subscription.debugSetAnswered(kTestUserId, now.subtract(const Duration(minutes: 2, seconds: 1)));
      await expectAsks('older');
      subscription.debugSetAnswered(kTestUserId, now.add(const Duration(minutes: 5)));
      await expectAsks('a clock set back');
      subscription.debugSetAnswered(_other, now);
      await expectAsks('another account');
      await flag('disable_ask_once');
      subscription.debugSetAnswered(kTestUserId, now);
      await expectAsks('switched off');
    });

    test('a full restore after the logo screen does not ask again; a sign-in, with none before, does', () async {
      await subscription.refreshFromSupabase();
      await SyncService.instance.restoreFromCloudForUser();
      expect(reads('subscriptions'), 1);
      subscription.debugSetAnswered(null, DateTime.now());
      await SyncService.instance.restoreFromCloudForUser();
      expect(reads('subscriptions'), 2);
    });
  });

  test('the meals pull of the start counts for the first resume', () async {
    // The whole launch sync, against empty tables.
    await SyncService.instance.checkAndSync();
    final atLaunch = reads('nutrition_logs');
    expect(atLaunch, greaterThan(0), reason: 'the launch did pull');
    HiveService.instance.onAppResumed!();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(reads('nutrition_logs'), atLaunch);
  });

  group('the logo screen', () {
    Object? mark() => HiveService.instance.configBox.get(kDataOnDeviceKey);

    test('3 s, and 1 s once a full restore reached its end', () async {
      expect(SplashScreen.logoTime(), const Duration(seconds: 3));
      await SyncService.instance.restoreFromCloudForUser();
      expect(mark(), isTrue);
      expect(SplashScreen.logoTime(), const Duration(seconds: 1));
      await flag('disable_short_logo');
      expect(SplashScreen.logoTime(), const Duration(seconds: 3));
    });

    test('an incomplete restore counts too; a cancelled one does not', () async {
      final run = SyncService.instance.restoreFromCloudForUser();
      SyncService.instance.cancelInflightRestore();
      await run;
      expect(mark(), isNull);
      h.server.readReplies['scheduled_workouts'] = _down;
      await SyncService.instance.restoreFromCloudForUser();
      expect(mark(), isTrue);
    });
  });
}
