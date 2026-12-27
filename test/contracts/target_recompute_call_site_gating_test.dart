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

/// The expression text of every `bodyFatCalcDisabled:` named ARGUMENT in
/// [src] (whitespace collapsed), cut at nesting depth 0. A parameter
/// declaration (`bool bodyFatCalcDisabled = false`) has no colon after the
/// name and is not an argument.
List<String> switchArguments(String src) {
  final out = <String>[];
  for (final m in RegExp(r'(?<![A-Za-z0-9_])bodyFatCalcDisabled\s*:').allMatches(src)) {
    var depth = 0;
    final buf = StringBuffer();
    for (var i = m.end; i < src.length; i++) {
      final c = src[i];
      if (c == '(' || c == '[' || c == '{') depth++;
      if (c == ')' || c == ']' || c == '}') {
        if (depth == 0) break;
        depth--;
      }
      if (c == ',' && depth == 0) break;
      buf.write(c);
    }
    out.add(buf.toString().replaceAll(RegExp(r'\s+'), ' ').trim());
  }
  return out;
}

/// Why [expr] is not an acceptable value for the switch in [fileSrc], or null.
/// Acceptable: a read of the stored switch, or a variable that carries one (a
/// `bodyFatCalcDisabled` parameter handed on, or a local assigned from the
/// stored switch in the same file). Never a literal.
String? switchArgumentProblem(String expr, String fileSrc) {
  final flat = fileSrc.replaceAll(RegExp(r'\s+'), ' ');
  final read = RegExp(r"^(?:HiveService\.instance|_hive)\.configBox\.get\('disable_bodyfat_calc'\) == true$");
  if (read.hasMatch(expr)) return null;
  if (expr == 'bodyFatCalcDisabled') {
    return RegExp(r'(?:required )?bool bodyFatCalcDisabled(?: = false)?,').hasMatch(flat)
        ? null
        : 'hands on a bodyFatCalcDisabled that is no parameter of this file';
  }
  if (RegExp(r'^[a-z][A-Za-z0-9_]*$').hasMatch(expr) && expr != 'true' && expr != 'false') {
    return RegExp('(?:final|bool) ${RegExp.escape(expr)} = [^;]*'
                r"\.get\('disable_bodyfat_calc'\) == true;")
            .hasMatch(flat)
        ? null
        : 'local "$expr" is not assigned from the stored switch in this file';
  }
  return 'not a read of the stored switch: "$expr"';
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

// Every `bodyFatCalcDisabled:` argument in lib/, per file.
const _switchArguments = <String, int>{
  'lib/core/services/auth_session_bootstrapper.dart': 1,
  'lib/core/services/legacy_goal_healer.dart': 2,
  'lib/core/services/sync/sync_profile.dart': 1,
  'lib/features/ai_coach/services/tool_dispatcher.dart': 1,
  'lib/features/ai_coach/widgets/diff_preview/switch_goal_diff.dart': 1,
  'lib/features/profile/providers/profile_provider.dart': 2,
  'lib/features/profile/providers/proposals_provider.dart': 2,
  'lib/features/profile/screens/edit_profile_screen.dart': 1,
  'lib/features/profile/services/burn_correction.dart': 2,
  'lib/features/profile/services/burn_proposal.dart': 2,
  'lib/features/profile/services/goal_change_patch.dart': 1,
  'lib/features/profile/services/pace_proposal.dart': 2,
  'lib/features/profile/services/profile_cloud_merge.dart': 1,
  _recomputeHome: 1,
  'lib/features/profile/services/weigh_in_profile_write.dart': 1,
  'lib/features/profile/services/weigh_in_target_refresh.dart': 1,
  'lib/features/profile/widgets/burn_correction_line.dart': 2,
  'lib/features/profile/widgets/proposal_cards.dart': 1,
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

  // B-pass b68c860a4, finding 3: the test above sees only that the LABEL is
  // present, so `bodyFatCalcDisabled: false` passed it.
  test('every bodyFatCalcDisabled argument in lib/ carries the stored switch, '
      'never a literal', () {
    final problems = <String>[];
    final perFile = <String, int>{};
    for (final f in Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))) {
      final path = f.path.replaceAll(r'\', '/');
      final src = _strip(f.readAsStringSync());
      for (final expr in switchArguments(src)) {
        perFile[path] = (perFile[path] ?? 0) + 1;
        final problem = switchArgumentProblem(expr, src);
        if (problem != null) problems.add('$path: $problem');
      }
    }
    expect(problems, isEmpty);
    // B-pass delta round, finding 7: a floor cannot see one argument dropped
    // and another added, so the arguments are an inventory, per file.
    expect(perFile, _switchArguments,
        reason: 'a bodyFatCalcDisabled argument was added or removed: decide '
            'what it carries and record it here');
  });

  // The other half of finding 7: an argument can only be OMITTED where the
  // parameter has a default. Two declarations have one (the recompute, whose
  // seven callers are pinned above, and the adapter, whose two derivation
  // callers are pinned here); every other declaration is `required`.
  test('only the recompute and the adapter default the switch; the adapter\'s '
      'derivation caller passes it', () {
    final decls = <String, List<String>>{};
    for (final f in Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))) {
      final path = f.path.replaceAll(r'\', '/');
      final src = _strip(f.readAsStringSync()).replaceAll(RegExp(r'\s+'), ' ');
      final found = [
        for (final m in RegExp(r'(required )?bool\?? bodyFatCalcDisabled( = [a-z]+)?')
            .allMatches(src))
          m.group(0)!,
      ];
      if (found.isNotEmpty) decls[path] = found;
    }
    expect(decls, <String, List<String>>{
      'lib/core/services/legacy_goal_healer.dart': ['required bool bodyFatCalcDisabled'],
      'lib/core/utils/target_inputs.dart': [
        'bool bodyFatCalcDisabled = false', // targetInputsFromProfile
        'bool bodyFatCalcDisabled', // _derivationInputs, positional
      ],
      'lib/features/profile/services/burn_correction.dart': [
        'required bool bodyFatCalcDisabled', // inputsOfStoredTargets
        'required bool bodyFatCalcDisabled', // burnShareInForce
      ],
      'lib/features/profile/services/burn_proposal.dart': ['required bool bodyFatCalcDisabled'],
      'lib/features/profile/services/goal_change_patch.dart': ['required bool bodyFatCalcDisabled'],
      'lib/features/profile/services/pace_proposal.dart': [
        'required bool bodyFatCalcDisabled', // paceProposalOf
        'required bool bodyFatCalcDisabled', // slowerPace
      ],
      'lib/features/profile/services/profile_cloud_merge.dart': ['required bool bodyFatCalcDisabled'],
      _recomputeHome: ['bool bodyFatCalcDisabled = false'],
      'lib/features/profile/services/weigh_in_target_refresh.dart': ['required bool bodyFatCalcDisabled'],
    });
    // Every call of the adapter under the derivation policy passes the switch.
    var derivationCalls = 0;
    for (final f in Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))) {
      for (final c in callsOf(_strip(f.readAsStringSync()), 'targetInputsFromProfile')) {
        if (!c.contains('ProfileTargetPolicy.derivation')) continue;
        derivationCalls++;
        expect(c.contains('bodyFatCalcDisabled: bodyFatCalcDisabled,'), isTrue,
            reason: '${f.path}: $c');
      }
    }
    expect(derivationCalls, 2); // the recompute, and a burn correction's change
  });

  test('the switch-argument check is live', () {
    const param = 'void f({required bool bodyFatCalcDisabled,}) {}';
    expect(switchArguments('g(now: n, bodyFatCalcDisabled: false, x: 1)'), ['false']);
    expect(
        switchArguments("g(bodyFatCalcDisabled:\n  HiveService.instance.configBox.get('disable_bodyfat_calc') ==\n true,)"),
        ["HiveService.instance.configBox.get('disable_bodyfat_calc') == true"]);
    expect(switchArguments(param), isEmpty);
    expect(switchArgumentProblem('false', param), isNotNull);
    expect(switchArgumentProblem('true', param), isNotNull);
    expect(switchArgumentProblem('!x', param), isNotNull);
    expect(switchArgumentProblem('bodyFatCalcDisabled', param), isNull);
    expect(switchArgumentProblem('bodyFatCalcDisabled', 'void f() {}'), isNotNull);
    expect(
        switchArgumentProblem("HiveService.instance.configBox.get('disable_bodyfat_calc') == true", ''),
        isNull);
    expect(
        switchArgumentProblem("HiveService.instance.configBox.get('disable_bodyfat_calc') == false", ''),
        isNotNull);
    expect(
        switchArgumentProblem('bodyFatOff',
            "final bodyFatOff = config.get('disable_bodyfat_calc') == true;"),
        isNull);
    expect(switchArgumentProblem('bodyFatOff', 'final bodyFatOff = false;'), isNotNull);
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
