// OI-776: who is asked for the step sync again after a new install.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/services/health_sync_lapsed.dart';

Map<String, Object?> _row(String date,
        {String source = 'health_connect', String type = 'step_log'}) =>
    {'type': type, 'date': date, 'steps': 4000, 'source': source};

bool _ask(Iterable<dynamic> rows,
        {Object? stored, bool turnedOff = false, String today = '2026-12-27'}) =>
    healthSyncLapsed(
        stored: stored, turnedOff: turnedOff, healthRows: rows, todayKey: today);

void main() {
  test('turned off on this phone by this account: left alone', () {
    expect(_ask([_row('2026-12-27')], turnedOff: true), isFalse);
  });

  test('a count from the phone in the last 30 days, and a switch nobody touched here', () {
    expect(_ask([_row('2026-12-16')]), isTrue);
    expect(_ask([_row('2026-12-27')]), isTrue);
    expect(_ask([_row('2026-11-27')]), isTrue, reason: 'thirty days back');
    expect(_ask([_row('2026-11-26')]), isFalse, reason: 'thirty-one');
  });

  test('the switch of this phone decides, on or off', () {
    expect(_ask([_row('2026-12-16')], stored: false), isFalse);
    expect(_ask([_row('2026-12-16')], stored: true), isFalse);
  });

  test('typed steps, another kind of row and broken rows ask nobody', () {
    expect(_ask([_row('2026-12-16', source: 'manual')]), isFalse);
    expect(_ask([_row('2026-12-16', type: 'weight')]), isFalse);
    expect(_ask([_row('2026-12-16')..remove('date')]), isFalse);
    expect(_ask([4000, 'x', null]), isFalse);
    expect(_ask(const []), isFalse);
    expect(_ask([4000, _row('2026-11-01'), _row('2026-12-16')]), isTrue);
  });

  test('a day that is no day asks nobody', () {
    expect(_ask([_row('2026-12-16')], today: ''), isFalse);
  });
}
