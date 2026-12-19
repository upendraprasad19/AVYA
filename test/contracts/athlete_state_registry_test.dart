// AS1a (OI-702): the athlete-state rule registry
// (docs/architecture/athlete-state.md) against the tree.
//
// One function per rule. For the calorie formula that means exactly ONE call
// of BmrCalculator.calculateTargets in lib/, inside `targetsFor`
// (lib/core/utils/target_inputs.dart): a site that calls the formula directly
// would not receive an input the formula gains later (the learned burn
// correction), and its targets would drift from every other site's.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _home = 'lib/core/utils/target_inputs.dart';
const _registry = 'docs/architecture/athlete-state.md';

String _strip(String src) {
  var s = src.replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '');
  s = s.split('\n').map((line) {
    final m = RegExp(r'(?<!:)//').firstMatch(line);
    return m == null ? line : line.substring(0, m.start);
  }).join('\n');
  return s;
}

/// `path:line` of every direct call of the formula in [sources] (comments
/// stripped). The definition itself (`static NutritionTargets
/// calculateTargets({`) is not a call.
List<String> formulaCalls(Map<String, String> sources) {
  final call = RegExp(r'BmrCalculator\s*\.\s*calculateTargets\s*\(');
  final out = <String>[];
  sources.forEach((path, src) {
    final lines = _strip(src).split('\n');
    for (var i = 0; i < lines.length; i++) {
      for (final _ in call.allMatches(lines[i])) {
        out.add('$path:${i + 1}');
      }
    }
  });
  return out;
}

Map<String, String> _dartSources(String root) => {
      for (final f in Directory(root)
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart')))
        f.path.replaceAll(r'\', '/'): f.readAsStringSync(),
    };

void main() {
  test('the calorie formula has exactly one caller in lib/: targetsFor', () {
    final lib = _dartSources('lib');
    expect(lib.length, greaterThan(300), reason: 'the scan saw the tree');
    final calls = formulaCalls(lib);
    expect(calls, hasLength(1),
        reason: 'every site reaches the formula through targetsFor '
            '($_home). Direct calls found: $calls');
    expect(calls.single.startsWith('$_home:'), isTrue, reason: '$calls');

    // ...and that one call sits inside targetsFor and forwards all nine fields.
    final home = _strip(lib[_home]!).replaceAll(RegExp(r'\s+'), ' ');
    expect(
        home.contains('NutritionTargets targetsFor(TargetInputs i) { '
            'return BmrCalculator.calculateTargets( '
            'weightKg: i.weightKg, heightCm: i.heightCm, age: i.age, '
            'gender: i.gender, activityLevel: i.activityLevel, goal: i.goal, '
            'pacePreference: i.pacePreference, '
            'targetWeightKg: i.targetWeightKg, '
            'bodyFatPercent: i.bodyFatPercent, ); }'),
        isTrue);
  });

  test('the scan is live: a second direct call, in any spelling, is found', () {
    final fake = {
      'lib/a.dart': 'final t = BmrCalculator.calculateTargets(weightKg: 1);',
      'lib/b.dart': 'final t = BmrCalculator\n    .calculateTargets (x);',
      'lib/c.dart': '// BmrCalculator.calculateTargets(x) in a comment\n'
          'final u = "see https://x/y"; final t = targetsFor(i);',
      'lib/d.dart': 'static NutritionTargets calculateTargets({',
      'lib/e.dart': 'a = BmrCalculator.calculateTargets(x); '
          'b = BmrCalculator.calculateTargets(y);',
    };
    expect(formulaCalls(fake), ['lib/a.dart:1', 'lib/e.dart:1', 'lib/e.dart:1']);
    // (A call split across two lines is the one spelling this line-based scan
    // misses; `dart format` never produces it for a static call, and the
    // whole-file check below covers it.)
    final joined = _strip(fake['lib/b.dart']!).replaceAll(RegExp(r'\s+'), '');
    expect(joined.contains('BmrCalculator.calculateTargets('), isTrue);
  });

  test('no call of the formula is split across lines anywhere in lib/', () {
    var n = 0;
    _dartSources('lib').forEach((path, src) {
      n += 'BmrCalculator.calculateTargets('
          .allMatches(_strip(src).replaceAll(RegExp(r'\s+'), ''))
          .length;
    });
    expect(n, 1, reason: 'whitespace-insensitive count over lib/');
  });

  test('the dead third derivation is gone and stays gone', () {
    // Built from two parts so this file does not match itself.
    final name = 'ensure' 'ComputedTargets';
    final hits = <String>[];
    for (final root in ['lib', 'test']) {
      _dartSources(root).forEach((path, src) {
        if (src.contains(name)) hits.add(path);
      });
    }
    expect(hits, isEmpty);
  });

  test('the registry names the rule, its one function and every reader', () {
    final doc = File(_registry).readAsStringSync();
    final row = doc
        .split('\n')
        .firstWhere((l) => l.startsWith('| Calorie and macro targets |'));
    for (final needle in [
      '`BmrCalculator.calculateTargets`',
      '`targetsFor` (`$_home`)',
      '`targetInputsFromProfile`',
      'lib/features/profile/services/profile_target_recompute.dart',
      'lib/core/utils/nutrition_targets_resolver.dart',
      'lib/features/onboarding/screens/plan_screen.dart',
      'lib/features/onboarding/providers/onboarding_provider.dart',
    ]) {
      expect(row.contains(needle), isTrue, reason: 'registry row lacks $needle');
    }
    // Every path the registry cites exists.
    for (final m in RegExp(r'`((?:lib|test|docs)/[A-Za-z0-9_./-]+\.(?:dart|md))`')
        .allMatches(doc)) {
      expect(File(m.group(1)!).existsSync(), isTrue,
          reason: 'the registry cites ${m.group(1)}, which does not exist');
    }
    // Each reader the row names really reaches the formula through targetsFor.
    for (final reader in [
      'lib/features/profile/services/profile_target_recompute.dart',
      'lib/core/utils/nutrition_targets_resolver.dart',
      'lib/features/onboarding/screens/plan_screen.dart',
      'lib/features/onboarding/providers/onboarding_provider.dart',
    ]) {
      expect(_strip(File(reader).readAsStringSync()).contains('targetsFor('), isTrue,
          reason: '$reader no longer calls targetsFor: fix the registry row');
    }
  });
}
