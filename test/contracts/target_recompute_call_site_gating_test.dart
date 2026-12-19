// AS1a (OI-702): the call-site gating around the target derivation.
//
// test/contracts/target_inputs_characterisation_test.dart pins what the two
// profile-based derivations RETURN. This file pins what their callers hand
// them, which a refactor of the derivation must not move:
//   - every caller of recomputeDerivedTargets passes the body-fat kill switch;
//   - both onboarding sites read the switch and route body fat through the
//     shared selector;
//   - the screen fallback takes no switch (a recorded difference between the
//     sites, owned by its own OI, not changed by OI-702).
// The restore path's `derivedTargetInputsChanged` gate, its ordering and its
// kill switch are pinned by profile_target_recompute_test.dart ("wires the
// recompute correctly (N6)") and are not repeated here.
//
// Source pins, comment-stripped.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _strip(String src) {
  var s = src.replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '');
  s = s.split('\n').map((line) {
    final m = RegExp(r'(?<!:)//').firstMatch(line);
    return m == null ? line : line.substring(0, m.start);
  }).join('\n');
  return s;
}

/// The text of every `name(...)` call in [src], from the name to its matching
/// closing parenthesis.
List<String> callsOf(String src, String name) {
  final out = <String>[];
  for (final m in RegExp('(?<![A-Za-z0-9_])${RegExp.escape(name)}\\(')
      .allMatches(src)) {
    var depth = 0;
    for (var i = m.end - 1; i < src.length; i++) {
      final c = src[i];
      if (c == '(') depth++;
      if (c == ')') {
        depth--;
        if (depth == 0) {
          out.add(src.substring(m.start, i + 1));
          break;
        }
      }
    }
  }
  return out;
}

const _recomputeHome =
    'lib/features/profile/services/profile_target_recompute.dart';

// The callers of recomputeDerivedTargets, and how many calls each holds.
const _callers = <String, int>{
  'lib/core/services/legacy_goal_healer.dart': 1,
  'lib/core/services/sync/sync_profile.dart': 1,
  'lib/features/profile/providers/profile_provider.dart': 1,
  'lib/features/profile/screens/edit_profile_screen.dart': 1,
  'lib/features/profile/services/goal_change_patch.dart': 1,
  'lib/features/profile/services/profile_cloud_merge.dart': 1,
  'lib/features/profile/services/weigh_in_target_refresh.dart': 1,
};

void main() {
  test('the callers of recomputeDerivedTargets are the seven recorded ones and '
      'each passes the body-fat kill switch', () {
    final found = <String, int>{};
    final bare = <String>[];
    for (final f in Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))) {
      final path = f.path.replaceAll(r'\', '/');
      if (path == _recomputeHome) continue;
      final calls = callsOf(_strip(f.readAsStringSync()), 'recomputeDerivedTargets');
      if (calls.isEmpty) continue;
      found[path] = calls.length;
      for (final c in calls) {
        if (!c.contains('bodyFatCalcDisabled:')) bare.add('$path: $c');
      }
    }
    expect(found, _callers,
        reason: 'a caller was added or removed: decide its body-fat switch and '
            'record it here');
    expect(bare, isEmpty,
        reason: 'a caller that omits bodyFatCalcDisabled: computes Katch-McArdle '
            'on a device whose switch says Mifflin');
  });

  test('both onboarding sites read the switch and route body fat through the '
      'shared selector', () {
    for (final path in [
      'lib/features/onboarding/screens/plan_screen.dart',
      'lib/features/onboarding/providers/onboarding_provider.dart',
    ]) {
      final src = _strip(File(path).readAsStringSync())
          .replaceAll(RegExp(r'\s+'), ' ');
      expect(
          src.contains("final bodyFatDisabled = HiveService.instance.configBox"
              ".get('disable_bodyfat_calc') == true;"),
          isTrue,
          reason: '$path must read the kill switch');
      final selector = callsOf(src, 'BmrCalculator.bodyFatForCalc');
      expect(selector, hasLength(1), reason: path);
      expect(selector.single.contains('disabled: bodyFatDisabled'), isTrue,
          reason: '$path must pass the switch it read');
    }
  });

  test('the two profile-based derivations keep their own signatures', () {
    final recompute = _strip(File(_recomputeHome).readAsStringSync())
        .replaceAll(RegExp(r'\s+'), ' ');
    expect(
        recompute.contains('Map<String, dynamic>? recomputeDerivedTargets( '
            'Map<String, dynamic> profile, { required DateTime now, '
            'bool bodyFatCalcDisabled = false, })'),
        isTrue);
    final resolver =
        _strip(File('lib/core/utils/nutrition_targets_resolver.dart').readAsStringSync())
            .replaceAll(RegExp(r'\s+'), ' ');
    expect(
        resolver.contains('Map<String, double>? resolveBaseMacroTargets( '
            'Map<String, dynamic>? profile, { DateTime? now, })'),
        isTrue,
        reason: 'the screen fallback takes no body-fat switch today; giving it '
            'one is a behaviour change with its own OI');
  });

  test('the call reader is live', () {
    const src = 'a(1); recomputeDerivedTargets(x, now: f(y), bodyFatCalcDisabled: z); '
        'final q = recomputeDerivedTargets(m);\nnotrecomputeDerivedTargets(1);';
    final calls = callsOf(src, 'recomputeDerivedTargets');
    expect(calls, [
      'recomputeDerivedTargets(x, now: f(y), bodyFatCalcDisabled: z)',
      'recomputeDerivedTargets(m)',
    ]);
    expect(_strip('x // recomputeDerivedTargets(1)\ny'), 'x \ny');
  });
}
