// OI-538 Landing 4e-i-b1 (rounds 8-9): the push-path twin OR, grouped by the
// server READER's key (pushed day, lower-cased untrimmed exercise_id)
// (lib/core/services/sync/exlog_push_rules.dart `exlogTwinPrFlags`,
// `exlogPushDayOf`; plan docs/plans/2026-12-01-coach-parity-l4.md "4e-i-b1").

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/sync/exlog_push_rules.dart';

MapEntry<String, Map<String, dynamic>> _e(String k, Map<String, dynamic> v) =>
    MapEntry(k, v);

void main() {
  test('a twin group with one true makes every member true', () {
    final entries = [
      _e('exlog_2026-10-05_aaaa', {'exercise_name': 'bench press', 'date': '2026-10-05'}),
      _e('exlog_1760000000000_x', {'exercise_name': 'Bench Press', 'date': '2026-10-05'}),
      _e('exlog_2026-10-06_bbbb', {'exercise_name': 'bench press', 'date': '2026-10-06'}),
    ];
    final out = exlogTwinPrFlags(entries, {
      'exlog_2026-10-05_aaaa': false,
      'exlog_1760000000000_x': true,
      'exlog_2026-10-06_bbbb': false,
    });
    expect(out, {
      'exlog_2026-10-05_aaaa': true,
      'exlog_1760000000000_x': true,
      'exlog_2026-10-06_bbbb': false,
    });
  });

  test('no twin: flags unchanged; a twin group with no true stays false', () {
    final entries = [
      _e('exlog_2026-10-05_aaaa', {'exercise_name': 'Squat', 'date': '2026-10-05'}),
      _e('exlog_2026-10-05_cccc', {'exercise_name': 'Deadlift', 'date': '2026-10-05'}),
      _e('exlog_x1', {'exercise_name': 'Row', 'date': '2026-10-07'}),
      _e('exlog_x2', {'exercise_name': 'row', 'date': '2026-10-07'}),
    ];
    final flags = {
      'exlog_2026-10-05_aaaa': true,
      'exlog_2026-10-05_cccc': false,
      'exlog_x1': false,
      'exlog_x2': false,
    };
    expect(exlogTwinPrFlags(entries, flags), flags);
  });

  test('a trailing space is a different reader key: not ORed', () {
    final out = exlogTwinPrFlags([
      _e('exlog_a', {'exercise_name': 'Bench Press ', 'date': '2026-10-05'}),
      _e('exlog_b', {'exercise_name': 'bench press', 'date': '2026-10-05'}),
    ], {
      'exlog_a': true,
      'exlog_b': false,
    });
    expect(out, {'exlog_a': true, 'exlog_b': false});
  });

  test('a row ruled on its created_at day can lend true to a twin on its key '
      'day (the stated R11 / K10 divergence)', () {
    final out = exlogTwinPrFlags([
      // No date: pushed under the key day 10-09, ruled on 10-02 (created_at).
      _e('exlog_2026-10-09_y', {
        'exercise_name': 'Squat',
        'created_at': '2026-10-02T06:00:00.000Z',
      }),
      _e('exlog_x', {'exercise_name': 'Squat', 'date': '2026-10-09'}),
    ], {
      'exlog_2026-10-09_y': true,
      'exlog_x': false,
    });
    expect(out['exlog_x'], isTrue);
  });

  test('the pushed day: date, else the key day, else created_at in IST', () {
    expect(exlogPushDayOf('exlog_2026-10-09_a', {'date': '2026-10-02'}),
        '2026-10-02');
    expect(exlogPushDayOf('exlog_2026-10-09_a', {}), '2026-10-09');
    // 20:00 UTC on 10-01 is 01:30 IST on 10-02.
    expect(
        exlogPushDayOf('exlog_1760000000000_x',
            {'created_at': '2026-10-01T20:00:00.000Z'}),
        '2026-10-02');
    expect(exlogPushDayOf('exlog_legacy', {}), isNull);
  });

  test('a key-day row and a dated row of that day are twins', () {
    final out = exlogTwinPrFlags([
      _e('exlog_2026-10-05_aaaa', {'exercise_name': 'Plank'}),
      _e('exlog_zzz', {'exercise_name': 'PLANK', 'date': '2026-10-05'}),
    ], {
      'exlog_2026-10-05_aaaa': false,
      'exlog_zzz': true,
    });
    expect(out['exlog_2026-10-05_aaaa'], isTrue);
  });

  test('wrong types never throw and keep their own flag', () {
    final out = exlogTwinPrFlags([
      _e('exlog_legacy1', {'exercise_name': 42, 'date': '2026-10-05'}),
      _e('exlog_legacy2', {'exercise_name': 'Squat', 'date': 7}),
      _e('exlog_2026-10-05_aaaa', {'exercise_name': 'Squat'}),
    ], {
      'exlog_legacy1': true,
      'exlog_legacy2': false,
      'exlog_2026-10-05_aaaa': false,
    });
    expect(out, {
      'exlog_legacy1': true,
      'exlog_legacy2': false,
      'exlog_2026-10-05_aaaa': false,
    });
  });
}
