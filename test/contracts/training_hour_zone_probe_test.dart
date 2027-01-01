// AS1c1 (OI-704): the proof that the hour of a stored completion no longer
// follows the DEVICE time zone.
//
// No test inside an IST process can give that proof: there the old code
// (`toLocal().hour`) and the IST rule agree by construction. So this file runs
// the pure rule in child `dart` processes set to three other zones and
// requires the same IST hours from each, and runs the replaced body
// (`--base`) there too and requires it to DIFFER, which shows the probe can
// see the defect.
//
// Plan: docs/plans/athlete-state-as1c1.md (T2z). The probe:
// test/fixtures/training_hour_zone_probe.dart.
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/spawn.dart';

const _probe = 'test/fixtures/training_hour_zone_probe.dart';

/// The IST hours of the probe's rows, worked by hand from its comments.
const _istZoned = '20,23,0,5,4';
const _asWritten = '19,6';
const _istWalk = '20,19,0,5';

/// zone -> its offset in minutes at 2026-12-01 12:00 local.
const _zones = <String, int>{
  'Asia/Tokyo': 540,
  'UTC': 0,
  'America/New_York': -300,
};

Future<Map<String, String>> _run(String zone, {bool base = false}) async {
  final res = await runSpawnAsync(
    dartBin(),
    ['run', _probe, if (base) '--base'],
    why: 'training-hour zone probe under TZ=$zone${base ? ' (base body)' : ''}',
    extraEnv: {'TZ': zone},
  ).timeout(const Duration(seconds: 60));
  expect(res.exitCode, 0, reason: 'stderr: ${res.stderr}');
  // `dart run` may print a build line before the probe's first line on the
  // same line, so each item is found by its key, not by line start.
  final out = <String, String>{};
  for (final m in RegExp(r'(offset|zoned|nozone|walk)=([-0-9,]*)')
      .allMatches(res.stdout as String)) {
    out[m.group(1)!] = m.group(2)!;
  }
  expect(out.keys.toSet(), {'offset', 'zoned', 'nozone', 'walk'},
      reason: 'probe output: ${res.stdout}');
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
    test('under TZ=$zone the rule gives the IST hours', () async {
      final got = await _run(zone);
      // The child really is in that zone (a child that ignored TZ fails here).
      expect(got['offset'], '${entry.value}', reason: 'child zone');
      expect(got['zoned'], _istZoned);
      expect(got['nozone'], _asWritten);
      expect(got['walk'], _istWalk);
    }, skip: skip);

    test('under TZ=$zone the body it replaced gives other hours', () async {
      final got = await _run(zone, base: true);
      expect(got['offset'], '${entry.value}', reason: 'child zone');
      // Every instant's hour moved with the zone: the defect, seen.
      final base = got['zoned']!.split(',');
      final ist = _istZoned.split(',');
      expect(base.length, ist.length);
      for (var i = 0; i < ist.length; i++) {
        expect(base[i], isNot(ist[i]), reason: 'row $i under $zone');
      }
      expect(got['walk'], isNot(_istWalk));
      // A value stored with no zone never followed the device zone.
      expect(got['nozone'], _asWritten);
    }, skip: skip);
  }

  test('the hand-worked IST hours are the ones an IST child prints', () async {
    final got = await _run('Asia/Kolkata');
    expect(got['offset'], '330');
    expect(got['zoned'], _istZoned);
    expect(got['nozone'], _asWritten);
    expect(got['walk'], _istWalk);
    // In IST the replaced body agrees: why no in-process test can prove the fix.
    final base = await _run('Asia/Kolkata', base: true);
    expect(base['zoned'], _istZoned);
    expect(base['walk'], _istWalk);
  }, skip: skip);
}
