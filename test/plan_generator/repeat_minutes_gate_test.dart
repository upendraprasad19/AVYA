@Timeout(Duration(minutes: 20))
library;

// Unit 2D (OI-453, plan docs/plans/2026-11-15-generator-step2d-repeat-minutes.md §3): a repeat phase at more minutes
// keeps every pinned row with its sets in all four weeks and appends only library isolations, within the level's
// exercise count and the plain day budget. Harness and assertions: test/helpers/repeat_minutes_gate_lib.dart.

import 'package:flutter_test/flutter_test.dart';

import '../helpers/injury_floor_sweep_lib.dart';
import '../helpers/repeat_minutes_gate_lib.dart';

/// (personas, fresh, measured, gained, extra rows, extra sets, extra seconds) per 'm1->m2|tier', measured on the 2D
/// tree (2026-11-15). Pinned exactly: a change in reach is a change to review.
const _expected = <String, (int, int, int, int, int, int, int)>{
  // Library v32 (2026-12-05, docs/plans/2026-12-05-media-codex-v32.md; library data only, no plan-engine code change):
  // E282 / E283 left every automatic pick and E254 joined the core list, so three bodyweight blocks re-pinned from the
  // CI run on 923eb8b50: 30->45 was (48, 0, 48, 40, 131, 361, 25551), 30->60 (48, 7, 41, 41, 343, 977, 67594), 45->60
  // (48, 7, 41, 7, 17, 35, 2716). 0 invariant failures.
  // Unit 2E (2026-11-15): three blocks re-pinned. Phase 1 at 30 minutes now holds the arm row in its arm-residue plans,
  // so the repeat pins it and has one fewer isolation left to append. With the 2E seam off
  // (`SessionSetAllocator.debugArmSwap`) the three blocks measured exactly the 2D values: 30->45 bodyweight
  // (48, 0, 48, 41, 128, 358, 25223), 30->60 bodyweight (48, 7, 41, 41, 350, 997, 68916), 30->60 home_dumbbells
  // (48, 7, 41, 41, 305, 920, 57902). 0 invariant failures either way.
  // Unit 3A (2026-11-15): 14 blocks re-pinned on the 2E tree (60->90 basic_gym / full_gym unchanged). The goal's Cut /
  // Maintain bands (and the d65 day floor) change both phases' plans, so the reach moves both ways. With the goal
  // training switched off everywhere and d65 reverted, the 2E table (before this re-pin) measured back exactly. 0
  // invariant failures.
  '30->45|bodyweight': (48, 0, 48, 43, 133, 365, 26871),
  '30->45|home_dumbbells': (48, 0, 48, 33, 121, 341, 20974),
  '30->45|basic_gym': (48, 0, 48, 24, 68, 202, 12867),
  '30->45|full_gym': (48, 0, 48, 29, 74, 220, 13638),
  '30->60|bodyweight': (48, 7, 41, 41, 368, 1037, 72946),
  '30->60|home_dumbbells': (48, 7, 41, 41, 295, 881, 55741),
  '30->60|basic_gym': (48, 7, 41, 41, 249, 679, 42780),
  '30->60|full_gym': (48, 7, 41, 41, 240, 682, 42339),
  '45->60|bodyweight': (48, 7, 41, 6, 12, 25, 2202),
  '45->60|home_dumbbells': (48, 7, 41, 7, 18, 47, 3446),
  '45->60|basic_gym': (48, 7, 41, 1, 2, 4, 257),
  '45->60|full_gym': (48, 7, 41, 2, 3, 7, 660),
  '60->90|bodyweight': (48, 0, 48, 4, 8, 27, 1612),
  '60->90|home_dumbbells': (48, 0, 48, 7, 12, 37, 2675),
  '60->90|basic_gym': (48, 0, 48, 1, 1, 2, 0),
  '60->90|full_gym': (48, 0, 48, 2, 2, 5, 403),
};

void main() {
  final h = SweepHarness.install();
  for (final pair in kRepeatMinutePairs) {
    for (final tier in kSweepTiers) {
      final key = '${pair.$1}->${pair.$2}|$tier';
      test('repeat at more minutes [$key]: pins and their sets survive, extras fit', () {
        final t = runRepeatMinutes(h, pair, tier);
        // ignore: avoid_print
        print('REPEAT2D $key ${t.tuple}');
        expect(t.failures.take(10).toList(), isEmpty, reason: '${t.failures.length} failures');
        expect(t.gained, greaterThan(0), reason: 'no persona gained an accessory: the step never ran');
        expect(t.tuple, _expected[key], reason: 'measured reach changed');
      });
    }
  }
}
