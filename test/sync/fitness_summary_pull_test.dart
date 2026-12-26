// OI-748 (plan docs/plans/coach-memory-loose-ends.md): the phone's copy of the nightly chat summary is the newest one up to
// today that says something, as the night itself reads it (rolling-context/summary_carry.ts readSummarySoFar). Runs the real
// query against the stub server; the responder below applies the filters that were SENT, so a filter left out lets its row in.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/sync_stub_server.dart';
import 'sync_domain_skip_harness.dart';

const _table = 'user_daily_snapshots';
const _text = 'snapshot_json->>fitness_summary';

void main() {
  final h = SyncHarness();
  setUp(h.setUp);
  tearDown(h.tearDown);

  String day(int fromToday) =>
      istDateStr(DateTime.now().add(Duration(days: fromToday)));

  List<Map<String, dynamic>> answer(
      StubRequest r, Map<String, Object?> summaries) {
    final q = r.queryAll;
    expect(q['limit'], ['5'], reason: 'as many as the night reads');
    expect(q.keys.toSet(), {'select', 'user_id', 'snapshot_date', _text, 'order', 'limit'});
    expect(q['user_id'], ['eq.$kTestUserId']);
    expect(q['order'], [startsWith('snapshot_date.desc')]);
    bool keeps(String date, Object? s) =>
        q['snapshot_date']!.every((f) {
          expect(f, startsWith('lte.'));
          return date.compareTo(f.substring(4)) <= 0;
        }) &&
        q[_text]!.every((f) => switch (f) {
              'not.is.null' => s != null,
              // SQL: null <> '' is not true.
              'neq.' => s != null && s != '',
              _ => throw StateError(f),
            });
    final rows = [
      for (final e in summaries.entries)
        if (keeps(e.key, e.value)) e
    ]..sort((a, b) => b.key.compareTo(a.key));
    return [
      for (final e in rows.take(int.parse(q['limit']!.single)))
        {
          'snapshot_json': {'fitness_summary': e.value}
        }
    ];
  }

  Future<String?> pull(Map<String, Object?> summaries, {String? before}) async {
    final box = HiveService.instance.coachBox;
    await box.delete('fitness_summary');
    if (before != null) await box.put('fitness_summary', before);
    h.server.getResponders[_table] = (r) => answer(r, summaries);
    h.server.clear();
    await SyncService.instance.pullFitnessSummaryForTest(kTestUserId);
    expect(h.server.requests.where((r) => r.table == _table), hasLength(1));
    return box.get('fitness_summary') as String?;
  }

  test('the newest summary up to today; a row of tomorrow or a blank one hides nothing', () async {
    expect(await pull({day(-9): 'old', day(-2): 'knee pain (Nov 2026)'}), 'knee pain (Nov 2026)');
    expect(await pull({day(0): 'of today', day(-2): 'older'}), 'of today');
    expect(await pull({day(1): 'of tomorrow', day(200): 'far', day(-2): 'the real one'}), 'the real one');
    expect(await pull({day(0): '', day(-1): null, day(-2): 'the real one'}), 'the real one');
  });

  test('any number of days without a summary, or with an empty one, stand before it', () async {
    for (final none in [null, '']) {
      expect(await pull({for (var d = 0; d < 9; d++) day(-d): none, day(-9): 'the real one'}), 'the real one');
    }
  });

  test('a row the user wrote by hand, spaces or no text, does not hide the summary behind it', () async {
    expect(await pull({day(0): '  \n', day(-1): 7, day(-2): {'a': 1}, day(-3): 'the real one'}), 'the real one');
    expect(await pull({day(0): ' ', day(-1): 7}, before: 'what it has'), 'what it has');
  });

  test('another account signed in while the answer was on its way: it is nobody\'s summary now', () async {
    final box = HiveService.instance.coachBox;
    await box.put('fitness_summary', 'of the other');
    h.server.getResponders[_table] = (r) {
      HiveUserSession.debugCurrentUidResolverForTests = () => 'another-user';
      return answer(r, {day(-1): 'of the first'});
    };
    await SyncService.instance.pullFitnessSummaryForTest(kTestUserId);
    expect(box.get('fitness_summary'), 'of the other');
  });

  test('the night reads as many rows', () {
    expect(File('supabase/functions/rolling-context/summary_carry.ts').readAsStringSync(), contains('.limit(5);'));
  });

  test('without any the phone keeps what it has', () async {
    expect(await pull({day(3): 'of the future', day(0): ''}, before: 'what it has'), 'what it has');
    expect(await pull({}, before: 'what it has'), 'what it has');
  });
}
