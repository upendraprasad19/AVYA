@TestOn('vm')
@Timeout(Duration(seconds: 90))
library;

// 7d1a04: record_open_day through the real REST API, as the app calls it. On the
// throwaway CI database the draft is applied (REQUIRE_SUPABASE_TESTS); against
// the live project the case is left out until the migration is there.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'supabase_test_helper.dart';

void main() {
  if (!SupabaseTestHelper.hasCredentials) {
    test('SKIPPED: SUPABASE_URL / _ANON_KEY / _TEST_EMAIL / _TEST_PASSWORD not all set', () {});
    return;
  }

  late SupabaseClient client;
  late String userId;

  setUpAll(() async {
    await SupabaseTestHelper.init();
    userId = await SupabaseTestHelper.signIn();
    client = SupabaseTestHelper.client;
  });
  tearDownAll(SupabaseTestHelper.dispose);

  Future<Object?> record(String day) => client.rpc('record_open_day', params: {
        'p_opened_on': day,
        'p_opened_at': DateTime.now().toUtc().toIso8601String(),
        'p_platform': 'android',
        'p_app_version': '1.0.0+ci',
      });

  test('a day is recorded once, last_active_at follows, tomorrow is refused', () async {
    final today = istTodayStr();
    try {
      expect(await record(today), true);
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST202' && !requireSupabaseTests) {
        markTestSkipped('record_open_day is not on this database yet');
        return;
      }
      rethrow;
    }
    // The account is shared by the suite: start from an old value of our own.
    await client.from('users').update({
      'last_active_at': DateTime.now().toUtc().subtract(const Duration(days: 3)).toIso8601String(),
    }).eq('id', userId);
    expect(await record(today), true);
    final rows = await client
        .from('user_open_days')
        .select('opened_on, platform')
        .eq('user_id', userId)
        .eq('opened_on', today);
    expect(rows, hasLength(1));
    final user = await client.from('users').select('last_active_at').eq('id', userId).single();
    expect(
        DateTime.now().toUtc().difference(DateTime.parse(user['last_active_at'] as String)).inMinutes.abs(),
        lessThan(5));
    final tomorrow = istDateStr(DateTime.now().add(const Duration(days: 1)));
    await expectLater(
        record(tomorrow),
        throwsA(isA<PostgrestException>().having((e) => e.code, 'code', '22023')));
  });
}
