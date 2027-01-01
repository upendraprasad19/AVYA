// AS1c pattern (OI-719): the usual training weekdays are the same in every
// device time zone.
//
// The rule does its day arithmetic on UTC calendar dates. Written on LOCAL
// dates it would be wrong only where a day is 23 or 25 hours long, which no
// IST or UTC process (the VPS, CI) can show. So this file runs the pure rule
// in child `dart` processes under four zones and requires the same literal
// answer from each, and runs the same rule written on local dates (`--base`)
// and requires THAT to differ under the two daylight-saving zones, which
// shows the probe can see the slip.
//
// Plan: docs/plans/athlete-state-as1c-pattern.md (T1z). The probe:
// test/fixtures/training_pattern_zone_probe.dart.
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/spawn.dart';

const _probe = 'test/fixtures/training_pattern_zone_probe.dart';

/// The rule's answer for the probe's history, worked by hand from its
/// comments: 9 of the 10 days are in the window (2026-09-25 is the day
/// before it); Sundays 4 of 8 (the tie: usual), Mondays 2 of 8 and Saturdays
/// 2 of 8 (not), Friday once.
const _pattern = '2026-09-26..2026-11-20 span 56 sessions 9 '
    'by [1:2 5:1 6:2 7:4] usual [7] medium';

/// zone -> its offset in minutes at 2026-12-01 12:00 local.
const _zones = <String, int>{
  'Asia/Kolkata': 330,
  'UTC': 0,
  'America/New_York': -300,
  'Pacific/Auckland': 780,
};

/// The zones whose window holds a daylight-saving change: there the
/// local-date form goes wrong (measured at the build: New York loses the
/// window's first day, Auckland a day of the span).
const _dstZones = {'America/New_York', 'Pacific/Auckland'};

Future<Map<String, String>> _run(String zone, {bool base = false}) async {
  final res = await runSpawnAsync(
    dartBin(),
    ['run', _probe, if (base) '--base'],
    why: 'training-pattern zone probe under TZ=$zone'
        '${base ? ' (local-date form)' : ''}',
    extraEnv: {'TZ': zone},
  ).timeout(const Duration(seconds: 60));
  expect(res.exitCode, 0, reason: 'stderr: ${res.stderr}');
  // `dart run` may print a build line before the probe's first line on the
  // same line, so each item is found by its key, not by line start.
  final text = res.stdout as String;
  final out = <String, String>{
    for (final m in RegExp(r'(offset|pattern)=([^\r\n]*)').allMatches(text))
      m.group(1)!: m.group(2)!,
  };
  expect(out.keys.toSet(), {'offset', 'pattern'}, reason: 'probe output: $text');
  return out;
}

void main() {
  // A Windows Dart runtime ignores an IANA TZ value (diagnose d0b7e4), so the
  // children could not be put in another zone there. Linux and macOS run it.
  final skip = Platform.isWindows
      ? 'a Windows Dart runtime ignores an IANA TZ (diagnose d0b7e4)'
      : null;

  for (final entry in _zones.entries) {
    final zone = entry.key;
    test('under TZ=$zone the rule gives the one answer', () async {
      final got = await _run(zone);
      // The child really is in that zone (a child that ignored TZ fails here).
      expect(got['offset'], '${entry.value}', reason: 'child zone');
      expect(got['pattern'], _pattern);
    }, skip: skip);

    test(
        'under TZ=$zone the local-date form '
        '${_dstZones.contains(zone) ? 'gives another answer' : 'agrees'}',
        () async {
      final got = await _run(zone, base: true);
      expect(got['offset'], '${entry.value}', reason: 'child zone');
      if (_dstZones.contains(zone)) {
        expect(got['pattern'], isNot(_pattern),
            reason: 'the probe cannot see local-date arithmetic in $zone');
      } else {
        // No daylight saving: the two forms agree, which is why a test in an
        // IST or UTC process proves nothing about this.
        expect(got['pattern'], _pattern);
      }
    }, skip: skip);
  }

  test('the daylight-saving zones are among the zones run', () {
    expect(_zones.keys.toSet().containsAll(_dstZones), isTrue);
    expect(_dstZones.length, 2);
  });
}
