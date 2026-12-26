// AS1b (OI-703), design "plan must" item (6): `recentWeighInKgs` is NOT routed
// through the one weigh-in list (`deviceWeighIns`), because the two admit
// different rows. This test is the proof of that difference: if it ever fails
// because the two rules were made the same, re-open the routing decision
// (docs/architecture/athlete-state.md, the weight trend row).
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/weight_change.dart';
import 'package:icanbefitter/features/profile/services/weigh_in_target_refresh.dart';

void main() {
  const today = '2026-12-19';
  final box = <dynamic, dynamic>{
    'weight_2026-12-18': {
      'type': 'weight_log',
      'date': '2026-12-18',
      'weight_kg': 80.0,
    },
    // No `type`: the one list admits it (it carries a weight), the 7-day
    // target-refresh window does not.
    'weight_2026-12-17': {'date': '2026-12-17', 'weight_kg': 81.0},
    // Above 500 kg: the one list has no upper cap, the window has.
    'weight_2026-12-16': {
      'type': 'weight_log',
      'date': '2026-12-16',
      'weight_kg': 600.0,
    },
  };

  test('the one weigh-in list and the 7-day refresh window admit different rows',
      () {
    final all = [for (final (_, kg) in deviceWeighIns(box)) kg]..sort();
    final window = recentWeighInKgs(box.entries, today)..sort();
    expect(all, [80.0, 81.0, 600.0]);
    expect(window, [80.0]);
  });

  test('on rows both admit, they agree', () {
    final plain = <dynamic, dynamic>{
      for (final e in box.entries)
        if (e.key == 'weight_2026-12-18') e.key: e.value,
    };
    expect([for (final (_, kg) in deviceWeighIns(plain)) kg],
        recentWeighInKgs(plain.entries, today));
  });
}
