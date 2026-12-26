// AS4a-3: the one reader of the stored burn correction. Plan
// docs/plans/athlete-state-as4a3-burn-correction-input.md, D1.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/bmr_calculator.dart';
import 'package:icanbefitter/core/utils/burn_correction_rule.dart';

const _basis = 'desk_job|light|mifflin';

void main() {
  test('the stored pair, and every damaged value is none', () {
    final read = storedBurnCorrection(-10, _basis)!;
    expect((read.pct, read.lifestyle, read.activityLevel, read.katch),
        (-10, 'desk_job', 'light', false));
    expect(read.basis, _basis);
    expect(storedBurnCorrection(5, 'lightly_active|very_active|katch')!.katch,
        isTrue);
    // Numbers a JSON or an older client can bring.
    expect(storedBurnCorrection(7.6, _basis)!.pct, 8);
    expect(storedBurnCorrection(20.4, _basis)!.pct, 20);
    expect(storedBurnCorrection(-20.0, _basis)!.pct, -20);
    for (final pct in <Object?>[
      null, 'ten', '10', true, 0, 0.4, -0.4, 20.6, 21, -21, -300, //
      double.nan, double.infinity, double.negativeInfinity,
    ]) {
      expect(storedBurnCorrection(pct, _basis), isNull, reason: '$pct');
    }
    for (final basis in <Object?>[
      null, 3, '', 'desk_job', 'desk_job|light', 'desk_job|light|mifflin|x', //
      'desk_job|heavy|mifflin', 'desk_job||mifflin', 'desk_job|light|',
      'desk_job|light|harris', 'desk_job|Light|mifflin',
    ]) {
      expect(storedBurnCorrection(5, basis), isNull, reason: '$basis');
    }
    for (final level in BmrCalculator.activityMultipliers.keys) {
      expect(storedBurnCorrection(5, '|$level|katch')!.lifestyle, '',
          reason: 'a profile without a job answer');
    }
    // The column holds 60: a job answer of any length can come from the server.
    String long(int job) => '${'x' * job}|light|mifflin';
    expect(long(46).length, kBurnCorrectionBasisMaxLength);
    expect(storedBurnCorrection(5, long(46)), isNotNull);
    expect(storedBurnCorrection(5, long(47)), isNull);
  });

  test('it counts while the job answer is the one it was learned on', () {
    final desk = storedBurnCorrection(-10, _basis);
    expect(burnCorrectionInForce(desk, lifestyle: 'desk_job'), desk);
    for (final other in <Object?>[
      'lightly_active', 'very_active_job', '', null, 'from the chat', 7, //
    ]) {
      expect(burnCorrectionInForce(desk, lifestyle: other), isNull,
          reason: '$other');
    }
    final none = storedBurnCorrection(-10, '|light|mifflin');
    expect(burnCorrectionInForce(none, lifestyle: null), none);
    expect(burnCorrectionInForce(none, lifestyle: ''), none);
    expect(burnCorrectionInForce(none, lifestyle: 'desk_job'), isNull);
    expect(burnCorrectionInForce(null, lifestyle: null), isNull);
  });

  test('whether a profile holds one: at rest too, a 0 and a damaged one not', () {
    Map<String, Object?> of(Object? pct, [Object? basis = _basis]) => {
          'lifestyle_activity': 'on_feet',
          'burn_correction_pct': pct,
          'burn_correction_basis': basis,
        };
    expect(hasBurnCorrection(of(-10)), isTrue, reason: 'learned at a desk');
    expect(hasBurnCorrection({...of(5), 'lifestyle_activity': 'desk_job'}),
        isTrue);
    for (final none in [
      const <String, Object?>{},
      of(0),
      of(25),
      of(null),
      of(-10, null),
      of(-10, 'desk_job|heavy|mifflin'),
      of(-10, '${'x' * 50}|light|mifflin'),
    ]) {
      expect(hasBurnCorrection(none), isFalse, reason: '$none');
    }
  });

  test('the push: a 0 goes, a number goes with its basis, the rest stays home',
      () {
    Map<String, Object> push(Object? pct, [Object? basis]) =>
        burnCorrectionPushEntries({
          'burn_correction_pct': ?pct,
          'burn_correction_basis': ?basis,
        });
    expect(push(null), isEmpty);
    expect(push(null, _basis), isEmpty);
    expect(push(-10, _basis),
        {'burn_correction_pct': -10, 'burn_correction_basis': _basis});
    expect(push(7.6, _basis),
        {'burn_correction_pct': 8, 'burn_correction_basis': _basis});
    expect(push(0), {'burn_correction_pct': 0});
    expect(push(0, _basis), {'burn_correction_pct': 0});
    // Without a basis the cloud would set it beside an older one.
    expect(push(-10), isEmpty);
    expect(push(-10, 'desk_job|heavy|mifflin'), isEmpty);
    expect(push(-21, _basis), isEmpty);
    expect(push('ten', _basis), isEmpty);
    // One the CHECK refuses would take the whole profile row down with it.
    expect(push(-10, '${'x' * 50}|light|mifflin'), isEmpty);
  });
}
