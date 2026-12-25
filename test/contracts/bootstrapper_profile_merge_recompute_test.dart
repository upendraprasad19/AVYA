// goal-change-targets B2b (pure): the first-sign-in merge recomputes the derived targets when the
// merge changed a derivation input, on a NON-EMPTY local profile only, and fails open.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/services/profile_cloud_merge.dart';
import 'package:icanbefitter/features/profile/services/profile_target_recompute.dart';

Map<String, dynamic> _inputs(double kg) => {
      'current_weight_kg': kg,
      'height_cm': 178.0,
      'date_of_birth': '1995-06-15',
      'gender': 'male',
      'primary_goal': 'lose_fat',
      'lifestyle_activity': 'moderately_active',
      'days_per_week': 4,
      'pace_preference': 'balanced',
      'target_weight_kg': 70.0,
    };

final _now = DateTime(2026, 11, 18);

Map<String, dynamic> _merge(
  Map<String, dynamic>? existing,
  Map<String, dynamic> cloud, {
  bool recomputeDisabled = false,
  bool bodyFatOff = false,
  bool goalStampOn = false,
}) =>
    mergeCloudProfileWithTargets(
      existing: existing,
      cloud: cloud,
      now: _now,
      bodyFatCalcDisabled: bodyFatOff,
      recomputeDisabled: recomputeDisabled,
      goalStampOn: goalStampOn,
    );

void main() {
  final local = {..._inputs(80), 'daily_calories': 2111, 'protein_grams': 150};
  final cloud = {..._inputs(74), 'daily_calories': 2111, 'protein_grams': 150};

  test('local data plus a cloud weight recomputes the targets and writes the basis', () {
    final m = _merge(local, cloud);
    expect(m['current_weight_kg'], 74);
    expect(m[kTargetsBasisWeightKey], 74.0);
    expect(m['daily_calories'], isNot(2111));
  });

  test('a null or empty local profile keeps the cloud targets verbatim', () {
    for (final existing in <Map<String, dynamic>?>[null, <String, dynamic>{}]) {
      final m = _merge(existing, cloud);
      expect(m['daily_calories'], 2111, reason: 'existing=$existing');
      expect(m.containsKey(kTargetsBasisWeightKey), isFalse);
    }
  });

  test('no input change -> no recompute (the body-fat healer lock)', () {
    final m = _merge(local, {...local});
    expect(m['daily_calories'], 2111);
    expect(m.containsKey(kTargetsBasisWeightKey), isFalse);
  });

  test('either kill switch: recompute disabled leaves the plain merge', () {
    final m = _merge(local, cloud, recomputeDisabled: true);
    expect(m['daily_calories'], 2111);
    expect(m['current_weight_kg'], 74);
  });

  test('a local map of stray keys only (id, email, a view setting) is a fresh device', () {
    final m = _merge({'id': 'u', 'email': 'a@b.c', 'diet_serving_view': 'grams'}, cloud);
    expect(m['daily_calories'], 2111);
    expect(m.containsKey(kTargetsBasisWeightKey), isFalse);
  });

  test('an ISO-timestamp date of birth against the cloud YYYY-MM-DD is no change', () {
    final isoLocal = {...local, 'date_of_birth': '1995-06-15T00:00:00.000'};
    final m = _merge(isoLocal, {...local});
    expect(m['daily_calories'], 2111);
    expect(m.containsKey(kTargetsBasisWeightKey), isFalse);
  });

  test('the body-fat switch reaches the merge recompute', () {
    final withFat = {...local, 'body_fat_percent': 24.0};
    final cloudFat = {...cloud, 'body_fat_percent': 24.0};
    final on = _merge(withFat, cloudFat);
    final off = _merge(withFat, cloudFat, bodyFatOff: true);
    expect(on['daily_calories'], isNot(off['daily_calories']));
  });

  // AS6d-2 (OI-306).
  test('the day the goal last changed: the later one with the flag, the local one without', () {
    const mine = '2026-11-01T06:00:00.000Z';
    const later = '2026-11-02T06:00:00+00:00';
    String? merged(String? local_, String? cloud_, {required bool on, bool same = true}) => _merge(
          {...local, if (local_ != null) 'goal_changed_at': local_},
          {...(same ? local : cloud), 'goal_changed_at': cloud_},
          goalStampOn: on,
        )['goal_changed_at'] as String?;
    for (final same in [true, false]) {
      expect(merged(mine, later, on: true, same: same), '2026-11-02T06:00:00.000Z');
      expect(merged(null, later, on: true, same: same), '2026-11-02T06:00:00.000Z');
      expect(merged(mine, '2026-10-01T00:00:00+00:00', on: true, same: same), mine);
      expect(merged(mine, null, on: true, same: same), mine);
      expect(merged(mine, later, on: false, same: same), mine);
      expect(merged(null, later, on: false, same: same), isNull);
    }
    expect(_merge(null, {...cloud, 'goal_changed_at': later}, goalStampOn: true)['goal_changed_at'], '2026-11-02T06:00:00.000Z');
    expect(_merge(null, {...cloud, 'goal_changed_at': later}).containsKey('goal_changed_at'), isFalse);
  });

  test('cloud nulls never erase a local value', () {
    final m = _merge(local, {..._inputs(80), 'height_cm': null});
    expect(m['height_cm'], 178.0);
  });

  test('a null overlay (incomplete profile) leaves the map as merged', () {
    final m = _merge({'current_weight_kg': 80.0, 'primary_goal': 'lose_fat'},
        {'current_weight_kg': 74.0});
    expect(m['current_weight_kg'], 74.0);
    expect(m.containsKey('daily_calories'), isFalse);
  });

  test('a String height_cm still produces the plain merge (fail-open)', () {
    final broken = {...local, 'height_cm': '178'};
    final m = _merge(broken, {..._inputs(74), 'height_cm': '178'});
    expect(m['current_weight_kg'], 74);
    expect(m['daily_calories'], 2111);
  });

  group('a burn correction (AS4a-3)', () {
    // The phone: the pair and its numbers, worked out on 80 kg.
    final phone = {
      ..._inputs(80),
      'burn_correction_pct': -10,
      'burn_correction_basis': 'moderately_active|moderate|mifflin',
    };
    final corrected = {
      ...phone,
      ...recomputeDerivedTargets(phone, now: _now)!,
    };
    // A device that does not know it pushed the formula's calories beside it.
    final formula = recomputeDerivedTargets(_inputs(80), now: _now)!;
    final cloudRow = {
      ...phone,
      for (final k in correctedTargetKeys) k: formula[k],
    };

    test('no answer changed: the phone keeps its six numbers and nothing else',
        () {
      expect(corrected['daily_calories'], isNot(formula['daily_calories']));
      final m = _merge(corrected, {...cloudRow, 'city': 'Pune', 'bmr': 1});
      for (final k in correctedTargetKeys) {
        expect(m[k], corrected[k], reason: k);
      }
      expect((m['city'], m['bmr']), ('Pune', 1));
    });

    test('a number the phone lacks is taken', () {
      final m = _merge({...corrected}..remove('fat_grams'), cloudRow);
      expect(m['fat_grams'], formula['fat_grams']);
      expect(m['daily_calories'], corrected['daily_calories']);
    });

    test('an answer changed: worked out anew, with the correction', () {
      final m = _merge(corrected, {...cloudRow, 'current_weight_kg': 74.0});
      expect(m['daily_calories'],
          recomputeDerivedTargets({...phone, 'current_weight_kg': 74.0},
              now: _now)!['daily_calories']);
    });

    test('at rest (another job answer on both sides), without one, or with the '
        'recompute off: the cloud\'s numbers', () {
      const other = {'lifestyle_activity': 'desk_job'};
      expect(_merge({...corrected, ...other}, {...cloudRow, ...other})
          ['daily_calories'], formula['daily_calories']);
      const none = {'burn_correction_pct': 0};
      expect(_merge({...corrected, ...none}, {...cloudRow, ...none})
          ['daily_calories'], formula['daily_calories']);
      expect(_merge(corrected, cloudRow, recomputeDisabled: true)
          ['daily_calories'], formula['daily_calories']);
    });
  });
}
