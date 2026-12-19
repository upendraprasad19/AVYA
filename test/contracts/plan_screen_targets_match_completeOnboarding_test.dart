// Regression contract for bug f1b6d4 (Obs#6, 2026-06-13 live web E2E): the
// onboarding plan PREVIEW showed 2867 kcal but the SAVED daily_calories was 3200
// — the preview (plan_screen._computeTargets) and the commit
// (OnboardingNotifier.completeOnboarding) passed DIFFERENT inputs to
// BmrCalculator.calculateTargets:
//   - activity: preview read widget.data['activity_level'] directly; commit
//     DERIVED it via resolveActivityLevel(lifestyle_activity, days).
//   - body fat: preview passed bodyFatPercent (Katch-McArdle); commit omitted it.
// onboarding/CLAUDE.md claimed THIS test pinned the parity, but the file never
// existed — so the drift shipped. This is that test (now real): the two
// calculateTargets calls must pass the IDENTICAL named-arg set, and both must
// derive activity via the lifestyle-activity system. Source-grep, comment-stripped.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/bmr_calculator.dart';

String _strip(String src) {
  var s = src.replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '');
  s = s
      .split('\n')
      .map((line) {
        final m = RegExp(r'(?<!:)//').firstMatch(line);
        return m == null ? line : line.substring(0, m.start);
      })
      .join('\n');
  return s;
}

/// The opening of the one call that reaches the calorie formula: the direct
/// call, or (AS1a, OI-702) the shared `targetsFor(TargetInputs(` wrapper. Both
/// are accepted so the pins below hold across that change without an edit.
final _callOpening =
    RegExp(r'(?:calculateTargets|targetsFor\(\s*TargetInputs)\(');

/// Named-argument labels passed to the first `calculateTargets(...)` call.
Set<String> _argNames(String src) {
  final m = RegExp(r'(?:calculateTargets|targetsFor\(\s*TargetInputs)\(([\s\S]*?)\);')
      .firstMatch(src);
  if (m == null) return <String>{};
  return RegExp(r'(\w+):')
      .allMatches(m.group(1)!)
      .map((x) => x.group(1)!)
      .toSet();
}

/// The nine formula arguments of the first call, label -> expression text
/// (whitespace collapsed). The argument list is cut at nesting depth 0 only,
/// tracking `(`, `[`, `{` and string literals, so `disabled:` inside
/// `bodyFatForCalc(...)` and the `:` of a ternary never start a new argument.
const _formulaLabels = <String>[
  'weightKg', 'heightCm', 'age', 'gender', 'activityLevel', 'goal',
  'pacePreference', 'targetWeightKg', 'bodyFatPercent',
];

Map<String, String> _argExprs(String src) {
  final open = _callOpening.firstMatch(src);
  if (open == null) return const {};
  final parts = <String>[];
  final buf = StringBuffer();
  var depth = 0;
  String? quote;
  var i = open.end;
  for (; i < src.length; i++) {
    final c = src[i];
    if (quote != null) {
      buf.write(c);
      if (c == r'\') {
        i++;
        if (i < src.length) buf.write(src[i]);
      } else if (c == quote) {
        quote = null;
      }
      continue;
    }
    if (c == "'" || c == '"') {
      quote = c;
      buf.write(c);
      continue;
    }
    if (c == '(' || c == '[' || c == '{') depth++;
    if (c == ')' || c == ']' || c == '}') {
      if (depth == 0) break; // the call's own closing parenthesis
      depth--;
    }
    if (c == ',' && depth == 0) {
      parts.add(buf.toString());
      buf.clear();
      continue;
    }
    buf.write(c);
  }
  parts.add(buf.toString());
  final out = <String, String>{};
  for (final raw in parts) {
    final part = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (part.isEmpty) continue; // the trailing comma
    final m = RegExp(r'^(\w+):\s*(.*)$').firstMatch(part);
    if (m == null) {
      out['<positional ${out.length}>'] = part;
      continue;
    }
    out[m.group(1)!] = m.group(2)!;
  }
  return out;
}

void main() {
  final planSrc = _strip(
      File('lib/features/onboarding/screens/plan_screen.dart').readAsStringSync());
  final commitSrc = _strip(
      File('lib/features/onboarding/providers/onboarding_provider.dart')
          .readAsStringSync());

  test('f1b6d4 — preview + completeOnboarding pass the IDENTICAL args to calculateTargets',
      () {
    final planArgs = _argNames(planSrc);
    final commitArgs = _argNames(commitSrc);
    expect(planArgs, isNotEmpty, reason: 'plan_screen must call calculateTargets');
    expect(commitArgs, isNotEmpty,
        reason: 'completeOnboarding must call calculateTargets');
    expect(planArgs, equals(commitArgs),
        reason:
            'the preview must pass the SAME named-arg set to '
            'BmrCalculator.calculateTargets as completeOnboarding, or the preview '
            'calories drift from the saved daily_calories (was 2867 vs 3200). '
            'plan=$planArgs commit=$commitArgs');
  });

  // AS1a (OI-702). The label-set comparison above cannot see a swapped
  // EXPRESSION (`weightKg: heightCm` keeps every label), and neither site can be
  // called from a pure test (a widget state and a notifier). So the text of each
  // of the nine argument expressions is pinned, as it stood before the two
  // sites were routed through `targetsFor(TargetInputs(...))`. With
  // test/core/target_inputs_test.dart (the wrapper forwards all nine fields
  // unchanged) this is the proof that the routing changed no onboarding number.
  test('OI-702 — the nine argument expressions of the preview and of the commit '
      'are the recorded ones', () {
    expect(_argExprs(planSrc), <String, String>{
      'weightKg': 'weight',
      'heightCm': 'height',
      'age': 'age',
      'gender': 'gender',
      'activityLevel': 'activityLevel',
      'goal': 'mappedGoal',
      'pacePreference': 'pace',
      'targetWeightKg':
          '(targetWeight != null && targetWeight > 0) ? targetWeight : null',
      'bodyFatPercent':
          'BmrCalculator.bodyFatForCalc(bf, disabled: bodyFatDisabled)',
    });
    expect(_argExprs(commitSrc), <String, String>{
      'weightKg': 'currentWeightKg',
      'heightCm': 'heightCm',
      'age': 'age',
      'gender': 'gender',
      'activityLevel': 'activityLevel',
      'goal': 'primaryGoal',
      'pacePreference': "(a['pace_preference'] as String?) ?? 'balanced'",
      'targetWeightKg': 'targetWeightKg > 0 ? targetWeightKg : null',
      'bodyFatPercent':
          'BmrCalculator.bodyFatForCalc(bodyFatPercent, disabled: bodyFatDisabled)',
    });
    expect(_argExprs(planSrc).keys.toSet(), _formulaLabels.toSet());
  });

  test('OI-702 — the expression reader cuts at depth 0 only and accepts both '
      'call openings', () {
    const direct = "x = BmrCalculator.calculateTargets(\n a: f(p, q: 1),\n "
        "b: (m['k,1'] as String?) ?? 'x:y',\n c: t > 0 ? t : null,\n);";
    const wrapped = "x = targetsFor(TargetInputs(\n a: f(p, q: 1),\n "
        "b: (m['k,1'] as String?) ?? 'x:y',\n c: t > 0 ? t : null,\n));";
    const want = <String, String>{
      'a': 'f(p, q: 1)',
      'b': "(m['k,1'] as String?) ?? 'x:y'",
      'c': 't > 0 ? t : null',
    };
    expect(_argExprs(direct), want);
    expect(_argExprs(wrapped), want);
    expect(_argNames(direct), _argNames(wrapped));
    expect(_argExprs('nothing here'), isEmpty);
  });

  test('f1b6d4 — preview derives activityLevel via the lifestyle-activity system (like the commit)',
      () {
    expect(planSrc.contains('resolveActivityLevel'), isTrue,
        reason:
            'preview must derive activityLevel the same way the commit does '
            '(resolveActivityLevel), not read activity_level directly');
    expect(commitSrc.contains('resolveActivityLevel'), isTrue,
        reason: 'commit derives activityLevel via resolveActivityLevel');
  });

  test('f1b6d4 — preview DERIVES lifestyle_activity (does not read the never-written key)',
      () {
    // The Hermes E-pass caught the residual drift: the preview read
    // widget.data['lifestyle_activity'] (which NO stepped screen writes → always
    // 'desk_job') while the commit DERIVES it from activity_level. Both must
    // derive via the shared BmrCalculator.lifestyleFromActivityLevel.
    // Both _computeTargets (preview) and _onReportForDuty (commit-prep, which
    // sets the answer completeOnboarding reads) live in plan_screen and must
    // derive via the shared mapping → helper appears >=2x.
    expect('lifestyleFromActivityLevel'.allMatches(planSrc).length,
        greaterThanOrEqualTo(2),
        reason:
            'preview + commit-prep must both derive lifestyle_activity via the '
            'shared BmrCalculator.lifestyleFromActivityLevel');
    expect(commitSrc.contains("a['lifestyle_activity']"), isTrue,
        reason:
            'completeOnboarding reads the lifestyle_activity that _onReportForDuty derived');
    expect(planSrc.contains("widget.data['lifestyle_activity']"), isFalse,
        reason:
            'the preview must NOT read a lifestyle_activity key — no stepped '
            'screen writes it, so it always fell back to desk_job and drifted');
  });

  test('f1b6d4 — shared activity mapping + chain produce the COMMIT value (behavioral)',
      () {
    // Value-level (not arg-name): the chain both paths now use —
    // resolveActivityLevel(lifestyleFromActivityLevel(activity_level), days) —
    // produces the SAVED activity bucket. A 'moderate', 4-day user (the Hermes
    // worked example) must resolve to 'active' (x1.725), NOT the pre-fix
    // preview's 'moderate' (x1.55) — this is what closes the 2867-vs-3200 drift.
    expect(BmrCalculator.lifestyleFromActivityLevel('sedentary'), 'desk_job');
    expect(BmrCalculator.lifestyleFromActivityLevel('light'), 'desk_job');
    expect(
        BmrCalculator.lifestyleFromActivityLevel('moderate'), 'lightly_active');
    expect(
        BmrCalculator.lifestyleFromActivityLevel('heavy'), 'very_active_job');
    expect(
        BmrCalculator.resolveActivityLevel(
            BmrCalculator.lifestyleFromActivityLevel('moderate'), 4),
        'active',
        reason:
            'a moderate/4-day user resolves to the active bucket (the saved value)');
  });
}
