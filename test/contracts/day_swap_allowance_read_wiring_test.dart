// PRESENCE pins for OI-287 (diagnose 1e852c). The behaviour is in
// test/contracts/day_swap_allowance_writer_to_reader_test.dart (the refresh),
// test/sync/day_swap_allowance_restore_triggers_test.dart (the triggers) and
// supabase/functions/consume-day-swap/logic_test.ts (the reply). These pin
// what those cannot reach: the Edge Function's handler body (a module-scope
// `serve`), and the placement of the trigger calls.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _code(String path) => File(path)
    .readAsStringSync()
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
    .split('\n')
    .map((l) {
      final i = l.indexOf(RegExp(r'(?<!:)//'));
      return i == -1 ? l : l.substring(0, i);
    })
    .join('\n');

void main() {
  group('consume-day-swap/index.ts read mode', () {
    final src = _code('supabase/functions/consume-day-swap/index.ts');
    final read = src.indexOf('if (isReadRequest(body)) {');
    final validate = src.indexOf('validateWeekStart(body.week_start)');
    final consume = src.indexOf('supabase.rpc("consume_quota"');
    final auth = src.indexOf('supabase.auth.getUser(token)');

    test('after the caller is authenticated, before validation and the quota call',
        () {
      expect(read, isNot(-1));
      expect(auth, isNot(-1));
      expect(auth, lessThan(read));
      expect(read, lessThan(validate));
      expect(read, lessThan(consume));
    });

    final branch = read == -1 ? '' : src.substring(read, validate);

    test('the branch always returns and never spends', () {
      expect(branch.contains('consume_quota'), isFalse);
      expect(branch.contains('.rpc('), isFalse);
      expect(RegExp(r'\.(insert|update|upsert|delete)\(').hasMatch(branch), isFalse);
      expect(RegExp(r'\breturn\b').allMatches(branch).length, 2,
          reason: 'the 500 on a read error, and the reply');
      // The last statement of the block is the reply's return: nothing falls
      // through to the validation and the quota call below it.
      expect(
          RegExp(r'return new Response\(\s*JSON\.stringify\(read\.reply\),[\s\S]*?\);\s*\}\s*const validation =\s*$')
              .hasMatch(branch),
          isTrue);
    });

    test('the read is for the VERIFIED caller', () {
      expect(branch.contains('await readAllowance(supabase, userId)'), isTrue);
      expect(RegExp(r'const userId = authData\.user\.id;').hasMatch(src), isTrue,
          reason: 'the id comes from the verified token, never from the body');
    });

    test('the function still has exactly one consume_quota call, and read_mode.ts has none',
        () {
      expect('.rpc("consume_quota"'.allMatches(src).length, 1);
      final mode = _code('supabase/functions/consume-day-swap/read_mode.ts');
      expect(mode.contains('consume_quota'), isFalse);
      expect(mode.contains('.rpc('), isFalse);
      expect(RegExp(r'\.(insert|update|upsert|delete)\(').hasMatch(mode), isFalse);
      // The service-role select's scope (behaviour: read_mode_test.ts).
      expect(mode.contains('.eq("user_id", userId)'), isTrue);
      expect(mode.contains('.eq("quota_key", DAY_SWAP_QUOTA_KEY)'), isTrue);
      expect(mode.contains('.limit(20)'), isTrue);
    });

    test('the consume reply says which tier its limit belongs to', () {
      expect(src.contains('JSON.stringify(replyWithTier(outcome))'), isTrue);
    });
  });

  group('the app side', () {
    final allowance = _code('lib/core/services/day_swap/day_swap_allowance.dart');
    final sync = _code('lib/core/services/sync_service.dart');

    test('the read sends no week_start and is sent once', () {
      expect(
          RegExp(r"callFunction\('consume-day-swap',\s*body: \{'mode': 'read'\}, spendsQuotaPerCall: true\)")
              .hasMatch(allowance),
          isTrue);
    });

    String body(String signature) {
      final start = sync.indexOf(signature);
      expect(start, isNot(-1), reason: signature);
      final next = sync.indexOf(RegExp(r'\n  (@|Future|static|void|bool|String|///)'), start + 1);
      return sync.substring(start, next);
    }

    test('the launch restore refreshes in a finally, forced', () {
      final b = body('Future<void> _restoreIfNeeded(String userId) async {');
      final fin = b.indexOf('} finally {');
      expect(fin, isNot(-1));
      expect(b.indexOf('_refreshDaySwapAllowance(force: true);'), greaterThan(fin));
      expect(b.indexOf('restoreLightweightAlways(userId)'), lessThan(fin));
      expect(b.indexOf('restoreFromCloud(userId)'), lessThan(fin));
    });

    test('the sign-in restore refreshes in a finally, forced', () {
      final b = body('Future<RestoreResult> restoreFromCloudForUser() async {');
      final fin = b.indexOf('} finally {');
      expect(fin, isNot(-1));
      expect(b.indexOf('_refreshDaySwapAllowance(force: true);'), greaterThan(fin));
      expect(b.indexOf('_restoreFromCloudForUserCore()'), lessThan(fin));
    });

    test('resume keeps the meal pull and adds the unforced refresh', () {
      expect(sync.contains('_hive.onAppResumed = _onAppResumed;'), isTrue);
      final b = body('void _onAppResumed() {');
      expect(b.contains('_onAppResumedPullNutrition();'), isTrue);
      expect(b.contains('_refreshDaySwapAllowance(force: false);'), isTrue);
    });

    test('three trigger sites, and the refresh is never awaited by a restore', () {
      expect('_refreshDaySwapAllowance(force:'.allMatches(sync).length, 3);
      expect(sync.contains('await _refreshDaySwapAllowance'), isFalse);
      expect(sync.contains('unawaited(DaySwapAllowance.instance.refreshFromServer(force: force));'),
          isTrue);
    });

    test('no widget or provider triggers a read (a read bumps the revision they listen to)',
        () {
      final offenders = <String>[];
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart')) continue;
        if (f.path.endsWith('day_swap_allowance.dart') || f.path.endsWith('sync_service.dart')) {
          continue;
        }
        if (f.readAsStringSync().contains('refreshFromServer(') &&
            f.readAsStringSync().contains('DaySwapAllowance')) {
          offenders.add(f.path);
        }
      }
      expect(offenders, isEmpty);
    });
  });
}
