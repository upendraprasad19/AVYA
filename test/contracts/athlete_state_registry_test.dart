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
import 'package:icanbefitter/features/profile/services/profile_target_recompute.dart';

const _home = 'lib/core/utils/target_inputs.dart';
const _registry = 'docs/architecture/athlete-state.md';

// AS1b (OI-703): the forecast rules and the one file that defines each.
const _trendHome = 'lib/core/utils/weight_trend.dart';
const _forecastHome = 'lib/features/profile/services/goal_forecast.dart';
// AS1b3 (OI-711): the ONE reader of the forecast rules, and the provider
// every screen reads.
const _viewHome = 'lib/features/profile/services/goal_forecast_view.dart';
const _providerHome =
    'lib/features/profile/providers/goal_forecast_provider.dart';
const _ruleHomes = <String, String>{
  'weightTrend': _trendHome,
  'forecastWeightKg': _forecastHome,
  'goalForecast': _forecastHome,
  'forecastSentence': _forecastHome,
};

/// Every use of a forecast rule in a Dart file other than the one that defines
/// it, as `path: name`, on comment-stripped source. The word boundary keeps a
/// longer name (`_buildWeightTrend(`, `myGoalForecast(`) out.
List<String> ruleUsesOutsideHome(Map<String, String> sources) {
  final hits = <String>[];
  sources.forEach((path, src) {
    final code = _strip(src);
    _ruleHomes.forEach((name, home) {
      if (path == home) return;
      if (RegExp('\\b$name\\(').hasMatch(code)) hits.add('$path: $name');
    });
  });
  return hits..sort();
}

// A Dart file can only reach a rule through an import (or an export chain) of
// the file that defines it, whatever the spelling of the use: a call, a
// tear-off, an alias, a call split across lines. The files below may be
// named, as a quoted path, only by the files listed. The scan looks for the
// quoted file name ANYWHERE in the comment-stripped source, not only after
// `import` / `export`, so a conditional import, a raw-string path, two
// directives on one line and a `part` are all seen (B-pass delta, note 1).
const _ruleFileImporters = <String, Set<String>>{
  'weight_trend.dart': {_forecastHome, _viewHome},
  'goal_forecast.dart': {_viewHome},
  // AS1b4 (OI-712): the two nutrition-history files state learned facts too.
  'fact_confidence.dart': {_trendHome, _historyHome, _viewsHome},
};

/// Every quoted mention of a rule file (an `import`, `export`, `part` or any
/// other string that ends in its name) in a file that may not have it, as
/// `path: file`.
List<String> ruleFileImportsOutsideAllowlist(Map<String, String> sources) {
  final hits = <String>[];
  sources.forEach((path, src) {
    _ruleFileImporters.forEach((file, allowed) {
      if (allowed.contains(path)) return;
      final quoted =
          RegExp('[\'"](?:[^\'"]*/)?${RegExp.escape(file)}[\'"]');
      if (quoted.hasMatch(_strip(src))) hits.add('$path: $file');
    });
  });
  return hits..sort();
}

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

/// `path:line` of every mention of the formula's NAME as an identifier
/// (comments stripped): its definition, a call, a tear-off
/// (`final f = BmrCalculator.calculateTargets;`), an unqualified call from a
/// sibling static. `recalculateTargets` is another identifier and not counted.
List<String> formulaNameMentions(Map<String, String> sources) {
  final name = RegExp(r'(?<![A-Za-z0-9_$])calculateTargets(?![A-Za-z0-9_$])');
  final out = <String>[];
  sources.forEach((path, src) {
    final lines = _strip(src).split('\n');
    for (var i = 0; i < lines.length; i++) {
      for (final _ in name.allMatches(lines[i])) {
        out.add('$path:${i + 1}');
      }
    }
  });
  return out..sort();
}

/// What the function that starts at [signature] in [src] (to the next
/// top-level declaration) does with its `profile` parameter:
/// [keys] the literal keys it reads as `profile['k']`; [other] every OTHER use
/// of the identifier (a variable key, `.containsKey`, an alias
/// `final p = profile`, a helper call `f(profile)`), none of which can be
/// checked against a key list; [passedTo] the calls it hands the whole map to,
/// reported apart so a caller can allow named ones.
({Set<String> keys, List<String> other, List<String> passedTo}) profileReads(
  String src,
  String signature,
) {
  final code = _strip(src);
  final start = code.indexOf(signature);
  if (start < 0) {
    return (keys: <String>{}, other: ['signature not found'], passedTo: <String>[]);
  }
  final next = RegExp(r'\n}\n').firstMatch(code.substring(start));
  final body = code.substring(start, next == null ? code.length : start + next.end);
  final ident = RegExp(r'(?<![A-Za-z0-9_$.])profile(?![A-Za-z0-9_$])');
  final literal = RegExp(r"profile\[\s*'([a-z_]+)'\s*\]");
  final keys = <String>{};
  final other = <String>[];
  final passedTo = <String>[];
  for (final m in ident.allMatches(body)) {
    final lit = literal.matchAsPrefix(body, m.start);
    if (lit != null) {
      keys.add(lit.group(1)!);
      continue;
    }
    final before = body.substring(0, m.start);
    // The parameter's own declaration.
    if (RegExp(r'Map(<String, dynamic>)?\??\s+$').hasMatch(before)) continue;
    // Handed whole to a call, as its first argument: `name(profile` or
    // `name(\n profile`.
    final call = RegExp(r'([A-Za-z_][A-Za-z0-9_.]*)\(\s*$').firstMatch(before);
    final after = body.substring(m.end).trimLeft();
    if (call != null && (after.startsWith(',') || after.startsWith(')'))) {
      passedTo.add(call.group(1)!);
      continue;
    }
    other.add(body
        .substring(m.start, (m.start + 40).clamp(0, body.length))
        .split('\n')
        .first);
  }
  return (keys: keys, other: other, passedTo: passedTo);
}

Map<String, String> _dartSources(String root) => {
      for (final f in Directory(root)
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart')))
        f.path.replaceAll(r'\', '/'): f.readAsStringSync(),
    };

// ── AS1b4 (OI-712): good logging days, favourite foods, protein-short meal ──

const _historyHome = 'lib/features/nutrition/services/nutrition_history.dart';
const _viewsHome =
    'lib/features/nutrition/services/nutrition_history_views.dart';
const _mealsForDayHome =
    'lib/features/nutrition/repositories/nutrition_repository.dart';

/// The names AS1b4 adds. Until AS2 adds the first reader, none may occur in
/// `lib/` outside the two files that define them. (`favourites` and `weeks`,
/// two field names, are ordinary words and are left out.)
const _loggingFactNames = <String>[
  'mealRowSlot',
  'mealSlots',
  'isGoodLoggingDay',
  'kGoodLoggingDaySlots',
  'kGoodLoggingDaysAskPerWeek',
  'kLoggingWindowDays',
  'LoggingWeek',
  'LoggingConsistency',
  'loggingConsistency',
  'meetsLoggingAsk',
  'itemisedDays',
  'favouriteFoodsConfidence',
  'kFavouriteMinDays',
  'ProteinShortMeal',
  'ProteinShortFact',
  'proteinShortFact',
  'kProteinShortHighDays',
];

/// `path: name` for every mention of an AS1b4 name as a WORD (a call, a
/// tear-off, an alias, a `show` clause, a re-export) outside its two homes, on
/// comment-stripped source.
List<String> loggingFactMentionsOutsideHomes(Map<String, String> sources) {
  final hits = <String>[];
  sources.forEach((path, src) {
    if (path == _historyHome || path == _viewsHome) return;
    final code = _strip(src);
    for (final name in _loggingFactNames) {
      if (RegExp('(?<![A-Za-z0-9_\$])$name(?![A-Za-z0-9_\$])').hasMatch(code)) {
        hits.add('$path: $name');
      }
    }
  });
  return hits..sort();
}

/// [code] with the content of every single-line string literal blanked, so a
/// `)` or a word inside a string cannot be read as code.
String _blankStrings(String code) => code.replaceAllMapped(
    RegExp('\'(?:[^\'\\\\\\n]|\\\\.)*\'|"(?:[^"\\\\\\n]|\\\\.)*"'),
    (m) => "''");

/// Every use of `topFoods` outside its home that is not a plain call without
/// `slot:`: `path: tear-off` when the word is not followed by `(` (a tear-off,
/// an alias, a `show` clause), `path: slot` when the paren-balanced argument
/// text of a call names `slot`. Comments stripped, string contents blanked.
List<String> topFoodsSlotUses(Map<String, String> sources) {
  final hits = <String>[];
  final word = RegExp(r'(?<![A-Za-z0-9_$])topFoods(?![A-Za-z0-9_$])');
  sources.forEach((path, src) {
    if (path == _historyHome) return;
    final code = _blankStrings(_strip(src));
    for (final m in word.allMatches(code)) {
      var i = m.end;
      while (i < code.length && RegExp(r'\s').hasMatch(code[i])) {
        i++;
      }
      if (i >= code.length || code[i] != '(') {
        hits.add('$path: tear-off');
        continue;
      }
      var depth = 0;
      final from = i;
      for (; i < code.length; i++) {
        if (code[i] == '(') depth++;
        if (code[i] == ')' && --depth == 0) break;
      }
      final args = code.substring(from, i < code.length ? i + 1 : code.length);
      if (RegExp(r'(?<![A-Za-z0-9_$])slot(?![A-Za-z0-9_$])').hasMatch(args)) {
        hits.add('$path: slot');
      }
    }
  });
  return hits..sort();
}

/// How often the quoted key `meal_type` (either quote) occurs in [code].
int quotedMealTypeKeys(String code) =>
    RegExp('[\'"]meal_type[\'"]').allMatches(code).length;

/// The text of the top-level function that starts at [signature], to its
/// closing brace (the first line that is `}` alone).
String functionSlice(String code, String signature) {
  final start = code.indexOf(signature);
  if (start < 0) return '';
  final end = code.indexOf('\n}\n', start);
  return end < 0 ? code.substring(start) : code.substring(start, end + 3);
}

/// The files of [sources] that test the TYPE of the `meal_type` field next to
/// the key (`x['meal_type'] is String`, `is! String`), comments stripped.
List<String> typedMealTypeFiles(Map<String, String> sources) {
  final typed = RegExp('[\'"]meal_type[\'"]\\s*\\]\\s*is\\b');
  return [
    for (final e in sources.entries)
      if (typed.hasMatch(_strip(e.value))) e.key,
  ]..sort();
}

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

  // B-pass b68c860a4, finding 1: the scans above match the text
  // `BmrCalculator.calculateTargets(` only. A tear-off or an unqualified call
  // from inside BmrCalculator reaches the formula without that text.
  test('the formula\'s name appears in lib/ exactly twice: its definition and '
      'the one call', () {
    final mentions = formulaNameMentions(_dartSources('lib'));
    expect(mentions, hasLength(2), reason: '$mentions');
    expect(mentions.where((m) => m.startsWith('lib/core/utils/bmr_calculator.dart:')),
        hasLength(1), reason: 'the definition: $mentions');
    expect(mentions.where((m) => m.startsWith('$_home:')), hasLength(1),
        reason: 'the one call: $mentions');
    final def = _strip(File('lib/core/utils/bmr_calculator.dart').readAsStringSync());
    expect(def.contains('static NutritionTargets calculateTargets({'), isTrue);
  });

  test('the name scan is live: a tear-off, a sibling call and an alias are '
      'mentions; a longer identifier and a comment are not', () {
    final fake = {
      'lib/a.dart': 'final f = BmrCalculator.calculateTargets;\nfinal t = f(weightKg: 1);',
      'lib/b.dart': 'static X other() => calculateTargets(weightKg: 1);',
      'lib/c.dart': 'const g = BmrCalculator.calculateTargets ;',
      'lib/d.dart': 'await notifier.recalculateTargets(); // calculateTargets here\n'
          'final calculateTargetsNow = 1; _calculateTargets();',
    };
    expect(formulaNameMentions(fake), ['lib/a.dart:1', 'lib/b.dart:1', 'lib/c.dart:1']);
    expect(formulaCalls(fake), isEmpty,
        reason: 'the call-text scan alone sees none of them, which is why the '
            'name scan exists');
  });

  // B-pass b68c860a4, finding 2: the keys the derivation READS and the keys
  // the restore gate WATCHES (derivedTargetInputKeys) are two lists in two
  // files since the reads moved to target_inputs.dart. A key read and not
  // watched is an input whose change on another device never triggers a
  // recompute after a restore.
  test('the derivation reads exactly the keys the restore gate watches, by '
      'literal key only', () {
    final reads = profileReads(File(_home).readAsStringSync(),
        'TargetInputs? _derivationInputs(');
    expect(reads.other, isEmpty,
        reason: 'a read that is not profile[\'literal\'] cannot be checked '
            'against the list: ${reads.other}');
    // B-pass delta, finding 6: handing the map on (a helper, an alias) reads
    // keys this scan cannot see, so the derivation hands it to nothing.
    expect(reads.passedTo, isEmpty,
        reason: 'the derivation must read its keys itself: ${reads.passedTo}');
    expect(reads.keys, derivedTargetInputKeys.toSet(),
        reason: 'read but not watched: '
            '${reads.keys.difference(derivedTargetInputKeys.toSet())}; watched '
            'but not read: ${derivedTargetInputKeys.toSet().difference(reads.keys)}');
    expect(derivedTargetInputKeys.toSet(), hasLength(derivedTargetInputKeys.length),
        reason: 'no duplicate key');
    // The water target, the eighth derived field, reads a subset.
    final water = profileReads(
        File('lib/core/services/water_target_service.dart').readAsStringSync(),
        'static int computeFromProfile(Map profile) {');
    expect(water.keys, isNotEmpty);
    expect(water.keys.difference(derivedTargetInputKeys.toSet()), isEmpty);
    expect(water.other, isEmpty, reason: '${water.other}');
    expect(water.passedTo, isEmpty, reason: '${water.passedTo}');
    // The recompute itself reads no key: it hands the map to the adapter and
    // to the water rule, and to nothing else.
    final recompute = profileReads(
        File('lib/features/profile/services/profile_target_recompute.dart')
            .readAsStringSync(),
        'Map<String, dynamic>? recomputeDerivedTargets(');
    expect(recompute.keys, isEmpty);
    expect(recompute.other, isEmpty, reason: '${recompute.other}');
    expect(recompute.passedTo,
        ['targetInputsFromProfile', 'WaterTargetService.computeFromProfile']);
    // The adapter hands it to exactly its two policies.
    final adapter = profileReads(File(_home).readAsStringSync(),
        'TargetInputs? targetInputsFromProfile(');
    expect(adapter.keys, isEmpty);
    expect(adapter.other, isEmpty, reason: '${adapter.other}');
    expect(adapter.passedTo, ['_derivationInputs', '_screenFallbackInputs']);
  });

  test('the read scan is live', () {
    const src = '''
TargetInputs? _derivationInputs(Map<String, dynamic> profile) {
  final a = profile['current_weight_kg'] as num?; // profile['in_a_comment']
  final b = profile[ 'burn_correction_pct' ];
  final k = 'gender';
  final c = profile[k];
  final d = profile.values.first;
  final e = profile.containsKey('x');
  final p = profile;
  final f = _extraRead(profile);
  final g = helper(
    profile,
    1,
  );
  return null;
}

TargetInputs? _screenFallbackInputs(Map<String, dynamic> profile) {
  final z = profile['not_this_function'];
  return null;
}
''';
    final r = profileReads(src, 'TargetInputs? _derivationInputs(');
    expect(r.keys, {'current_weight_kg', 'burn_correction_pct'});
    expect(r.other, hasLength(4), reason: '${r.other}');
    expect(r.passedTo, ['_extraRead', 'helper']);
    expect(profileReads(src, 'no such function(').other, ['signature not found']);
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

  // ── AS1b (OI-703): the weight trend and the goal forecast ──────────────────

  test('the forecast rules have ONE reader in lib/: the forecast view (AS1b3)',
      () {
    final lib = _dartSources('lib');
    // Each rule is defined where the registry says.
    _ruleHomes.forEach((name, home) {
      expect(RegExp('\\b$name\\(').hasMatch(_strip(lib[home]!)), isTrue,
          reason: '$home no longer defines $name');
    });
    // The view calls all four rules; no other file calls any.
    final view = _strip(lib[_viewHome]!);
    for (final name in _ruleHomes.keys) {
      expect(RegExp('\\b$name\\(').hasMatch(view), isTrue,
          reason: 'the view no longer calls $name: fix the registry row');
    }
    expect(ruleUsesOutsideHome(Map.of(lib)..remove(_viewHome)), isEmpty);
    // The call scan above sees only `name(`. This one sees every spelling.
    expect(ruleFileImportsOutsideAllowlist(lib), isEmpty);
  });

  test('the export chain hands a screen two types and the kind predicates, '
      'never a rule and never the view builder', () {
    final lib = _dartSources('lib');
    String collapse(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();
    List<String> exports(String path) => [
          for (final m in RegExp(r'\bexport\s[^;]*;').allMatches(_strip(lib[path]!)))
            collapse(m.group(0)!),
        ];
    expect(exports(_viewHome),
        ["export 'goal_forecast.dart' show ForecastKind, GoalForecast;"]);
    expect(exports(_providerHome), [
      "export '../services/goal_forecast_view.dart' show GoalForecastView, "
          'ForecastKind, GoalForecast, forecastOpensPaceSheet, '
          'forecastShowsPaceBasis, forecastReachedOverride;',
    ]);
    // No screen can build a view from inputs of its own.
    final builders = [
      for (final e in lib.entries)
        if (RegExp(r'\bgoalForecastViewOf\b').hasMatch(_strip(e.value))) e.key,
    ]..sort();
    expect(builders, [_providerHome, _viewHome]);
    // The view file is imported by the provider alone.
    final viewImporters = [
      for (final e in lib.entries)
        if (RegExp('[\'"](?:[^\'"]*/)?goal_forecast_view\\.dart[\'"]')
            .hasMatch(_strip(e.value)))
          e.key,
    ]..sort();
    expect(viewImporters, [_providerHome]);
  });

  test('the forecast does not reach the coach or any service but the day '
      'rollover', () {
    final lib = _dartSources('lib');
    final named = RegExp(
        r'\b(goalForecastProvider|goalForecastViewOf|GoalForecastView)\b|'
        r'goal_forecast_(provider|view)\.dart');
    final hits = [
      for (final e in lib.entries)
        if ((e.key.startsWith('lib/features/ai_coach/') ||
                e.key.startsWith('lib/core/')) &&
            named.hasMatch(_strip(e.value)))
          e.key,
    ]..sort();
    expect(hits, ['lib/core/services/day_rollover_service.dart']);
  });

  test('the import scan is live: a tear-off, an alias, an export, a conditional '
      'import, a raw path, two on a line and a part are found',
      () {
    final fake = {
      // A tear-off through an aliased import: no `goalForecast(` anywhere.
      'lib/a.dart':
          "import 'package:icanbefitter/features/profile/services/goal_forecast.dart' as gf;\n"
              'final f = gf.goalForecast;',
      'lib/b.dart': "import '../../core/utils/weight_trend.dart';\n"
          'final t = [1].map(weightTrend);',
      'lib/c.dart':
          "export 'package:icanbefitter/core/utils/fact_confidence.dart';",
      // A mention in a comment or a longer file name is not an import.
      'lib/d.dart': "// import 'goal_forecast.dart';\n"
          "import 'my_goal_forecast.dart';",
      // Spellings a scan for `import '...'` at the start of a line misses.
      'lib/e.dart': "import 'stub.dart' if (dart.library.io) 'goal_forecast.dart';",
      'lib/f.dart': "import r'../../core/utils/weight_trend.dart';",
      'lib/g.dart': "import 'a.dart'; import \"weight_trend.dart\" show weightTrend;",
      'lib/h.dart': "part 'goal_forecast.dart';",
      _forecastHome: "import 'package:icanbefitter/core/utils/weight_trend.dart';",
      _trendHome: "import 'package:icanbefitter/core/utils/fact_confidence.dart';",
    };
    expect(ruleFileImportsOutsideAllowlist(fake), [
      'lib/a.dart: goal_forecast.dart',
      'lib/b.dart: weight_trend.dart',
      'lib/c.dart: fact_confidence.dart',
      'lib/e.dart: goal_forecast.dart',
      'lib/f.dart: weight_trend.dart',
      'lib/g.dart: weight_trend.dart',
      'lib/h.dart: goal_forecast.dart',
    ]);
    // The call scan alone misses the first two: that is why both run.
    expect(ruleUsesOutsideHome(fake), isEmpty);
  });

  test('the reader scan is live', () {
    final fake = {
      'lib/a.dart': 'final t = weightTrend(ins, todayKey: k);',
      'lib/b.dart': '// goalForecast(x) in a comment\n'
          'final c = _buildWeightTrend(); final d = myGoalForecast(1);',
      'lib/c.dart': 'final s = forecastSentence(f, targetKg: 1); '
          'final w = forecastWeightKg(i, profileKg: 1, todayKey: k);',
      'lib/d.dart': 'final g = svc.goalForecast(goal: g);',
      _trendHome: 'WeightTrend weightTrend(List<(String, double)> ins) {',
      _forecastHome: 'GoalForecast goalForecast({x}) {} '
          'String? forecastSentence(f) {} forecastWeightKg(i) {}',
    };
    expect(ruleUsesOutsideHome(fake), [
      'lib/a.dart: weightTrend',
      'lib/c.dart: forecastSentence',
      'lib/c.dart: forecastWeightKg',
      'lib/d.dart: goalForecast',
    ]);
  });

  test('the trend, the confidence type and the day key import nothing from '
      'lib/features', () {
    for (final path in [
      _trendHome,
      'lib/core/utils/fact_confidence.dart',
      'lib/core/utils/day_key.dart',
    ]) {
      final imports = File(path)
          .readAsLinesSync()
          .where((l) => l.startsWith('import ') || l.startsWith('export '));
      expect(imports.where((l) => l.contains('features/')), isEmpty,
          reason: '$path must stay importable from lib/core');
    }
  });

  test('the registry names the forecast rules, their files and their tests',
      () {
    final lines = File(_registry).readAsStringSync().split('\n');
    String row(String start) => lines.firstWhere((l) => l.startsWith(start),
        orElse: () => fail('no registry row starts with "$start"'));
    final wants = <String, List<String>>{
      '| Weight trend |': [
        '`weightTrend` (`$_trendHome`)',
        'test/core/weight_trend_test.dart',
        '`goalForecastViewOf` (`$_viewHome`)',
        '`goalForecastProvider`',
      ],
      "| The forecast's current weight |": [
        '`forecastWeightKg` (`$_forecastHome`)',
        'test/profile/goal_forecast_test.dart',
        '`goalForecastViewOf` (`$_viewHome`)',
      ],
      '| Goal forecast and its one sentence |': [
        '`goalForecast` and `forecastSentence` (`$_forecastHome`)',
        'test/profile/goal_forecast_test.dart',
        'test/profile/forecast_sentence_test.dart',
        'lib/features/onboarding/target_weight_check.dart',
        '`goalForecastViewOf` (`$_viewHome`)',
        '`goalForecastProvider` (`$_providerHome`)',
        '`enable_one_forecast`, default OFF',
        'test/contracts/one_forecast_flag_off_identity_test.dart',
        'test/contracts/goal_forecast_provider_behavioral_test.dart',
      ],
      '| Weight trend (smoothed kg per week) |': ['`weightTrend`', 'AS1b'],
      // AS1b2 (OI-306): the goal-change stamp's one rule.
      '| The day the goal last changed |': [
        '`withGoalChangeStamp`',
        '`goalChangeDayKey`',
        '(`lib/features/profile/services/goal_change_stamp.dart`)',
        'test/contracts/goal_change_stamp_writer_to_reader_test.dart',
        'test/contracts/goal_change_stamp_flag_off_identity_test.dart',
        '`enable_goal_change_stamp`, default OFF',
      ],
    };
    wants.forEach((start, needles) {
      final r = row(start);
      for (final n in needles) {
        expect(r.contains(n), isTrue, reason: 'row "$start" lacks $n');
      }
    });
  });
  // ── AS1b4 (OI-712): good logging days, favourite foods, protein-short meal ─

  test('the logging facts have no reader in lib/ yet (AS2 adds the first)', () {
    final lib = _dartSources('lib');
    // Each name is defined where the registry says.
    final home = _strip(lib[_historyHome]!) + _strip(lib[_viewsHome]!);
    for (final name in _loggingFactNames) {
      expect(RegExp('(?<![A-Za-z0-9_\$])$name(?![A-Za-z0-9_\$])').hasMatch(home),
          isTrue,
          reason: '$name is no longer defined in the two nutrition-history '
              'files: fix the registry row and this list');
    }
    expect(loggingFactMentionsOutsideHomes(lib), isEmpty,
        reason: 'a reader of a logging fact appeared: add it to the registry '
            'row (docs/architecture/athlete-state.md) and to this test');
    // topFoods has its one caller, with no `slot:` (the all-slots list).
    expect(topFoodsSlotUses(lib), isEmpty);
  });

  test('the logging-fact scans are live', () {
    final fake = {
      'lib/a.dart': 'final g = days.where(isGoodLoggingDay);',
      'lib/b.dart': "import 'x.dart' show loggingConsistency;\n"
          '// proteinShortFact(days) in a comment\n'
          'final myMealSlots = 1; final weeks = 2; final favourites = 3;',
      'lib/c.dart': 'final n = day.mealSlots.length; ProteinShortMeal? m;',
      _historyHome: 'bool isGoodLoggingDay(NutritionDay day) => true;',
      _viewsHome: 'ProteinShortFact proteinShortFact(days) {}',
    };
    expect(loggingFactMentionsOutsideHomes(fake), [
      'lib/a.dart: isGoodLoggingDay',
      'lib/b.dart: loggingConsistency',
      'lib/c.dart: ProteinShortMeal',
      'lib/c.dart: mealSlots',
    ]);

    final calls = {
      // Today's shape: a plain call.
      'lib/ok.dart': 'foods: topFoods(inputs.rows, fromDay: a, toDay: b),',
      // A string argument that holds `)` and the word slot is not code.
      'lib/ok2.dart': "final f = topFoods(rows('a) slot:'), fromDay: 'slot', "
          'toDay: b);',
      // A comment and a longer name are not uses.
      'lib/ok3.dart': '// topFoods(rows, slot: s)\n'
          'final a = myTopFoods(1);',
      // Through an import alias it is still a use.
      'lib/alias.dart': 'final f = nh.topFoods(rows, fromDay: a, slot: s);',
      'lib/slot.dart': 'final f = topFoods(\n  rows.where((r) => ok(r)),\n'
          "  fromDay: a,\n  toDay: b,\n  slot: 'lunch',\n);",
      'lib/tear.dart': 'final f = topFoods; final g = f(rows, slot: s);',
      'lib/show.dart': "import 'nutrition_history.dart' show topFoods;",
      _historyHome: 'TopFoods topFoods(rows, {String? slot}) {}',
    };
    expect(topFoodsSlotUses(calls), [
      'lib/alias.dart: slot',
      'lib/show.dart: tear-off',
      'lib/slot.dart: slot',
      'lib/tear.dart: tear-off',
    ]);
  });

  test('one typed copy: nutrition_history.dart reads `meal_type` once, in '
      'mealRowSlot', () {
    final lib = _dartSources('lib');
    final h = _strip(lib[_historyHome]!);
    expect(quotedMealTypeKeys(h), 1,
        reason: 'a second read of the field in nutrition_history.dart: ask '
            'mealRowSlot instead (docs/plans/athlete-state-as1b4.md, D1)');
    final slice = functionSlice(h, 'String? mealRowSlot(');
    expect(slice, isNotEmpty);
    expect(quotedMealTypeKeys(slice), 1);
    expect(quotedMealTypeKeys(_strip(lib[_viewsHome]!)), 0);
    // Under lib/features/nutrition/ one more file tests the field's type next
    // to the key: the day sheet's list of one day's meals (left alone on
    // purpose, plan D1). A further copy fails here. A tripwire for a re-typed
    // copy, not a proof of behaviour: test/features/nutrition/
    // logging_facts_test.dart is that.
    final nutrition = {
      for (final e in lib.entries)
        if (e.key.startsWith('lib/features/nutrition/')) e.key: e.value,
    };
    expect(typedMealTypeFiles(nutrition), [_mealsForDayHome]);
  });

  test('the typed-copy scans are live', () {
    const slice = 'String? mealRowSlot(Map<dynamic, dynamic> countedRow) {\n'
        "  final type = countedRow['meal_type'];\n"
        '  return type is String ? mealSlotOf(type) : null;\n'
        '}\n';
    expect(quotedMealTypeKeys(slice), 1);
    expect(functionSlice('int a() {\n  return 1;\n}\n$slice\nint b() {\n}\n',
        'String? mealRowSlot('), slice);
    // A second read in any spelling raises the count.
    for (final copy in [
      'if (row["meal_type"] is String) {}',
      "final t = row['meal_type']; if (t is String) {}",
      "if (row.containsKey('meal_type')) {}",
      "if (row['meal_type'] != null) {}",
    ]) {
      expect(quotedMealTypeKeys('$slice$copy'), 2, reason: copy);
    }
    // A comment is not a read.
    expect(quotedMealTypeKeys(_strip("$slice// row['meal_type'] is String")), 1);
    expect(
        typedMealTypeFiles({
          'lib/features/nutrition/a.dart': "if (x['meal_type'] is String) {}",
          'lib/features/nutrition/b.dart': 'if (x["meal_type"] is! String) {}',
          'lib/features/nutrition/c.dart':
              "final t = x['meal_type']; // x['meal_type'] is String",
          'lib/features/nutrition/d.dart': "x['meal_type'] = 'lunch';",
        }),
        ['lib/features/nutrition/a.dart', 'lib/features/nutrition/b.dart']);
  });

  test('the registry names the logging facts, their functions and their tests',
      () {
    final lines = File(_registry).readAsStringSync().split('\n');
    String row(String start) => lines.firstWhere((l) => l.startsWith(start),
        orElse: () => fail('no registry row starts with "$start"'));
    const t1 = 'test/contracts/nutrition_history_as1b4_characterisation_test.dart';
    const t2 = 'test/features/nutrition/logging_facts_test.dart';
    final wants = <String, List<String>>{
      '| Good logging day, and the ask |': [
        '`isGoodLoggingDay`',
        '`NutritionDay.mealSlots`',
        '`mealRowSlot`',
        '`meetsLoggingAsk`',
        '(`$_historyHome`)',
        'none until AS2',
        t2,
      ],
      '| Favourite foods per meal: the list |': [
        '`topFoods`',
        '`slot`',
        '`TopFoods.favourites`',
        '(`$_historyHome`)',
        'none until AS2',
        t1,
        t2,
      ],
      '| Protein-short meal: the rule |': [
        '`proteinShortFact`',
        '(`$_viewsHome`)',
        '`slotProteinLine`',
        t1,
        t2,
      ],
      '| Good logging days per week |': ['`loggingConsistency`', 'AS1b4'],
      '| Favourite foods per meal |': ['`favouriteFoodsConfidence`', 'AS1b4'],
      '| Protein-short meal |': ['`proteinShortFact`', 'AS1b4'],
    };
    wants.forEach((start, needles) {
      final r = row(start);
      for (final n in needles) {
        expect(r.contains(n), isTrue, reason: 'row "$start" lacks $n');
      }
    });
  });
}
