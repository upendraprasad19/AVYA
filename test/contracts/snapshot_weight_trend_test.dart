// test/contracts/snapshot_weight_trend_test.dart
//
// OI-538 Landing 4e-ii-a2-ii-b: the coach snapshot's `weight_trend` states the
// weight change by the app's ONE rule (founder ruling (c); Nutrition History's
// `weightChangeOver`), not a raw 30-day series the model subtracts itself.
//
// Writer: HealthWriteService.logWeight (`weight_<istDate>`, type weight_log).
// Reader: AiSnapshotBuilder.enrichContextForQuery -> `_weightTrendBlock`:
//   {change, change_kg, since, entries} over the 90 IST days ending today,
//   the anchor taken from ALL weigh-ins (any age); {entries} alone when there
//   is no change; absent when nothing is in the period.
// The key order is load-bearing: `trimSnapshotToBudget` halves a map to its
// FIRST keys, so the change must come first and the weigh-ins last.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/health_write_service.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/services/ai_snapshot_builder.dart';

import '../helpers/hive_test_setup.dart';

/// Friday 2026-11-27 10:00 IST.
final _clock = DateTime.utc(2026, 11, 27, 4, 30);
const _today = '2026-11-27';
const _start = '2026-08-30'; // today - 89: the first day of the period
const _beforeStart = '2026-08-29'; // today - 90: outside the period
const _query = 'how is my weight this week';

AiSnapshotBuilder get _b => AiSnapshotBuilder.instance;

String _day(int offset) =>
    istDateStr(utcDateOfIstDateStr(_today)!.add(Duration(days: offset)));

Future<void> _log(String day, double kg) async {
  final r = await HealthWriteService.instance.logWeight(
      date: utcDateOfIstDateStr(day)!, weightKg: kg, source: WriteSource.manual);
  expect(r.success, isTrue, reason: 'seed $day');
}

Map<String, dynamic>? _trend([Map<String, dynamic>? base]) {
  final ctx = _b.enrichContextForQuery(_query, base ?? <String, dynamic>{});
  return ctx['weight_trend'] as Map<String, dynamic>?;
}

List<String> _entryDays(Map<String, dynamic> wt) => [
      for (final e in (wt['entries'] as List)) (e as Map)['date'] as String,
    ];

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await setUpHiveForTests();
    setTestClockTo(_clock);
  });

  tearDown(() async {
    resetTestClock();
    await tearDownHiveForTests(tempDir);
  });

  test('the test clock is not the real day', () {
    expect(istDateStr(nowWall()), _today);
    expect(istDateStr(DateTime.now()), isNot(_today));
    expect(_day(-89), _start);
  });

  test('shape and key order: change first, entries last', () async {
    await _log(_day(-20), 80.0);
    await _log(_day(-10), 79.0);
    await _log(_today, 78.6);
    final wt = _trend()!;
    expect(wt.keys.toList(), ['change', 'change_kg', 'since', 'entries']);
    expect(wt['change'], '−1.4 kg since ${_day(-20)}');
    expect(wt['change_kg'], -1.4);
    expect(wt['since'], _day(-20));
    expect(wt['entries'], [
      {'date': _day(-20), 'weight_kg': 80.0},
      {'date': _day(-10), 'weight_kg': 79.0},
      {'date': _today, 'weight_kg': 78.6},
    ]);
  });

  test('an anchor 200 days old is the start of the change', () async {
    await _log(_day(-200), 85.0);
    await _log(_day(-5), 82.0);
    final wt = _trend()!;
    expect(wt['change'], '−3.0 kg since ${_day(-200)}');
    expect(wt['since'], _day(-200));
    expect(_entryDays(wt), [_day(-5)],
        reason: 'the anchor is outside the period, so not an entry');
  });

  test('no anchor: first to last inside the period', () async {
    await _log(_day(-30), 70.0);
    await _log(_day(-1), 70.5);
    final wt = _trend()!;
    expect(wt['change'], '+0.5 kg since ${_day(-30)}');
    expect(wt['since'], _day(-30));
  });

  test('one weigh-in and nothing before it: entries only, no change', () async {
    await _log(_day(-3), 72.0);
    final wt = _trend()!;
    expect(wt.keys.toList(), ['entries']);
    expect(_entryDays(wt), [_day(-3)]);
  });

  test('no weigh-in in the period: weight_trend is absent', () async {
    await _log(_day(-120), 72.0);
    final ctx = _b.enrichContextForQuery(_query, <String, dynamic>{});
    expect(ctx.containsKey('weight_trend'), isFalse);
  });

  test('none at all: weight_trend is absent', () {
    final ctx = _b.enrichContextForQuery(_query, <String, dynamic>{});
    expect(ctx.containsKey('weight_trend'), isFalse);
  });

  test('a weigh-in dated after today is neither an entry nor the last',
      () async {
    await _log(_day(-10), 80.0);
    await _log(_today, 79.0);
    await _log(_day(2), 60.0);
    final wt = _trend()!;
    expect(_entryDays(wt), [_day(-10), _today]);
    expect(wt['change'], '−1.0 kg since ${_day(-10)}');
  });

  test('two rows on one day count once, the later write wins', () async {
    final hb = HiveService.instance.healthBox;
    await _log(_day(-8), 75.0);
    await hb.put('weight_a', {
      'type': 'weight_log',
      'date': _day(-2),
      'weight_kg': 74.0,
      'updated_at_ms': 1,
    });
    await hb.put('weight_b', {
      'type': 'weight_log',
      'date': _day(-2),
      'weight_kg': 73.5,
      'updated_at_ms': 2,
    });
    final wt = _trend()!;
    expect(wt['entries'], [
      {'date': _day(-8), 'weight_kg': 75.0},
      {'date': _day(-2), 'weight_kg': 73.5},
    ]);
    expect(wt['change'], '−1.5 kg since ${_day(-8)}');
  });

  test('boundary: today-89 is in the period, today-90 is the anchor',
      () async {
    await _log(_beforeStart, 90.0);
    await _log(_start, 89.0);
    await _log(_today, 88.0);
    final wt = _trend()!;
    expect(_entryDays(wt), [_start, _today]);
    expect(wt['since'], _beforeStart);
    expect(wt['change'], '−2.0 kg since $_beforeStart');
  });

  test('the period is IST days: 20:00 UTC is already tomorrow in IST',
      () async {
    final utc = DateTime.utc(2026, 11, 27, 20); // 01:30 IST on 11-28
    setTestClockTo(utc);
    expect(istDateStr(nowWall()), '2026-11-28');
    expect(istDateStr(nowWall()),
        isNot(nowWall().toUtc().toIso8601String().substring(0, 10)),
        reason: 'precondition: the IST day differs from the UTC day');
    await _log('2026-08-30', 70.0); // IST today-90: the anchor
    await _log('2026-08-31', 69.0); // IST today-89: the first entry
    await _log('2026-11-28', 68.0); // IST today
    final wt = _trend()!;
    expect(_entryDays(wt), ['2026-08-31', '2026-11-28']);
    expect(wt['since'], '2026-08-30');
    expect(wt['change'], '−2.0 kg since 2026-08-30');
  });

  test('the branch runs only on a historical weight question (B-pass A-F1)',
      () async {
    await _log(_day(-10), 80.0);
    await _log(_today, 79.0);
    for (final q in ['what is my weight', 'how is my sleep this week']) {
      final ctx = _b.enrichContextForQuery(q, <String, dynamic>{});
      expect(ctx.containsKey('weight_trend'), isFalse, reason: q);
    }
    expect(_trend(), isNotNull, reason: 'the control question still builds it');
  });

  test('a non-finite weight is dropped; a timed date counts as its day '
      '(B-pass A-F2)', () async {
    final hb = HiveService.instance.healthBox;
    await _log(_day(-20), 81.0);
    await hb.put('weight_nan',
        {'type': 'weight_log', 'date': _day(-15), 'weight_kg': double.nan});
    await hb.put('weight_timed', {
      'type': 'weight_log',
      'date': '${_day(-7)}T09:00:00',
      'weight_kg': 80.0,
    });
    final wt = _trend()!;
    expect(_entryDays(wt), [_day(-20), _day(-7)]);
    expect(wt['change'], '−1.0 kg since ${_day(-20)}');
    expect(() => jsonEncode(wt), returnsNormally);
  });

  test('just before IST midnight the period is still that IST day (B-pass A-F3)',
      () async {
    setTestClockTo(DateTime.utc(2026, 11, 27, 18, 29)); // 23:59 IST on 11-27
    expect(istDateStr(nowWall()), _today);
    await _log(_beforeStart, 90.0);
    await _log(_start, 89.0);
    await _log(_today, 88.0);
    await _log('2026-11-28', 87.0); // tomorrow in IST
    final wt = _trend()!;
    expect(_entryDays(wt), [_start, _today]);
    expect(wt['since'], _beforeStart);
  });

  test('a forced trim drops the weigh-ins and keeps the change', () async {
    for (var i = 89; i >= 0; i--) {
      await _log(_day(-i), 80.0 - i * 0.01);
    }
    await _log(_day(-150), 82.0); // anchor
    final full = _trend()!;
    expect(full['change'], isNotNull);
    // Pad ONLY with keep keys, so weight_trend is the largest non-keep key and
    // the one the trim halves.
    final pad = 'x' * 3000;
    final base = <String, dynamic>{
      'profile': {'pad': pad},
      'progress': {'pad': pad},
      'today_workout': {'pad': pad},
    };
    final untrimmed = <String, dynamic>{...base, 'weight_trend': full};
    expect(jsonEncode(untrimmed).length, greaterThan(9500),
        reason: 'precondition: over the 9500 enrich budget');
    final ctx = _b.enrichContextForQuery(_query, Map.of(base));
    final nonKeep = {
      for (final e in untrimmed.entries)
        if (!AiSnapshotBuilder.trimKeepKeys.contains(e.key))
          e.key: jsonEncode(e.value).length,
    };
    final biggest =
        nonKeep.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
    expect(biggest, 'weight_trend',
        reason: 'precondition: weight_trend is the largest non-keep key');
    final wt = ctx['weight_trend'] as Map;
    expect(wt.containsKey('entries'), isFalse);
    expect(wt['change'], full['change']);
    expect(wt['change_kg'], full['change_kg']);
    expect(jsonEncode(ctx).length, lessThanOrEqualTo(9500));
  });

  test('a second halving still keeps the change (synthetic, long change)', () {
    final snap = <String, dynamic>{
      'profile': {'pad': 'x' * 400},
      'weight_trend': {
        'change': 'c' * 300,
        'change_kg': -1.4,
        'since': '2026-01-01',
        'entries': [
          for (var i = 0; i < 40; i++) {'date': '2026-11-01', 'weight_kg': 80.0},
        ],
      },
    };
    // A budget that the one-key map fits and the two-key map does not.
    final budget = jsonEncode({
      'profile': snap['profile'],
      'weight_trend': {'change': 'c' * 300},
    }).length;
    expect(
        jsonEncode({
          'profile': snap['profile'],
          'weight_trend': {'change': 'c' * 300, 'change_kg': -1.4},
        }).length,
        greaterThan(budget));
    final out = AiSnapshotBuilder.trimSnapshotToBudget(snap, budget: budget);
    final wt = out['weight_trend'] as Map;
    expect(wt.keys.toList(), ['change'],
        reason: '4 keys -> 2 -> 1: the change is the key that is left');
  });
}
