// OI-184 + OI-78: pins supabase/migrations/211_revoke_client_grants_oi184_oi78.sql (applied 2026-12-15).
// Source-grep = PRESENCE only; the behavioural proof is test/sql/revoke_client_grants_oi184_oi78_local.sh.
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

String _sql() {
  for (final p in [
    'supabase/migrations/211_revoke_client_grants_oi184_oi78.sql',
  ]) {
    final f = File(p);
    if (f.existsSync()) return f.readAsStringSync();
  }
  fail('migration 211 is missing');
}

void main() {
  final sql = _sql().split('\n').where((l) => !l.trimLeft().startsWith('--')).join('\n');
  test('4 zero-policy tables lose every client privilege (roles named, not just PUBLIC)', () {
    for (final t in ['usage_counters', 'account_deletion_log', 'admin_metrics_daily', 'cron_call_log']) {
      expect(sql, contains('REVOKE ALL ON TABLE public.$t'));
      expect(RegExp('REVOKE ALL ON TABLE public\\.$t\\s+FROM PUBLIC, anon, authenticated').hasMatch(sql), isTrue, reason: t);
    }
  });
  test('subscriptions and promo_code_uses keep SELECT for authenticated only', () {
    for (final t in ['subscriptions', 'promo_code_uses']) {
      expect(RegExp('REVOKE ALL ON TABLE public\\.$t\\s+FROM PUBLIC, anon, authenticated').hasMatch(sql), isTrue, reason: t);
      expect(RegExp('GRANT SELECT ON TABLE public\\.$t\\s+TO authenticated;').hasMatch(sql), isTrue, reason: t);
    }
    expect(sql, isNot(contains('TO anon')));
  });
  test('4 functions are service_role only', () {
    for (final f in ['get_users_with_message_count', 'match_memories', 'morning_alert_pick_quarter', 'cleanup_usage_counters']) {
      expect(RegExp('REVOKE EXECUTE ON FUNCTION public\\.$f\\([^)]*\\)\\s+FROM PUBLIC, anon, authenticated').hasMatch(sql), isTrue, reason: f);
      expect(RegExp('GRANT\\s+EXECUTE ON FUNCTION public\\.$f\\([^)]*\\)\\s+TO service_role').hasMatch(sql), isTrue, reason: f);
    }
  });
  test('both serial sequences are revoked from the client roles', () {
    expect(RegExp(r'REVOKE ALL ON SEQUENCE public\.cron_call_log_id_seq, public\.admin_metrics_daily_id_seq\s+FROM PUBLIC, anon, authenticated').hasMatch(sql), isTrue);
  });
  test('match_memories signature names the extensions schema and is exact', () {
    expect(sql, contains('public.match_memories(uuid, extensions.vector, integer, double precision)'));
    expect(sql, isNot(contains('(uuid, vector,')));
  });
  test('runs in one transaction with the lock cap inside it', () {
    final b = sql.indexOf('BEGIN;'), l = sql.indexOf("SET LOCAL lock_timeout = '5s'"), c = sql.lastIndexOf('COMMIT;');
    expect(b >= 0 && l > b && c > l, isTrue);
  });
  test('lock_timeout cap present', () => expect(sql, contains("SET LOCAL lock_timeout = '5s'")));

  // Hermes L1 + L22 (2026-12-15): test/edge_functions/pgvector_test.dart called match_memories as a
  // SIGNED-IN user and swallowed any error containing "function" as "RPC not deployed", so after this
  // migration T20/T22/T23 would have gone green-as-skipped asserting nothing. Pin the repair.
  group('live pgvector test follows the service-only contract', () {
    final live = File('test/edge_functions/pgvector_test.dart').readAsStringSync()
        .split('\n').where((l) => !l.trimLeft().startsWith('//')).join('\n');
    test('no catch maps a match_memories error to "not deployed"', () {
      expect(live, isNot(contains('match_memories RPC not deployed')));
      expect(RegExp(r"rpc\('match_memories'").allMatches(live).length, 1,
          reason: 'exactly one client call remains: the refusal test');
    });
    test('the refusal is asserted by SQLSTATE and by message', () {
      expect(live, contains("expect(caught!.code, '42501'"));
      expect(live, contains("contains('permission denied for function')"));
    });
  });
}
