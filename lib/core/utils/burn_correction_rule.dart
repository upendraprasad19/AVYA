// AS4a-3 (OI-706), plan docs/plans/athlete-state-as4a3-burn-correction-input.md:
// how far this user's burn lies from the formula, as they accepted it, and the
// answers that was learned on. The one place that reads the two stored values.
// Pure: no Hive, no clock. The calorie formula applies it (`targetsFor`,
// target_inputs.dart); the push, both merges and the setter ask here.

import 'package:icanbefitter/core/utils/bmr_calculator.dart';

const String kBurnCorrectionPctKey = 'burn_correction_pct';
const String kBurnCorrectionBasisKey = 'burn_correction_basis';

/// The most a correction can move the formula's burn, in percent either way.
/// The database holds the same bound (CHECK on `user_profile`).
const int kBurnCorrectionMaxPct = 20;

/// The longest basis the column holds (its CHECK). The job answer in it can be
/// any text: the coach's extraction writes that column on the server.
const int kBurnCorrectionBasisMaxLength = 60;

const String _katch = 'katch';
const String _mifflin = 'mifflin';

/// A correction and what the formula was given when it was learned.
class BurnCorrection {
  const BurnCorrection({
    required this.pct,
    required this.lifestyle,
    required this.activityLevel,
    required this.katch,
  });

  /// Percent of the formula's burn: -20 to 20, never 0.
  final int pct;

  /// The job answer; empty for a profile without one. Compared, never looked up.
  final String lifestyle;

  /// A key of [BmrCalculator.activityMultipliers].
  final String activityLevel;

  /// Whether a body fat value was used.
  final bool katch;

  /// The value of [kBurnCorrectionBasisKey].
  String get basis => burnCorrectionBasis(
      lifestyle: lifestyle, activityLevel: activityLevel, katch: katch);

  @override
  bool operator ==(Object other) =>
      other is BurnCorrection && other.pct == pct && other.basis == basis;

  @override
  int get hashCode => Object.hash(pct, basis);

  @override
  String toString() => 'BurnCorrection($pct%, $basis)';
}

String burnCorrectionBasis({
  required String? lifestyle,
  required String activityLevel,
  required bool katch,
}) =>
    '${lifestyle ?? ''}|$activityLevel|${katch ? _katch : _mifflin}';

/// [pct] as the whole number the app stores, or null for anything else.
int? burnCorrectionPctOf(Object? pct) {
  if (pct is! num || !pct.isFinite) return null;
  final whole = pct.round();
  return whole.abs() <= kBurnCorrectionMaxPct ? whole : null;
}

/// The stored pair; null for none. 0 is none ("back to the formula"), and so is
/// a damaged value: it must not stop the whole derivation. A basis longer than
/// the column takes is damaged too: the server would refuse the whole profile.
BurnCorrection? storedBurnCorrection(Object? pct, Object? basis) {
  final whole = burnCorrectionPctOf(pct);
  if (whole == null || whole == 0 || basis is! String) return null;
  if (basis.length > kBurnCorrectionBasisMaxLength) return null;
  final parts = basis.split('|');
  if (parts.length != 3) return null;
  final [lifestyle, level, base] = parts;
  if (!BmrCalculator.activityMultipliers.containsKey(level)) return null;
  if (base != _katch && base != _mifflin) return null;
  return BurnCorrection(
      pct: whole,
      lifestyle: lifestyle,
      activityLevel: level,
      katch: base == _katch);
}

/// [stored] while the job answer is the one it was learned on. With another
/// answer it rests, and counts again when that answer is back.
BurnCorrection? burnCorrectionInForce(BurnCorrection? stored,
        {required Object? lifestyle}) =>
    stored != null && stored.lifestyle == (lifestyle ?? '') ? stored : null;

BurnCorrection? _of(Map<dynamic, dynamic> profile) => storedBurnCorrection(
    profile[kBurnCorrectionPctKey], profile[kBurnCorrectionBasisKey]);

/// Whether [profile] holds a correction, in force or at rest.
bool hasBurnCorrection(Map<dynamic, dynamic> profile) => _of(profile) != null;

/// Whether two profiles hold another correction. Absent, 0 and a damaged value
/// are one, and the basis of a 0 says nothing.
bool burnCorrectionDiffers(
        Map<dynamic, dynamic> before, Map<dynamic, dynamic> after) =>
    _of(before) != _of(after);

/// The two columns of the profile push: a 0 goes too (a cloud null would not
/// undo an older number), a number only with a basis the reader accepts.
Map<String, Object> burnCorrectionPushEntries(Map<dynamic, dynamic> profile) {
  if (burnCorrectionPctOf(profile[kBurnCorrectionPctKey]) == 0) {
    return const {kBurnCorrectionPctKey: 0};
  }
  final stored = _of(profile);
  return stored == null
      ? const {}
      : {
          kBurnCorrectionPctKey: stored.pct,
          kBurnCorrectionBasisKey: stored.basis,
        };
}
