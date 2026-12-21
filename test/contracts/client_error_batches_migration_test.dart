// The batched-telemetry migration (plan scale1-telemetry-batching 3.6). Reads
// the applied migration once it exists, else its draft.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/cron_job_body_reader.dart';

void main() {
  final applied = numberedMigrations()
      .where((f) => f.path.endsWith('_client_error_batches.sql'));
  final sql = stripSqlLineComments((applied.isNotEmpty
          ? applied.first
          : File('test/sql/client_error_batches_draft.sql'))
      .readAsStringSync());
  final before = stripSqlLineComments(
      File('supabase/migrations/147_alert_client_errors_spike_breadth.sql')
          .readAsStringSync());

  String body(String s) =>
      normSql(RegExp(r'command := \$\$(.*?)\$\$', dotAll: true).firstMatch(s)![1]!);

  test('adds a nullable event_at and nothing else to the table', () {
    expect(
        normSql(sql),
        contains('ALTER TABLE public.client_errors '
            'ADD COLUMN IF NOT EXISTS event_at timestamptz;'));
    expect('ALTER TABLE'.allMatches(sql), hasLength(1));
  });

  test('the alert body is 147 with only the moment changed', () {
    const from = "date_trunc('second', created_at)";
    const to = "date_trunc('second', coalesce(event_at, created_at))";
    expect(from.allMatches(body(before)), hasLength(2));
    expect(body(sql), body(before).replaceAll(from, to));
  });

  test('the job is altered by name', () {
    expect(sql, contains("WHERE jobname = 'ops_alerts_30min'"));
  });
}
