// Plan docs/plans/scale2b-delayed-push.md: with real Hive and the stub server. The one thing that must not happen: an edit
// that has not reached the cloud is lost, or lands under another account.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/delayed_push.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/services/sync/exlog_push_tracker.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/template_identity.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/sync_stub_server.dart';
import 'sync_domain_skip_harness.dart';

const _id = 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee';
const _refused = {'message': 'stub', 'code': '23503'};

void main() {
  final h = SyncHarness();
  final sync = SyncService.instance;
  final key = templateKeyFor(_id);

  setUp(() async {
    await h.setUp();
    h.server
      ..clear()
      ..getResponders.clear()
      ..readReplies.clear()
      ..writeFailers.clear();
    DelayedPush.debugScale = 1;
    sync
      ..endSignOut()
      ..cancelDelayedPushes();
  });
  tearDown(() async {
    sync
      ..endSignOut()
      ..cancelDelayedPushes();
    DelayedPush.debugScale = 1;
    UnsentPushes.clock = DateTime.now;
    await h.tearDown();
  });

  Map<String, dynamic> cloudRow(String name) => {
        'id': _id,
        'user_id': kTestUserId,
        'name': name,
        'workout_type': 'custom',
        'deleted_at': null,
        'template_exercises': <Object>[],
      };
  Future<void> edit(String name) async {
    await HiveService.instance.workoutBox
        .put(key, {'id': key, 'type': 'template', 'name': name, 'workout_type': 'custom', 'exercises': <Object>[]});
    await sync.syncWorkoutData();
  }

  String? local() => (HiveService.instance.workoutBox.get(key) as Map?)?['name'] as String?;
  List<Object?> sentNames() =>
      [for (final w in h.server.writesTo('workout_templates')) for (final row in w.rows) row['name']];
  /// The cloud: [name] until it accepts a write.
  void cloudHas(String name) => h.server.getResponders['workout_templates'] = (_) {
        final accepted = h.server.writeFailers.containsKey('workout_templates') ? const <Object?>[] : sentNames();
        return [cloudRow(accepted.isEmpty ? name : accepted.last! as String)];
      };
  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 400));

  /// A crafted session: Edge Functions need a token.
  Future<void> signIn() async {
    final expiry = DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000;
    String part(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
    await SupabaseService.clientOverrideForTest!.auth.setInitialSession(jsonEncode({
      'access_token': '${part({'alg': 'HS256'})}.${part({'exp': expiry, 'sub': kTestUserId})}.sig',
      'token_type': 'bearer',
      'expires_in': 3600,
      'expires_at': expiry,
      'refresh_token': 'r',
      'user': {
        'id': kTestUserId, 'aud': 'authenticated', 'role': 'authenticated', //
        'app_metadata': <String, dynamic>{}, 'user_metadata': <String, dynamic>{},
        'created_at': '2026-01-01T00:00:00Z',
      },
    }));
  }

  /// Answers the daily summary and counts it.
  int Function() countSummaries() {
    var n = 0;
    h.server.functionResponders['daily-snapshot'] = (_) async {
      n++;
      return const StubRpcReply(200, <String, Object?>{});
    };
    addTearDown(h.server.functionResponders.clear);
    return () => n;
  }

  group('a write waits', () {
    test('ten writes, nothing sent; then one pass sends the last', () async {
      DelayedPush.debugScale = 0.01; // 0.3 s
      for (var i = 0; i < 10; i++) {
        await edit('v$i');
      }
      expect(sentNames(), isEmpty);
      expect(sync.hasUnsentPushes, isTrue);
      final end = DateTime.now().add(const Duration(seconds: 20)); // a busy machine is slow
      while (sync.hasUnsentPushes && DateTime.now().isBefore(end)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(sync.hasUnsentPushes, isFalse);
      expect(sentNames(), ['v9'], reason: 'one pass, not ten');
    });
    test('the switch: at once, no mark', () async {
      await HiveService.instance.configBox.put('disable_sync_push_delay', true);
      for (var i = 0; i < 10; i++) {
        await edit('v$i');
      }
      expect(sentNames(), hasLength(10), reason: 'one pass per write, as before');
      expect(UnsentPushes.anyOwed, isFalse);
      expect(sync.hasUnsentPushes, isFalse);
    });
    test('the switch set later: an old mark counts no more, and a hidden tab sends nothing', () async {
      cloudHas('cloud');
      h.server.writeFailers['workout_templates'] = (_) => _refused;
      await edit('mine');
      expect(UnsentPushes.isOwed(UnsentKind.workout), isTrue);
      final mark = UnsentPushes.fetchMark();
      await HiveService.instance.configBox.put('disable_sync_push_delay', true);
      expect(UnsentPushes.anyOwed, isFalse);
      expect(UnsentPushes.protects(UnsentKind.workout, mark), isFalse);
      sync.cancelDelayedPushes();
      h.server.clear();
      HiveService.instance.didChangeAppLifecycleState(AppLifecycleState.hidden);
      sync.flushWaiting();
      await settle();
      expect(h.server.requests, isEmpty, reason: 'as before 2b: only `paused` sends');
      await sync.restoreFromCloudForUser();
      expect(local(), 'cloud');
    });
    test('how long the real ones wait', () {
      expect([for (final d in sync.debugDelays) (d.idle, d.cap)], [
        (const Duration(seconds: 30), const Duration(seconds: 60)),
        (const Duration(seconds: 30), const Duration(seconds: 60)),
        (const Duration(minutes: 5), const Duration(minutes: 15)),
      ]);
    });
    test('leaving the app sends it, on the web too; once', () async {
      await edit('mine');
      HiveService.instance.didChangeAppLifecycleState(AppLifecycleState.hidden);
      await settle();
      expect(sentNames(), ['mine']);
      expect(UnsentPushes.anyOwed, isFalse);
      h.server.clear();
      HiveService.instance.didChangeAppLifecycleState(AppLifecycleState.paused);
      await settle();
      expect(h.server.requests, isEmpty, reason: 'nothing waits');
    });
    test('a coach turn sends it first, and waits 3 s at most', () async {
      await edit('mine');
      await sync.flushBeforeCoachTurn();
      expect(sentNames(), ['mine']);
      final hold = h.server.hold('workout_templates');
      await edit('slow');
      final sw = Stopwatch()..start();
      await sync.flushBeforeCoachTurn(limit: const Duration(milliseconds: 300));
      expect(sw.elapsedMilliseconds, inInclusiveRange(250, 2000));
      hold.release();
      await settle();
      sw.reset();
      await sync.flushBeforeCoachTurn();
      expect(sw.elapsedMilliseconds, lessThan(50), reason: 'nothing waits');
    });
  });

  group('an unsent edit survives', () {
    test('the marks are never among the rows: readers of these boxes expect rows', () async {
      final hive = HiveService.instance;
      final rows = [hive.workoutBox.length, hive.nutritionBox.length];
      for (final k in UnsentKind.values) {
        UnsentPushes.note(k);
      }
      await settle();
      for (final k in UnsentKind.values) {
        expect(UnsentPushes.isOwed(k), isTrue);
        expect(hive.userBox.get(k.key), isA<int>());
      }
      expect([hive.workoutBox.length, hive.nutritionBox.length], rows);
    });
    test('a full restore after a relaunch, and reaches the cloud', () async {
      cloudHas('old');
      await edit('mine');
      sync.cancelDelayedPushes(); // the app was killed: only the mark is left
      await sync.restoreFromCloudForUser();
      expect(local(), 'mine');
      expect(sentNames(), ['mine'], reason: 'sent before anything is read');
      expect(h.server.requests.indexWhere((r) => r.isWrite && r.table == 'workout_templates'),
          lessThan(h.server.requests.indexWhere((r) => r.method == 'GET' && r.table == 'workout_logs')));
      expect(UnsentPushes.isOwed(UnsentKind.workout), isFalse);
    });
    test('exercise logs kept back by a running restore keep the mark', () async {
      final restore = ExlogPushState.tracker.enterRestore();
      await edit('mine');
      sync.flushPendingSyncs();
      await settle();
      expect(sentNames(), ['mine']);
      expect(UnsentPushes.isOwed(UnsentKind.workout), isTrue, reason: 'the logs were not sent');
      ExlogPushState.tracker.exit(restore);
      sync.flushPendingSyncs();
      await settle();
      expect(UnsentPushes.isOwed(UnsentKind.workout), isFalse);
    });
    test('meals that could not go keep the mark, though nothing failed', () async {
      // This device never read its meals (no re-baseline): the push steps aside.
      await sync.syncNutritionData();
      sync.flushPendingSyncs();
      await settle();
      expect(UnsentPushes.isOwed(UnsentKind.nutrition), isTrue);
      expect(await sync.flushForSignOut(), isFalse, reason: 'so the sign-out asks');
    });
    test('a restore while the push fails', () async {
      cloudHas('old');
      h.server.writeFailers['workout_templates'] = (_) => _refused; // no outage: the retry sweep does not know of it
      await edit('mine');
      sync.flushPendingSyncs();
      await settle();
      expect(sentNames(), isNotEmpty);
      expect(UnsentPushes.isOwed(UnsentKind.workout), isTrue, reason: 'tried is not sent');
      await sync.restoreFromCloudForUser();
      expect(local(), 'mine');
    });
    test('a restore that fetched BEFORE the push and writes after it', () async {
      final mark = UnsentPushes.fetchMark();
      await edit('mine');
      sync.flushPendingSyncs();
      await settle();
      expect(UnsentPushes.anyOwed, isFalse);
      expect(UnsentPushes.protects(UnsentKind.workout, mark), isTrue);
      expect(UnsentPushes.protects(UnsentKind.workout, UnsentPushes.fetchMark()), isFalse);
      expect(UnsentPushes.protects(UnsentKind.nutrition, mark), isFalse);
    });
    test('unsent at the fetch, sent during it', () async {
      await edit('mine');
      final mark = UnsentPushes.fetchMark();
      sync.flushPendingSyncs();
      await settle();
      expect(UnsentPushes.protects(UnsentKind.workout, mark), isTrue);
    });
    test('a write during the push keeps the mark', () async {
      final hold = h.server.hold('workout_templates');
      await edit('one');
      sync.flushPendingSyncs();
      await hold.arrived;
      await edit('two');
      hold.release();
      await settle();
      expect(UnsentPushes.isOwed(UnsentKind.workout), isTrue);
      sync.flushPendingSyncs();
      await settle();
      expect(sentNames().last, 'two');
      expect(UnsentPushes.anyOwed, isFalse);
    });
    test('water taken back to nothing stays nothing', () async {
      h.server.getResponders['water_logs'] = (_) => [
            {'id': 'w', 'user_id': kTestUserId, 'date': '2026-12-20', 'total_ml': 500}
          ];
      final box = HiveService.instance.healthBox;
      await box.put('water_ml_2026-12-20', 0);
      await sync.syncNutritionData();
      h.server.writeFailers['water_logs'] = (_) => _refused;
      await sync.restoreFromCloudForUser();
      expect(box.get('water_ml_2026-12-20'), 0);
      await UnsentPushes.confirm(UnsentKind.nutrition, UnsentPushes.lastWriteOf(UnsentKind.nutrition));
      await sync.restoreFromCloudForUser();
      expect(box.get('water_ml_2026-12-20'), 500, reason: 'nothing unsent: as before');
    });
    test('with nothing unsent the cloud wins, as before; and after 14 days', () async {
      cloudHas('cloud');
      await HiveService.instance.workoutBox.put(key, {'id': key, 'type': 'template', 'name': 'stale', 'exercises': <Object>[]});
      await sync.restoreFromCloudForUser();
      expect(local(), 'cloud');
      UnsentPushes.clock = () => DateTime.now().subtract(const Duration(days: 15));
      UnsentPushes.note(UnsentKind.workout);
      UnsentPushes.clock = DateTime.now;
      expect(UnsentPushes.isOwed(UnsentKind.workout), isFalse);
    });
    test('a delete in the cloud still wins, and a new template still arrives', () async {
      await edit('mine');
      h.server.writeFailers['workout_templates'] = (_) => _refused;
      const other = 'bbbbbbbb-bbbb-4ccc-8ddd-eeeeeeeeeeee';
      h.server.getResponders['workout_templates'] = (_) => [
            {...cloudRow('x'), 'deleted_at': '2026-12-20T00:00:00Z'},
            {...cloudRow('other'), 'id': other},
          ];
      await sync.restoreFromCloudForUser();
      expect(local(), isNull);
      expect(HiveService.instance.workoutBox.get(templateKeyFor(other)), isNotNull);
    });
  });

  group('sign-out', () {
    test('an emptied phone sends no summary over the good one', () async {
      await signIn();
      final summaries = countSummaries();
      await sync.pushSnapshot();
      await settle();
      expect(summaries(), 0, reason: 'it waits');
      await edit('mine');
      expect(await sync.flushForSignOut(), isTrue);
      expect(summaries(), 1, reason: 'the last good one');
      await sync.pushSnapshotNow();
      expect(summaries(), 1);
      sync.endSignOut();
      await sync.pushSnapshotNow();
      expect(summaries(), 2);
    });
    test('sends what waits, then nothing more', () async {
      await edit('mine');
      expect(await sync.flushForSignOut(), isTrue);
      expect(sentNames(), ['mine']);
      h.server.clear();
      await HiveService.instance.workoutBox.clear();
      await edit('late');
      sync.flushPendingSyncs();
      await sync.pushSnapshotNow();
      await sync.syncWorkoutDataNow();
      await sync.syncNutritionDataNow();
      await settle();
      expect(h.server.requests.where((r) => r.isWrite), isEmpty, reason: 'an empty phone must not reach the cloud');
      expect(await sync.flushForSignOut(), isFalse, reason: 'written after the flush: not sent, and it says so');
      sync.endSignOut();
      await edit('back');
      sync.flushPendingSyncs();
      await settle();
      expect(sentNames(), ['back']);
    });
    test('a server that does not answer holds it for the limit only, and it says so', () async {
      final hold = h.server.hold('workout_templates');
      await edit('mine');
      final sw = Stopwatch()..start();
      expect(await sync.flushForSignOut(limit: const Duration(milliseconds: 300)), isFalse);
      expect(sw.elapsedMilliseconds, lessThan(3000));
      hold.release();
      await settle();
      expect(await sync.flushForSignOut(), isFalse, reason: 'asked again, it does not wait again');
    });
    test('the user stays: the push goes on', () async {
      h.server.writeFailers['workout_templates'] = (_) => _refused;
      await edit('mine');
      expect(await sync.flushForSignOut(), isFalse);
      h.server
        ..writeFailers.clear()
        ..clear();
      await signIn();
      final summaries = countSummaries();
      sync.stayedSignedIn();
      await settle();
      expect(sentNames(), ['mine']);
      expect(sync.hasUnsentPushes, isFalse);
      expect(summaries(), 1);
    });
    test('written while the question is open: who stays keeps it', () async {
      expect(await sync.flushForSignOut(), isTrue);
      await edit('meanwhile');
      await settle();
      expect(sentNames(), isEmpty);
      sync.stayedSignedIn();
      await settle();
      expect(sentNames(), ['meanwhile']);
    });
    test('nothing unsent: nothing is asked and nothing sent', () async {
      expect(sync.hasUnsentPushes, isFalse);
      expect(await sync.flushForSignOut(), isTrue);
      expect(h.server.requests, isEmpty);
    });
  });

  test('another account: the waiting push is dropped', () async {
    DelayedPush.debugScale = 0.01;
    await edit('mine');
    await HiveUserSession.openForUser('00000000-0000-4000-8000-0000000000bb');
    h.server.clear();
    await Future<void>.delayed(const Duration(milliseconds: 1000));
    expect(h.server.requests.where((r) => r.isWrite), isEmpty);
    expect(UnsentPushes.anyOwed, isFalse, reason: 'the mark is in the box of the other account');
  });
}
