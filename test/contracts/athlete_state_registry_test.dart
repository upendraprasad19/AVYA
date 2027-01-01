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
// AS6d-1 (OI-300): the review's safety flags read the trend and the weight.
const _reviewSafetyHome = 'lib/features/profile/services/review_safety.dart';
const _reviewFindingsHome =
    'lib/features/profile/services/progress_review_findings.dart';
// AS6e-1c: hands the findings their facts.
const _reviewInputsHome =
    'lib/features/profile/providers/progress_review_inputs_provider.dart';
// OI-793: the six sections under a review (pure).
const _reviewSectionsHome =
    'lib/features/profile/services/progress_review_sections.dart';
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
  // AS2b2 (OI-299): the Captain's Log names the rate (`_logHome`) and words it
  // (`_logTextHome`); neither may call `weightTrend` (pinned below).
  // AS4a-1: the daily burn is the trend's second reader.
  'weight_trend.dart': {
    _forecastHome,
    _viewHome,
    _logHome,
    _logTextHome,
    _burnHome,
    _burnCardHome, // AS4a-4: the least movement the app calls one
    _paceHome, // AS8b: the forecast's trend, handed in
    _reviewSafetyHome,
    _reviewFindingsHome,
    _reviewSectionsHome, // OI-793
  },
  'daily_burn.dart': {
    _burnProviderHome,
    _logHome,
    _logTextHome,
    _burnCardHome,
    'lib/features/profile/providers/low_food_days_provider.dart', // how long an answer is kept
  },
  'daily_burn_provider.dart': {
    _logProviderHome,
    _proposalsHome,
    'lib/features/profile/widgets/captains_log/low_food_day_card.dart', // the days to ask about
  },
  'goal_forecast.dart': {_viewHome, _reviewSafetyHome},
  // AS1b4 (OI-712): the two nutrition-history files state learned facts too.
  // AS1c pattern (OI-719): the usual training weekdays state a fact too.
  'fact_confidence.dart': {
    _trendHome,
    _historyHome,
    _viewsHome,
    _patternHome,
    _logHome,
    _logTextHome,
    _habitsHome, // usual sleep and steps (AS2d4)
    _liftHome, // how a lift moves (AS5a-2)
    _burnHome, // what the user burns (AS4a-1)
    _reviewFindingsHome,
  },
  // AS5a-2: the lift rule, its one reader of the box, the log and the findings
  // of the Progress Review (AS6e-1a).
  'lift_progress.dart': {
    _liftReaderHome,
    _logHome,
    _logTextHome,
    _reviewFindingsHome,
    _reviewSectionsHome, // OI-793: each lift in the review
    _paceHome, // AS8b: how many lifts fell
  },
  'lift_progress_reader.dart': {
    _logProviderHome,
    _proposalsHome,
    _reviewInputsHome, // OI-793
  },
  // ... read by the Captain's Log (AS2b1, OI-299) and the training-days
  // suggestion (AS5b-2).
  'training_pattern.dart': {
    _logHome,
    _logProviderHome,
    _daysRuleHome,
    _proposalsHome,
  },
  // R1: when the workouts BEGIN, for the suggestion of the usual training time.
  // Home's warning and the log keep `usualTrainingHour` (the hour of the finish).
  'usual_start.dart': {
    'lib/features/train/services/usual_start_reader.dart',
    _proposalsHome,
    'lib/features/profile/widgets/proposal_cards.dart', // the payload key
  },
  'usual_start_reader.dart': {_proposalsHome},
};

/// AS3a: the proposal catalogue and the engine (both pure).
const _proposalCatalogueHome =
    'lib/features/profile/services/proposal_catalogue.dart';
const _proposalEngineHome = 'lib/features/profile/services/proposal_engine.dart';

/// The Captain's Log (AS2b1): the entries (pure), their words, the provider.
const _logHome = 'lib/features/profile/services/captains_log.dart';
const _logTextHome = 'lib/features/profile/services/captains_log_text.dart';
/// AS4a-1: what the user burns (pure), and its one provider.
const _burnHome = 'lib/features/profile/services/daily_burn.dart';
const _burnCardHome = 'lib/features/profile/services/burn_proposal.dart';

/// AS8b: a slower pace when the lifts fall (pure).
const _paceHome = 'lib/features/profile/services/pace_proposal.dart';
const _burnProviderHome =
    'lib/features/profile/providers/daily_burn_provider.dart';
const _habitsHome = 'lib/features/profile/services/health_habits.dart';
const _liftHome = 'lib/shared/repositories/plan_engine/lift_progress.dart';
const _liftReaderHome =
    'lib/shared/repositories/plan_engine/lift_progress_reader.dart';
const _daysRuleHome =
    'lib/features/train/services/training_days_proposal.dart';
const _proposalsHome =
    'lib/features/profile/providers/proposals_provider.dart';
const _logProviderHome =
    'lib/features/profile/providers/captains_log_provider.dart';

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
List<String> formulaNameMentions(Map<String, String> sources) =>
    nameMentions(sources, 'calculateTargets');

/// The same for any [wanted] name.
List<String> nameMentions(Map<String, String> sources, String wanted) {
  final name = RegExp('(?<![A-Za-z0-9_\$])$wanted(?![A-Za-z0-9_\$])');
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
const _usualFoodsHome =
    'lib/features/nutrition/services/usual_foods_for_plan.dart';
const _proteinMealHome = 'lib/features/nutrition/services/protein_meal.dart';
const _historyProviderHome =
    'lib/features/nutrition/providers/nutrition_history_provider.dart';
const _mealsForDayHome =
    'lib/features/nutrition/repositories/nutrition_repository.dart';

/// The names AS1b4 adds. In `lib/`, outside the two files that define them,
/// only the Captain's Log (AS2b1) and the usual foods (AS4b-2) may use one. Three field names are
/// ordinary words and are left out: `weeks` (a field of a record that only
/// `loggingConsistency` gives, so a reader of it names something in this
/// list), and `favourites` and `days` (fields of `TopFoods` and `FoodStat`,
/// which a widget already holds: [foodFieldReaders] scans for those two).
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
  'proteinFullDays',
  'kProteinShortHighDays',
];

/// `path: name` for every mention of an AS1b4 name as a WORD (a call, a
/// tear-off, an alias, a `show` clause, a re-export) outside its two homes, on
/// [codeOnly] text with the strings KEPT: a name in plain string text is a
/// mention too (the stricter reading; no screen text holds these code words).
List<String> loggingFactMentionsOutsideHomes(Map<String, String> sources) {
  final hits = <String>[];
  sources.forEach((path, src) {
    if (path == _historyHome || path == _viewsHome) return;
    // A file without the letters of any name cannot mention one.
    if (!_loggingFactNames.any(src.contains)) return;
    final code = codeOnly(src, blankStrings: false);
    for (final name in _loggingFactNames) {
      if (RegExp('(?<![A-Za-z0-9_\$])$name(?![A-Za-z0-9_\$])').hasMatch(code)) {
        hits.add('$path: $name');
      }
    }
  });
  return hits..sort();
}

/// [src] as code alone, read as Dart reads it, in one pass:
///
/// - comments are removed (`//` to the line end, `/* */` nested), and a `//`
///   or `/*` inside a string literal is text, not a comment;
/// - with [blankStrings], the text of every string literal is removed, so a
///   `)` or a word inside a string cannot be read as code, while the CODE of
///   its interpolations is kept (a call inside `${...}` stays a call, and
///   `$name` leaves `name`);
/// - a raw string has no escape and no interpolation, and a triple-quoted
///   string runs across lines.
///
/// The older scans of this file use `_strip`, a per-line rule. The AS1b4 scans
/// use this one: a call inside an interpolation and code after a `//` inside a
/// string were both invisible to the first version (code review CR-4, CR-7).
String codeOnly(String src, {bool blankStrings = true}) =>
    (_CodeScanner(src, blankStrings)..code(inInterpolation: false))
        .out
        .toString();

class _CodeScanner {
  _CodeScanner(this.src, this.blankStrings);

  final String src;
  final bool blankStrings;
  final out = StringBuffer();
  var i = 0;

  static final _word = RegExp(r'[A-Za-z0-9_$]');
  static final _nameStart = RegExp(r'[A-Za-z_]');
  static final _nameRest = RegExp(r'[A-Za-z0-9_]');

  bool _at(String s) => src.startsWith(s, i);

  /// Code to the end of [src] or, [inInterpolation], through the `}` that
  /// closes the interpolation just opened.
  void code({required bool inInterpolation}) {
    var depth = 0;
    while (i < src.length) {
      if (_at('//')) {
        while (i < src.length && src[i] != '\n') {
          i++;
        }
        continue;
      }
      if (_at('/*')) {
        var open = 0;
        do {
          if (_at('/*')) {
            open++;
            i += 2;
          } else if (_at('*/')) {
            open--;
            i += 2;
          } else {
            i++;
          }
        } while (i < src.length && open > 0);
        out.write(' ');
        continue;
      }
      final c = src[i];
      if (c == "'" || c == '"') {
        _string();
        continue;
      }
      if (inInterpolation) {
        if (c == '{') depth++;
        if (c == '}') {
          if (depth == 0) {
            i++;
            return;
          }
          depth--;
        }
      }
      out.write(c);
      i++;
    }
  }

  /// One string literal; `src[i]` is its opening quote.
  void _string() {
    final raw =
        i > 0 && src[i - 1] == 'r' && (i < 2 || !_word.hasMatch(src[i - 2]));
    final quote = src[i];
    final triple = _at(quote * 3);
    final close = triple ? quote * 3 : quote;
    out.write(close);
    i += close.length;
    while (i < src.length && !_at(close)) {
      final c = src[i];
      // A single-line literal that never closes ends with its line.
      if (!triple && c == '\n') return;
      if (!raw && c == r'\') {
        final end = i + 2 > src.length ? src.length : i + 2;
        if (!blankStrings) out.write(src.substring(i, end));
        i = end;
        continue;
      }
      if (!raw && c == r'$' && i + 1 < src.length) {
        if (src[i + 1] == '{') {
          out.write(blankStrings ? ' ' : r'${');
          i += 2;
          code(inInterpolation: true);
          out.write(blankStrings ? ' ' : '}');
          continue;
        }
        if (_nameStart.hasMatch(src[i + 1])) {
          var j = i + 1;
          while (j < src.length && _nameRest.hasMatch(src[j])) {
            j++;
          }
          out.write(blankStrings
              ? ' ${src.substring(i + 1, j)} '
              : src.substring(i, j));
          i = j;
          continue;
        }
      }
      if (!blankStrings) out.write(c);
      i++;
    }
    if (i < src.length) {
      out.write(close);
      i += close.length;
    }
  }
}

/// Every use of `topFoods` outside its home that is not a plain call without
/// `slot:`: `path: tear-off` when the word is not followed by `(` (a tear-off,
/// an alias, a `show` clause), `path: slot` when the paren-balanced argument
/// text of a call names `slot`. On [codeOnly] text: comments removed, string
/// text blanked, the code of an interpolation kept.
List<String> topFoodsSlotUses(Map<String, String> sources) {
  final hits = <String>[];
  final word = RegExp(r'(?<![A-Za-z0-9_$])topFoods(?![A-Za-z0-9_$])');
  sources.forEach((path, src) {
    if (path == _historyHome) return;
    if (!src.contains('topFoods')) return;
    final code = codeOnly(src);
    for (final m in word.allMatches(code)) {
      var i = m.end;
      while (i < code.length && RegExp(r'\s').hasMatch(code[i])) {
        i++;
      }
      if (i >= code.length || code[i] != '(') {
        hits.add('$path: tear-off');
        continue;
      }
      final args = _parenText(code, i);
      if (RegExp(r'(?<![A-Za-z0-9_$])slot(?![A-Za-z0-9_$])').hasMatch(args)) {
        hits.add('$path: slot');
      }
    }
  });
  return hits..sort();
}

/// The paren-balanced text that starts at the `(` at [open] in [code]
/// (to the end of [code] when it never closes).
String _parenText(String code, int open) {
  var depth = 0;
  var i = open;
  for (; i < code.length; i++) {
    if (code[i] == '(') depth++;
    if (code[i] == ')' && --depth == 0) break;
  }
  return code.substring(open, i < code.length ? i + 1 : code.length);
}

/// Readers of the two fields AS1b4 adds to types a widget ALREADY holds
/// (`HistoryTopFoods` has the `TopFoods` and its `FoodStat`s), outside the
/// file that defines them, on [codeOnly] text:
///
/// - `path: favourites` for ANY use of the word in code: an accessor, a
///   cascade, every form of pattern (`TopFoods(:favourites)`, `(:final
///   favourites)`, `TopFoods(favourites: f)`), a named argument, a local of
///   that name. No file outside the home uses the word today, so the scan is
///   closed on every side instead of listing shapes (the delta review found
///   four pattern shapes a list of two had missed, D-1). A longer name
///   (`favouritesCount`) and plain string text are not the word.
/// - in a file that names `FoodStat`, `TopFoods`, `mostLogged` or
///   `topProtein`:
///   - `path: days of <receiver>` for a `.days` accessor, unless its receiver
///     is `data` or `this` (the History data's own list of days, the only
///     `.days` those files read today);
///   - `path: days in a pattern` for a field pattern in its short form
///     (`(:days)`, `(:final days)`, after a `(` or a `,`) and for the word
///     `days` anywhere in the parentheses after `FoodStat` (`FoodStat(days:
///     d)` as a pattern, and a `FoodStat` built outside its home), a member of
///     something else left out (`FoodStat(count: data.days)`).
///
/// A tripwire, not a type check. Two limits, both stated to the reviews: a
/// `FoodStat` handed on to a file that names none of the four words is not
/// seen, and nor is one held in a local that is itself named `data`.
List<String> foodFieldReaders(Map<String, String> sources) {
  final hits = <String>{};
  final favourites = RegExp(r'(?<![A-Za-z0-9_$])favourites(?![A-Za-z0-9_$])');
  final days = RegExp(r'\.\s*days(?![A-Za-z0-9_$])');
  final shortDays =
      RegExp(r'[(,]\s*:[^,()]*?(?<![A-Za-z0-9_$])days(?![A-Za-z0-9_$])');
  final foodStatParen = RegExp(r'(?<![A-Za-z0-9_$])FoodStat\s*\(');
  final daysWord = RegExp(r'(?<![A-Za-z0-9_$.])days(?![A-Za-z0-9_$])');
  const foodWords = ['FoodStat', 'TopFoods', 'mostLogged', 'topProtein'];
  final holdsFoods = RegExp(
      '(?<![A-Za-z0-9_\$])(?:${foodWords.join('|')})(?![A-Za-z0-9_\$])');
  sources.forEach((path, src) {
    if (path == _historyHome) return;
    // A file without the letters of any of these cannot hold a hit.
    if (!src.contains('favourites') && !foodWords.any(src.contains)) return;
    final code = codeOnly(src);
    if (favourites.hasMatch(code)) hits.add('$path: favourites');
    if (!holdsFoods.hasMatch(code)) return;
    for (final m in days.allMatches(code)) {
      final before =
          code.substring(0, m.start).replaceFirst(RegExp(r'[\s?!.]+$'), '');
      final receiver =
          RegExp(r'[A-Za-z0-9_$]+$').firstMatch(before)?.group(0) ??
              'an expression';
      if (receiver == 'data' || receiver == 'this') continue;
      hits.add('$path: days of $receiver');
    }
    if (shortDays.hasMatch(code)) hits.add('$path: days in a pattern');
    for (final m in foodStatParen.allMatches(code)) {
      if (daysWord.hasMatch(_parenText(code, m.end - 1))) {
        hits.add('$path: days in a pattern');
      }
    }
  });
  return hits.toList()..sort();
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

// ── AS1c1 (OI-704): the training hour and the streak warning ────────────────

const _hourHome = 'lib/features/train/services/training_hour.dart';
const _hourRepo = 'lib/features/train/repositories/workout_repository.dart';
const _hourNotifier = 'lib/features/home/providers/home_provider.dart';
const _hourBanner = 'lib/shared/widgets/streak_warning_banner.dart';
const _hourFiles = [_hourHome, _hourRepo, _hourNotifier, _hourBanner];

String _noSpace(String s) => s.replaceAll(RegExp(r'\s+'), '');

/// The repository method that hands out the newest training hours, with ALL
/// white space removed (so a re-wrapped line is the same text): from its
/// return type to the brace that closes it. Empty when the method is not
/// found.
String recentHoursMethod(String code) {
  const signature = 'List<int> getRecentWorkoutCompletionHours(';
  final start = code.indexOf(signature);
  if (start < 0) return '';
  final end = code.indexOf('\n  }\n', start);
  if (end < 0) return '';
  return _noSpace(code.substring(start, end + 4));
}

const kRecentHoursMethod =
    'List<int>getRecentWorkoutCompletionHours({intlimit=10}){'
    'returnrecentCompletionHours(getWorkoutLogs(),limit:limit);}';

/// The text of `class StreakWarningEligibilityNotifier`, to the brace that
/// closes it. Empty when the class is not found.
String streakNotifierSlice(String code) {
  final start = code.indexOf('class StreakWarningEligibilityNotifier');
  if (start < 0) return '';
  final end = code.indexOf('\n}\n', start);
  return end < 0 ? code.substring(start) : code.substring(start, end + 3);
}

/// What is wrong with [code] (comment-free) as a reader of the IST clock:
/// each of [needs] must be present, none of [bans] may be, and it may read no
/// `.hour` of anything (the one clock read is `istHourNow()`, in the rule
/// file). White space is ignored. Empty when nothing is wrong.
List<String> istClockReaderProblems(
  String code, {
  required List<String> needs,
  required List<String> bans,
}) {
  final flat = code.replaceAll(RegExp(r'\s+'), '');
  final hours = RegExp(r'\.hour(?![A-Za-z0-9_])').allMatches(flat).length;
  return [
    for (final n in needs)
      if (!flat.contains(n)) 'lacks $n',
    for (final b in bans)
      if (flat.contains(b)) 'has $b',
    if (hours != 0) '$hours `.hour` reads',
  ];
}

const _notifierNeeds = [
  'usualTrainingHour(',
  'kUsualHourSessions',
  'streakWarningDue(',
  'istHourNow()',
];
const _notifierBans = [
  'DateTime.now(',
  'nowWall(',
  'istNow(',
  '.toLocal(',
  '.sort(',
  'TimeOfDay',
  'fromMillisecondsSinceEpoch',
  '_evaluate',
];
const _bannerNeeds = ['streakWarningHoursLeft(', 'istHourNow()'];
const _bannerBans = ['DateTime.now(', 'nowWall(', 'istNow(', 'shouldShow'];

/// The files of [sources] that read the hour of a value moved to the device
/// zone (`.toLocal().hour`, any white space), comments and strings removed.
List<String> deviceZoneHourFiles(Map<String, String> sources) {
  final re = RegExp(r'\.toLocal\(\)\.hour(?![A-Za-z0-9_])');
  return [
    for (final e in sources.entries)
      if (re.hasMatch(codeOnly(e.value).replaceAll(RegExp(r'\s+'), ''))) e.key,
  ]..sort();
}

// ── AS1c pattern (OI-719): the usual training weekdays ──────────────────────

const _patternHome = 'lib/features/train/services/training_pattern.dart';

/// The names the pattern file hands out. In lib/, outside the home, only the
/// Captain's Log (AS2b1) may use one.
const _patternNames = <String>[
  'TrainingPattern',
  'trainingPattern',
  'sessionDayOf',
  'sessionDaysOf',
  'kPatternWindowDays',
  'kPatternLowSessions',
  'kPatternUsableSessions',
  'kPatternUsableSpanDays',
  'kPatternHighSessions',
  'kPatternHighSpanDays',
  'kPatternRecentDays',
  'kUsualWeekdayMinSessions',
];

/// `path: name` for every mention of a pattern name as a WORD (a call, a
/// tear-off, an alias, a `show` clause) outside its home, on [codeOnly] text
/// with the strings kept.
List<String> patternMentionsOutsideHome(Map<String, String> sources) {
  final hits = <String>[];
  sources.forEach((path, src) {
    if (path == _patternHome) return;
    if (!_patternNames.any(src.contains)) return;
    final code = codeOnly(src, blankStrings: false);
    for (final name in _patternNames) {
      if (RegExp('(?<![A-Za-z0-9_\$])$name(?![A-Za-z0-9_\$])').hasMatch(code)) {
        hits.add('$path: $name');
      }
    }
  });
  return hits..sort();
}

/// Tokens the pure pattern file may not contain (comments and strings
/// removed, white space ignored, case-sensitive: `Duration(` and
/// `DateTime.utc(` are allowed and are not matched by these).
const _patternBans = <String>[
  'DateTime(',
  'DateTime.now(',
  'DateTime.parse(',
  'tryParse(',
  'fromMillisecondsSinceEpoch(',
  '.toLocal(',
  'Hive',
  'duration',
];

/// The stored field no pattern rule may read (OI-721).
const _patternBannedKey = 'duration_seconds';

/// Whether [src] names [_patternBannedKey] anywhere: code, a string or a
/// comment. `bannedIn` blanks strings, so it cannot see `row['<the key>']`.
bool namesBannedPatternKey(String src) => src.contains(_patternBannedKey);

List<String> bannedIn(String src, List<String> bans) {
  final flat = codeOnly(src).replaceAll(RegExp(r'\s+'), '');
  return [
    for (final b in bans)
      if (flat.contains(b)) b,
  ];
}

/// The `import` targets of [src], in order.
List<String?> importsOf(String src) =>
    RegExp('^import\\s+[\'"]([^\'"]+)[\'"]', multiLine: true)
        .allMatches(src)
        .map((m) => m.group(1))
        .toList();

void main() {
  test('the calorie formula has exactly one caller in lib/: targetsFor', () {
    final lib = _dartSources('lib');
    expect(lib.length, greaterThan(300), reason: 'the scan saw the tree');
    final calls = formulaCalls(lib);
    expect(calls, hasLength(1),
        reason: 'every site reaches the formula through targetsFor '
            '($_home). Direct calls found: $calls');
    expect(calls.single.startsWith('$_home:'), isTrue, reason: '$calls');

    // ...and that one call sits inside targetsFor, forwards all nine fields and
    // the burn the correction asks for (AS4a-3).
    final home = _strip(lib[_home]!).replaceAll(RegExp(r'\s+'), ' ');
    expect(
        home.contains('NutritionTargets targetsFor(TargetInputs i) { '
            'return BmrCalculator.calculateTargets( '
            'weightKg: i.weightKg, heightCm: i.heightCm, age: i.age, '
            'gender: i.gender, activityLevel: i.activityLevel, goal: i.goal, '
            'pacePreference: i.pacePreference, '
            'targetWeightKg: i.targetWeightKg, '
            'bodyFatPercent: i.bodyFatPercent, '
            'tdeeKcal: _correctedTdee(i), ); }'),
        isTrue);
    // The formula's own burn has one caller too: what is learned from the logs
    // is compared with it, and a second copy could drift.
    expect([
      for (final MapEntry(:key, :value) in lib.entries)
        if (key != 'lib/core/utils/bmr_calculator.dart' &&
            _strip(value).contains(RegExp(r'\b(formulaTdee|calculateTdee)\(')))
          key,
    ], [_home]);
  });

  test('the two keys of the burn correction are named in their rule and in the '
      'one adapter, nowhere else in lib/ (AS4a-3)', () {
    final named = {
      for (final MapEntry(:key, :value) in _dartSources('lib').entries)
        if (_strip(value).contains(RegExp('burn_correction_(pct|basis)'))) key,
    };
    expect(named, {_home, 'lib/core/utils/burn_correction_rule.dart'});
    // Through their constants: the rule, its writer, the two comparisons, and of
    // AS4a-4 the payload of the card and the line that names the stored pair.
    final used = {
      for (final MapEntry(:key, :value) in _dartSources('lib').entries)
        if (_strip(value).contains(RegExp(r'\bkBurnCorrection(Pct|Basis)Key\b')))
          key,
    };
    expect(used, {
      'lib/core/utils/burn_correction_rule.dart',
      'lib/features/profile/services/burn_correction.dart',
      'lib/features/profile/services/profile_target_recompute.dart',
      'lib/features/profile/services/target_impact.dart',
      'lib/features/profile/providers/proposals_provider.dart',
      'lib/features/profile/widgets/burn_correction_line.dart',
    });
    // Nothing of the coach writes one or speaks of it (ADR-0012).
    expect([
      for (final MapEntry(:key, :value) in _dartSources('lib/features/ai_coach')
          .entries)
        if (_strip(value).contains(RegExp('burn_?correction', caseSensitive: false)))
          key,
    ], isEmpty);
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

  // OI-711: the day a goal is reached is worked out in ONE file. These two names
  // are reached through files that half the app imports, so an import scan
  // cannot guard them.
  test('the two rules behind a goal date are named only where they are defined '
      'and in the forecast', () {
    final lib = _dartSources('lib');
    for (final (name, home) in [
      ('projectGoalDate', 'lib/core/utils/bmr_calculator.dart'),
      ('canProjectGoalDate', 'lib/features/onboarding/target_weight_check.dart'),
    ]) {
      final files = {
        for (final m in nameMentions(lib, name)) m.substring(0, m.lastIndexOf(':')),
      };
      expect(files, {home, _forecastHome}, reason: name);
    }
  });

  test('that scan is live: a call, a tear-off, an alias, a list of functions and '
      'a name with a line break after it are found; a longer name and a comment '
      'are not', () {
    final fake = {
      'lib/a.dart': 'final p = b.BmrCalculator.projectGoalDate(currentKg: 1);',
      'lib/b.dart': 'final f = BmrCalculator.projectGoalDate;',
      'lib/c.dart': 'final g = pairs.where(canProjectGoalDate);',
      'lib/d.dart': 'final p = BmrCalculator.projectGoalDate\n    (currentKg: 1);',
      'lib/e.dart': 'final all = [canProjectGoalDate, other];',
      'lib/f.dart': '// projectGoalDate and canProjectGoalDate\n'
          'final reprojectGoalDate = 1; projectGoalDateLabel();',
    };
    expect(nameMentions(fake, 'projectGoalDate'),
        ['lib/a.dart:1', 'lib/b.dart:1', 'lib/d.dart:1']);
    expect(nameMentions(fake, 'canProjectGoalDate'),
        ['lib/c.dart:1', 'lib/e.dart:1']);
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
    // The view calls all four rules; no other file calls any, but the daily
    // burn, which reads the weight trend (AS4a-1), and the review's safety
    // flags, which read it and the current weight (AS6d-1).
    final view = _strip(lib[_viewHome]!);
    for (final name in _ruleHomes.keys) {
      expect(RegExp('\\b$name\\(').hasMatch(view), isTrue,
          reason: 'the view no longer calls $name: fix the registry row');
    }
    expect(ruleUsesOutsideHome(Map.of(lib)..remove(_viewHome)), [
      '$_burnHome: weightTrend',
      '$_reviewSafetyHome: forecastWeightKg',
      '$_reviewSafetyHome: weightTrend',
    ]);
    // The call scan above sees only `name(`. This one sees every spelling.
    expect(ruleFileImportsOutsideAllowlist(lib), isEmpty);
  });

  // AS4a-1: one function computes the burn, one hands out the reading of the
  // week, one provider asks for it.
  test('the daily burn: one rule, one reading a week, one provider', () {
    final lib = {
      for (final e in _dartSources('lib').entries) e.key: _strip(e.value),
    };
    List<String> callers(String name) => [
          for (final e in lib.entries)
            if (RegExp('\\b$name\\b').hasMatch(e.value)) e.key,
        ]..sort();
    expect(callers('dailyBurnOf'), [_burnProviderHome, _burnHome]);
    expect(callers('dailyBurnThisWeek'), [_burnProviderHome, _burnHome]);
    expect(callers('dailyBurnProvider'),
        [_logProviderHome, _burnProviderHome, _proposalsHome]);
    expect(callers('burnShownFromKg'),
        [_burnProviderHome, 'lib/features/profile/services/calorie_safety.dart']);
    // The energy of a kilogram and the calorie floor have one home each.
    const formula = 'lib/core/utils/bmr_calculator.dart';
    expect(callers('kcalPerKgBodyWeight'), [formula, _burnCardHome, _burnHome]);
    expect(callers('calorieFloorOf'),
        [formula, _burnProviderHome, _reviewFindingsHome, _reviewSectionsHome]);
    expect([
      for (final e in lib.entries)
        if (RegExp(r'\b7700\b').hasMatch(e.value)) e.key,
    ], unorderedEquals([
      formula,
      // Words on a sheet: how the pace's deficit is worked out.
      'lib/features/profile/screens/profile/pace_detail_sheet.dart',
    ]));
  });

  // AS2b2 (OI-299): naming a rate is a rule of the trend's file, not of the
  // forecast, so it is not in [_ruleHomes].
  test('the readers of weightMovementOf', () {
    final readers = [
      for (final e in _dartSources('lib').entries)
        if (e.key != _trendHome &&
            RegExp(r'\bweightMovementOf\b').hasMatch(_strip(e.value)))
          e.key,
    ]..sort();
    expect(readers,
        [_logHome, _burnHome, _paceHome, _reviewFindingsHome,
          _reviewSafetyHome]);
    final lib = _dartSources('lib');
    String collapse(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();
    String import(String path) => collapse(
        RegExp(r"import '[^']*weight_trend\.dart'[^;]*;")
            .firstMatch(_strip(lib[path]!))!
            .group(0)!);
    const from = "import 'package:icanbefitter/core/utils/weight_trend.dart'";
    expect(import(_logHome),
        '$from show WeightMovement, WeightTrend, kWeightTrendMinCentreGapDays, '
        'weightMovementOf;');
    expect(import(_logTextHome), '$from show WeightMovement;');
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
    // The view file is imported by the provider and by the Progress Review's
    // findings, which are handed a view (AS6e-1a).
    final viewImporters = [
      for (final e in lib.entries)
        if (RegExp('[\'"](?:[^\'"]*/)?goal_forecast_view\\.dart[\'"]')
            .hasMatch(_strip(e.value)))
          e.key,
    ]..sort();
    expect(viewImporters, [_providerHome, _reviewFindingsHome]);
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
        'test/profile/one_forecast_sites_test.dart',
        'test/contracts/goal_forecast_provider_behavioral_test.dart',
      ],
      '| Weight trend (smoothed kg per week) |': ['`weightTrend`', 'AS1b'],
      // AS1b2 (OI-306): the goal-change stamp's one rule.
      '| The day the goal last changed |': [
        '`withGoalChangeStamp`',
        '`goalChangeDayKey`',
        '(`lib/features/profile/services/goal_change_stamp.dart`)',
        'test/contracts/goal_change_stamp_writer_to_reader_test.dart',
        'test/contracts/goal_change_stamp_sync_writer_to_reader_test.dart',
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

  test('the logging facts have eight readers in lib/: the Captain\'s Log (AS2b1), '
      'the usual foods of a diet plan (AS4b-2), its protein meal (AS4b-3), the '
      'daily burn (AS4a-1), its low days (web check O3), the ask for food in the log (AS4a-5), the findings '
      'of the Progress Review (AS6e-1a) and their facts (AS6e-1c)',
      () {
    final lib = _dartSources('lib');
    // Each name is defined where the registry says.
    final home = _strip(lib[_historyHome]!) + _strip(lib[_viewsHome]!);
    for (final name in _loggingFactNames) {
      expect(RegExp('(?<![A-Za-z0-9_\$])$name(?![A-Za-z0-9_\$])').hasMatch(home),
          isTrue,
          reason: '$name is no longer defined in the two nutrition-history '
              'files: fix the registry row and this list');
    }
    expect(loggingFactMentionsOutsideHomes(lib), [
      '$_burnHome: isGoodLoggingDay',
      'lib/features/profile/services/low_food_days.dart: isGoodLoggingDay',
      '$_burnCardHome: LoggingWeek',
      '$_burnCardHome: kGoodLoggingDaysAskPerWeek',
      '$_burnCardHome: meetsLoggingAsk',
      '$_reviewInputsHome: loggingConsistency',
      '$_reviewInputsHome: proteinShortFact',
      '$_proposalsHome: kGoodLoggingDaysAskPerWeek',
      '$_proposalsHome: loggingConsistency',
      '$_logProviderHome: loggingConsistency',
      '$_logProviderHome: proteinFullDays', // the same, protein by meal
      '$_logProviderHome: proteinShortFact',
      '$_logHome: LoggingConsistency',
      '$_logHome: ProteinShortFact',
      '$_logHome: favouriteFoodsConfidence',
      '$_logHome: itemisedDays', // how far the usual foods are (AS4a-2)
      '$_reviewFindingsHome: LoggingConsistency',
      '$_reviewFindingsHome: ProteinShortFact',
      '$_reviewFindingsHome: isGoodLoggingDay',
      '$_reviewFindingsHome: meetsLoggingAsk',
      '$_usualFoodsHome: favouriteFoodsConfidence',
      '$_usualFoodsHome: kLoggingWindowDays',
      '$_proteinMealHome: mealSlots',
      '$_proteinMealHome: proteinShortFact',
      '$_historyProviderHome: kLoggingWindowDays', // recentNutritionDays
      '$_logTextHome: kLoggingWindowDays', // the entry's detail line
    ]..sort(),
        reason: 'a reader of a logging fact appeared: add it to the registry '
            'row (docs/architecture/athlete-state.md) and to this test');
    // topFoods: the History data calls it with no `slot:` (the all-slots list),
    // as do the usual foods of a diet plan (AS4b-2), the Captain's Log once a meal.
    expect(topFoodsSlotUses(lib), ['$_logProviderHome: slot']);
    // The scan leaves the History call out because that call is plain, not because it reads
    // nothing: the code-only text still holds the call, and the data's days.
    const provider =
        'lib/features/nutrition/providers/nutrition_history_provider.dart';
    const sections =
        'lib/features/nutrition/widgets/history/history_sections.dart';
    expect(
        RegExp(r'(?<![A-Za-z0-9_$])topFoods\(')
            .allMatches(codeOnly(lib[provider]!))
            .length,
        1);
    expect(RegExp(r'\bdata\.days\b').hasMatch(codeOnly(lib[sections]!)), isTrue);
    expect(RegExp(r'\bfoods\.mostLogged\b').hasMatch(codeOnly(lib[sections]!)),
        isTrue);
    // The widget that draws the food lists holds a TopFoods and its FoodStats:
    // it reads neither new field.
    expect(foodFieldReaders(lib),
        ['$_logHome: favourites', '$_usualFoodsHome: favourites']..sort(),
        reason: 'a reader of TopFoods.favourites or FoodStat.days appeared: '
            'add it to the registry row and to this test');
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
      // White space before the paren is still a call (not a tear-off).
      'lib/space.dart': 'final f = topFoods (rows, fromDay: a, slot: s);',
      'lib/space2.dart': 'final f = topFoods\n    (rows, fromDay: a, slot: s);',
      'lib/space_ok.dart': 'final f = topFoods (rows, fromDay: a, toDay: b);',
      // A longer name that holds the letters `slot` is not the parameter.
      'lib/ok4.dart': 'final f = topFoods(timeslots, fromDay: slotted, '
          'toDay: mySlot);',
      _historyHome: 'TopFoods topFoods(rows, {String? slot}) {}',
    };
    expect(topFoodsSlotUses(calls), [
      'lib/alias.dart: slot',
      'lib/show.dart: tear-off',
      'lib/slot.dart: slot',
      'lib/space.dart: slot',
      'lib/space2.dart: slot',
      'lib/tear.dart: tear-off',
    ]);

    // A call inside a string interpolation is code (code review CR-4), with
    // quotes of its own inside it, in either kind of string.
    final inStrings = {
      'lib/interp.dart': r"final t = '${topFoods(rows, fromDay: 'a', "
          r"toDay: 'b', slot: 'lunch').mostLogged.length} foods';",
      'lib/interp2.dart': 'final t = """n: \${topFoods(rows, fromDay: a,\n'
          '  slot: s).itemised}""";',
      'lib/interp_ok.dart':
          r"final t = '${topFoods(rows, fromDay: 'slot', toDay: b).itemised}';",
      'lib/name.dart': r"final t = 'the function is $topFoods';",
      // A `//` inside a string does not hide the rest of the line (CR-7).
      'lib/url.dart':
          "final u = 'a//b'; final f = topFoods(rows, fromDay: a, slot: s);",
      // Text alone is not a use: a raw string, an escaped dollar, a comment
      // after a string.
      'lib/text.dart': r"final a = r'${topFoods(rows, slot: s)}'; "
          r"final b = '\${topFoods(rows, slot: s)}'; "
          "final c = 'x'; /* topFoods(rows, slot: s) */ // topFoods;",
      // A raw string that ends in a backslash closes at its quote (CR-7).
      'lib/raw.dart':
          r"final p = r'C:\'; final f = topFoods(rows, fromDay: a, slot: s);",
    };
    expect(topFoodsSlotUses(inStrings), [
      'lib/interp.dart: slot',
      'lib/interp2.dart: slot',
      'lib/name.dart: tear-off',
      'lib/raw.dart: slot',
      'lib/url.dart: slot',
    ]);
    // A mention after a `//` inside a string is still a mention. A name in
    // plain string text counts too, on purpose (the stricter reading: these
    // names are code words no screen text holds).
    expect(
        loggingFactMentionsOutsideHomes({
          'lib/u.dart': "final u = 'http://x//y'; final g = isGoodLoggingDay;",
          'lib/v.dart': "final u = 'a'; // isGoodLoggingDay",
          'lib/w.dart': "final t = 'see loggingConsistency';",
        }),
        ['lib/u.dart: isGoodLoggingDay', 'lib/w.dart: loggingConsistency']);
  });

  test('the code-only reader is live', () {
    expect(codeOnly("a('x) y', b); // c\n d /* e /* f */ g */ h"),
        "a('', b); \n d   h");
    expect(codeOnly(r"p('${q('r')} s $t u');"), "p(' q('')  t ');");
    expect(codeOnly(r"p('${ {'k': 1}['k'] } }');"), "p('  {'': 1}['']  ');");
    expect(codeOnly(r"r'a\' + b"), "r'' + b");
    expect(codeOnly(r"'a\'b' + c"), "'' + c");
    // The raw prefix is the letter `r` standing alone. An `r` that ends a
    // longer word is not one, so the escape holds (formatted Dart never puts
    // a word against a quote; the reader is defined for it all the same).
    expect(codeOnly(r"xr'a\'b' + c;"), "xr'' + c;");
    expect(codeOnly(r"return'a\'b' + c;"), "return'' + c;");
    expect(codeOnly(r"x = r'a\' + c;"), "x = r'' + c;");
    expect(codeOnly("'''a\n'b'\n''' + c"), "'''''' + c");
    expect(codeOnly("x = 'open\n y = 2;"), "x = '\n y = 2;");
    // Strings kept: only the comments go, and a `//` in a string stays.
    expect(codeOnly("a = 'u://v'; // w", blankStrings: false), "a = 'u://v'; ");
    expect(codeOnly(r"a = '${b /* c */} d';", blankStrings: false),
        r"a = '${b  } d';");
  });

  test('the food-field scan is live', () {
    final fake = {
      // The widget today: the list, the count, the History data's own days
      // (through `?.` and `!.` too), a longer name, a named argument.
      'lib/ok.dart': 'final TopFoods foods; '
          r"list(foods.mostLogged, (f) => '${f.count}x'); "
          'journeyStats(data.days); run(data?.days, data!.days); '
          'Foo({required this.days}); final n = f.daysAgo; '
          'const d = Duration(days: 1); HistoryX(days: data.days); '
          'String Function(FoodStat) v; FoodStat(count: data.days);',
      // No food list in the file: its `.days` are something else. A longer
      // name and plain string text are not the word `favourites`.
      'lib/other.dart': 'final n = week.days; final favouritesCount = 1; '
          "final myfavourites = 2; final t = 'your favourites'; "
          'final (:days) = rec;',
      'lib/fav.dart': 'String fav(TopFoods f) => f.favourites.first.name;',
      'lib/fav2.dart': 'final a = foods?.favourites; final b = x..favourites;',
      'lib/fav3.dart': 'final TopFoods(:favourites) = foods;',
      'lib/fav4.dart': r"final t = 'top: ${data.foods.favourites.length}';",
      // Every pattern form the delta review planted (D-1).
      'lib/fav5.dart': 'final TopFoods(:final favourites) = foods;',
      'lib/fav6.dart': 'if (x case TopFoods(:var favourites)) {}',
      'lib/fav7.dart': 'final TopFoods(favourites: f) = foods;',
      'lib/fav8.dart': 'if (x case TopFoods(favourites: final f)) {}',
      'lib/fav9.dart': 'final favourites = starred();',
      'lib/days.dart':
          r"list(foods.mostLogged, (f) => '${f.count}x on ${f.days} days');",
      'lib/days2.dart': 'final n = foods.topProtein.first.days;',
      'lib/days3.dart': 'FoodStat pick(); final n = pick().days;',
      'lib/days4.dart': 'final n = foods.mostLogged.firstOrNull?.days;',
      'lib/days5.dart': 'for (final FoodStat(:days) in foods.mostLogged) {}',
      'lib/days6.dart': 'if (s case FoodStat(days: final d)) {}',
      'lib/days7.dart':
          'final FoodStat(name: n, :final days) = foods.mostLogged.first;',
      'lib/days8.dart': 'final (:count, :days) = pair(foods.topProtein);',
      'lib/days9.dart': 'final s = FoodStat (\n  name: n,\n  days: 3,\n);',
      _historyHome:
          'final x = a.favourites; final y = s.days; class FoodStat {}',
    };
    expect(foodFieldReaders(fake), [
      'lib/days.dart: days of f',
      'lib/days2.dart: days of first',
      'lib/days3.dart: days of an expression',
      'lib/days4.dart: days of firstOrNull',
      'lib/days5.dart: days in a pattern',
      'lib/days6.dart: days in a pattern',
      'lib/days7.dart: days in a pattern',
      'lib/days8.dart: days in a pattern',
      'lib/days9.dart: days in a pattern',
      'lib/fav.dart: favourites',
      'lib/fav2.dart: favourites',
      'lib/fav3.dart: favourites',
      'lib/fav4.dart: favourites',
      'lib/fav5.dart: favourites',
      'lib/fav6.dart: favourites',
      'lib/fav7.dart: favourites',
      'lib/fav8.dart: favourites',
      'lib/fav9.dart: favourites',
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
        '`captainsLogProvider`',
        t2,
      ],
      '| Favourite foods per meal: the list |': [
        '`topFoods`',
        '`slot`',
        '`TopFoods.favourites`',
        '(`$_historyHome`)',
        '`captainsLogProvider`',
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

  // ── AS1c1 (OI-704) ────────────────────────────────────────────────────────

  test('the repository hands out the training hours through the one rule', () {
    expect(recentHoursMethod(codeOnly(File(_hourRepo).readAsStringSync())),
        kRecentHoursMethod);
  });

  test('the streak warning notifier reads the usual hour and the IST clock '
      'through the rules', () {
    final slice =
        streakNotifierSlice(codeOnly(File(_hourNotifier).readAsStringSync()));
    expect(slice, isNotEmpty);
    expect(slice.contains('streakWarningEligibilityProvider'), isFalse,
        reason: 'the slice ran past the class');
    expect(
        istClockReaderProblems(slice,
            needs: _notifierNeeds, bans: _notifierBans),
        isEmpty);
  });

  test('the streak warning banner reads the IST clock through the rule', () {
    expect(
        istClockReaderProblems(codeOnly(File(_hourBanner).readAsStringSync()),
            needs: _bannerNeeds, bans: _bannerBans),
        isEmpty);
  });

  test('no file of the training hour reads a device-zone hour', () {
    final sources = {for (final f in _hourFiles) f: File(f).readAsStringSync()};
    expect(sources.length, 4);
    expect(deviceZoneHourFiles(sources), isEmpty);
  });

  test('the rule file imports the IST helpers only', () {
    final imports = RegExp('^import\\s+[\'"]([^\'"]+)[\'"]', multiLine: true)
        .allMatches(File(_hourHome).readAsStringSync())
        .map((m) => m.group(1))
        .toList();
    expect(imports, ['package:icanbefitter/core/utils/ist_date.dart']);
  });

  test('the training-hour scans are live', () {
    // (i) The method: an inline walk, a narrowed read and a changed limit are
    // all a different text; a missing method is empty.
    String method(String body) => recentHoursMethod(codeOnly(
        'class R {\n'
        '  List<int> getRecentWorkoutCompletionHours({int limit = 10}) {\n'
        '$body\n'
        '  }\n'
        '\n'
        '  int other() => 1;\n'
        '}\n'));
    expect(
        method('    return recentCompletionHours(getWorkoutLogs(), '
            'limit: limit);'),
        kRecentHoursMethod);
    expect(
        method('    // return recentCompletionHours(getWorkoutLogs());\n'
            '    return recentCompletionHours(\n'
            '        getWorkoutLogs(),\n        limit: limit);'),
        kRecentHoursMethod);
    for (final body in const [
      '    return recentCompletionHours(getWorkoutLogs(from: x), limit: limit);',
      '    return recentCompletionHours(getWorkoutLogs(), limit: 5);',
      '    return recentCompletionHours(getWorkoutLogs());',
      '    final hours = <int>[];\n    for (final l in getWorkoutLogs()) {\n'
          '      hours.add(1);\n    }\n    return hours;',
      '    return recentCompletionHours(getWorkoutLogs(), limit: limit)'
          '.reversed.toList();',
    ]) {
      expect(method(body) == kRecentHoursMethod, isFalse, reason: body);
    }
    expect(recentHoursMethod('class R {}'), '');

    // (ii) The notifier slice stops at the class's closing brace.
    const good = '''
class StreakWarningEligibilityNotifier extends Notifier<int> {
  @override
  int build() {
    final usualHour = usualTrainingHour(
        repo.getRecentWorkoutCompletionHours(limit: kUsualHourSessions));
    return streakWarningDue(usualHour: usualHour, currentHour: istHourNow())
        ? 1
        : 0;
  }
}

String greeting() => DateTime.now().hour < 12 ? 'a' : 'b';
''';
    final slice = streakNotifierSlice(codeOnly(good));
    expect(slice.contains('greeting'), isFalse);
    expect(
        istClockReaderProblems(slice,
            needs: _notifierNeeds, bans: _notifierBans),
        isEmpty);
    expect(streakNotifierSlice('class Other {}'), '');
    // A missing class is not a pass.
    expect(
        istClockReaderProblems('', needs: _notifierNeeds, bans: _notifierBans)
            .length,
        _notifierNeeds.length);

    List<String> withLine(String from, String to) {
      expect(good.contains(from), isTrue, reason: 'fixture lacks "$from"');
      return istClockReaderProblems(
          streakNotifierSlice(codeOnly(good.replaceFirst(from, to))),
          needs: _notifierNeeds,
          bans: _notifierBans);
    }

    const beforeReturn = '    return streakWarningDue(';
    // Each need, removed.
    expect(withLine('kUsualHourSessions', '10'), ['lacks kUsualHourSessions']);
    expect(withLine('usualTrainingHour(', 'median('),
        ['lacks usualTrainingHour(']);
    expect(withLine('streakWarningDue(', 'due('), ['lacks streakWarningDue(']);
    // The clock, in each wrong spelling.
    expect(withLine('istHourNow()', 'DateTime.now().hour'),
        ['lacks istHourNow()', 'has DateTime.now(', '1 `.hour` reads']);
    expect(withLine('istHourNow()', 'DateTime\n        .now()\n        .hour'),
        contains('has DateTime.now('));
    expect(withLine('istHourNow()', 'nowWall().hour'),
        ['lacks istHourNow()', 'has nowWall(', '1 `.hour` reads']);
    // The helper OI-494 keeps out of lib/ (the first build of this fix used
    // it and CI's `ist_now_double_shift_behavioral_test.dart` refused it).
    expect(withLine('istHourNow()', 'istNow().hour'),
        ['lacks istHourNow()', 'has istNow(', '1 `.hour` reads']);
    expect(withLine('istHourNow()', 'clock.hour'),
        ['lacks istHourNow()', '1 `.hour` reads']);
    // An hour read beside the right call: a variable holding a clock (the
    // first plan's literal scan passed this).
    expect(
        withLine(beforeReturn,
            '    final clock = now();\n    print(clock.hour);\n$beforeReturn'),
        ['1 `.hour` reads']);
    expect(
        withLine(
            beforeReturn,
            '    final clock = DateTime.now();\n    print(clock.hour);\n'
            '$beforeReturn'),
        ['has DateTime.now(', '1 `.hour` reads']);
    // The rule's own clock wrapped: still an hour read of the reader's own.
    expect(withLine('istHourNow()', 'istDateOf(x).hour'),
        ['lacks istHourNow()', '1 `.hour` reads']);
    // A longer name is another function, and `.hours` is not `.hour`.
    expect(withLine('istHourNow()', 'istHourNowLocal()'),
        ['lacks istHourNow()']);
    expect(withLine('istHourNow()', 'istHourNow() + x.hours'), isEmpty);
    // Each ban.
    const banned = {
      '.toLocal(': 'x.toLocal();',
      '.sort(': 'x.sort();',
      'TimeOfDay': 'TimeOfDay.now();',
      'fromMillisecondsSinceEpoch': 'DateTime.fromMillisecondsSinceEpoch(0);',
      '_evaluate': '_evaluate();',
    };
    expect({...banned.keys, 'DateTime.now(', 'nowWall(', 'istNow('},
        _notifierBans.toSet());
    for (final ban in banned.entries) {
      expect(withLine(beforeReturn, '    ${ban.value}\n$beforeReturn'),
          ['has ${ban.key}'],
          reason: ban.key);
    }
    // A banned word in a comment or a string is not code.
    expect(
        withLine(
            beforeReturn,
            '    // DateTime.now().hour\n'
            "    print('nowWall().hour');\n"
            '$beforeReturn'),
        isEmpty);

    // (iii) The banner.
    const banner = '''
class B {
  int build() => hoursLeft ?? streakWarningHoursLeft(istHourNow());
}
''';
    List<String> bannerWith(String from, String to) {
      expect(banner.contains(from), isTrue, reason: 'fixture lacks "$from"');
      return istClockReaderProblems(codeOnly(banner.replaceFirst(from, to)),
          needs: _bannerNeeds, bans: _bannerBans);
    }

    expect(bannerWith('B', 'B'), isEmpty);
    expect(bannerWith('istHourNow()', 'DateTime.now().hour'),
        ['lacks istHourNow()', 'has DateTime.now(', '1 `.hour` reads']);
    expect(bannerWith('istHourNow()', 'nowWall().hour'),
        ['lacks istHourNow()', 'has nowWall(', '1 `.hour` reads']);
    expect(bannerWith('istHourNow()', 'istNow().hour'),
        ['lacks istHourNow()', 'has istNow(', '1 `.hour` reads']);
    expect(
        bannerWith('streakWarningHoursLeft(istHourNow())',
            '(23 - istHourNow()).clamp(0, 23)'),
        ['lacks streakWarningHoursLeft(']);
    expect(bannerWith('class B {', 'class B {\n  bool get shouldShow => true;'),
        ['has shouldShow']);
    expect(
        bannerWith('class B {',
            'class B {\n  int old() { final c = clock(); return c.hour; }'),
        ['1 `.hour` reads']);

    // (iv) The device-zone hour.
    expect(
        deviceZoneHourFiles({
          'a.dart': 'int f(DateTime t) => t.toLocal().hour;',
          'b.dart': 'int f(DateTime t) => t\n    .toLocal()\n    .hour;',
          'c.dart': '// t.toLocal().hour\nint f(DateTime t) => t.hour;',
          'd.dart': "String f() => 't.toLocal().hour';",
          'e.dart': 'int f(DateTime t) => t.toLocal().hours;',
          'f.dart': 'DateTime f(DateTime t) => t.toLocal();',
        }),
        ['a.dart', 'b.dart']);
  });

  test('the registry names the training-hour rules, their file and their tests',
      () {
    final lines = File(_registry).readAsStringSync().split('\n');
    String row(String start) => lines.firstWhere((l) => l.startsWith(start),
        orElse: () => fail('no registry row starts with "$start"'));
    const t1 = 'test/contracts/training_hour_as1c1_characterisation_test.dart';
    const tz = 'test/contracts/training_hour_zone_probe_test.dart';
    const t2 = 'test/features/train/training_hour_test.dart';
    const tb = 'test/widgets/streak_warning_banner_clock_test.dart';
    for (final f in const [t1, tz, t2, tb]) {
      expect(File(f).existsSync(), isTrue, reason: f);
    }
    final wants = <String, List<String>>{
      '| Training hour (IST) |': [
        '`istHourOfCompletion`',
        '`recentCompletionHours`',
        '(`$_hourHome`)',
        '`WorkoutRepository.getRecentWorkoutCompletionHours`',
        t1,
        tz,
        t2,
      ],
      '| Usual training hour and the streak warning |': [
        '`usualTrainingHour`',
        '`streakWarningFromHour`',
        '`streakWarningDue`',
        '`streakWarningHoursLeft`',
        '`istHourNow`',
        '(`$_hourHome`)',
        '`StreakWarningEligibilityNotifier` (`$_hourNotifier`)',
        '`StreakWarningBanner` (`$_hourBanner`)',
        t1,
        t2,
        tb,
      ],
      '| Usual training hour |': ['`usualTrainingHour`', 'AS1c1'],
    };
    wants.forEach((start, needles) {
      final r = row(start);
      for (final n in needles) {
        expect(r.contains(n), isTrue, reason: 'row "$start" lacks $n');
      }
    });
    // Every function the rows name is defined in the rule file.
    final home = codeOnly(File(_hourHome).readAsStringSync());
    for (final fn in const [
      'int? istHourOfCompletion(',
      'List<int> recentCompletionHours(',
      'int? usualTrainingHour(',
      'int streakWarningFromHour(',
      'bool streakWarningDue(',
      'int streakWarningHoursLeft(',
      'int istHourNow() => istDateOf(nowWall()).hour;',
    ]) {
      expect(home.contains(fn), isTrue, reason: fn);
    }
  });

  test('usual sleep and steps are pure: two imports, no clock, no local date',
      () {
    final src = File(_habitsHome).readAsStringSync();
    expect(importsOf(src), [
      'package:icanbefitter/core/utils/day_key.dart',
      'package:icanbefitter/core/utils/fact_confidence.dart',
    ]);
    expect(bannedIn(src, _patternBans), isEmpty);
  });

  // ── AS3a: the proposal catalogue and engine ──────────────────────────────

  test('the proposal files are pure: no Flutter, no clock, no local date, no '
      'Hive', () {
    const bans = [
      'DateTime(',
      'DateTime.now(',
      'DateTime.parse(',
      'tryParse(',
      'fromMillisecondsSinceEpoch(',
      '.toLocal(',
      'Hive',
      'nowWall(',
      'istTodayStr(',
    ];
    final catalogue = File(_proposalCatalogueHome).readAsStringSync();
    expect(importsOf(catalogue), isEmpty);
    expect(bannedIn(catalogue, bans), isEmpty);
    final engine = File(_proposalEngineHome).readAsStringSync();
    expect(importsOf(engine), [
      'package:icanbefitter/core/utils/day_key.dart',
      'proposal_catalogue.dart',
    ]);
    expect(bannedIn(engine, bans), isEmpty);
    // Its days come from the one day-key parser.
    expect(codeOnly(engine).contains('parseDayKey('), isTrue);
  });

  test('ONE engine: openProposals is defined in its home and called only by '
      'the proposals provider', () {
    final callers = [
      for (final MapEntry(:key, :value) in _dartSources('lib').entries)
        if (key != _proposalEngineHome &&
            codeOnly(value).contains('openProposals('))
          key,
    ];
    expect(callers, ['lib/features/profile/providers/proposals_provider.dart']);
    expect(codeOnly(File(_proposalEngineHome).readAsStringSync())
        .contains('List<Proposal> openProposals('), isTrue);
    // AS3b-2: the stopped ones come from the same file, for the same provider.
    expect([
      for (final MapEntry(:key, :value) in _dartSources('lib').entries)
        if (codeOnly(value).contains('stoppedProposals(')) key,
    ]..sort(), [
      'lib/features/profile/providers/proposals_provider.dart',
      _proposalEngineHome,
    ]);
  });

  // ── AS1c pattern (OI-719) ─────────────────────────────────────────────────

  test('the pattern file is pure: two imports, no clock, no local date', () {
    final src = File(_patternHome).readAsStringSync();
    expect(importsOf(src), [
      'package:icanbefitter/core/utils/day_key.dart',
      'package:icanbefitter/core/utils/fact_confidence.dart',
    ]);
    expect(bannedIn(src, _patternBans), isEmpty);
    // `bannedIn` blanks strings, so a read of the row's duration by its key
    // (`row['duration_seconds']`) would pass it: the key is banned in the
    // whole text, comments and strings included (CR-3; OI-721 is why no
    // length may be read here).
    expect(namesBannedPatternKey(src), isFalse);
    // It does its day steps on UTC dates from the one day-key parser.
    final code = codeOnly(src);
    expect(code.contains('parseDayKey('), isTrue);
    expect(code.contains('dayKeyOf('), isTrue);
  });

  test('the usual training weekdays have TWO readers in lib/: the Captain\'s Log '
      '(AS2b1) and the training-days suggestion (AS5b-2)', () {
    final sources = _dartSources('lib');
    expect(sources.containsKey(_patternHome), isTrue);
    expect(patternMentionsOutsideHome(sources), [
      '$_logProviderHome: sessionDaysOf',
      '$_logProviderHome: trainingPattern',
      '$_proposalsHome: sessionDaysOf',
      '$_proposalsHome: trainingPattern',
      '$_logHome: TrainingPattern',
      '$_logHome: kPatternUsableSessions',
      '$_logHome: kPatternUsableSpanDays',
      '$_daysRuleHome: TrainingPattern',
    ]);
    // No other file imports, exports or parts the pattern file.
    expect(
        ruleFileImportsOutsideAllowlist(sources)
            .where((h) => h.endsWith(': training_pattern.dart')),
        isEmpty);
    // Every name the scan guards is defined in the home.
    final home = codeOnly(sources[_patternHome]!);
    for (final name in _patternNames) {
      expect(
          RegExp('(?<![A-Za-z0-9_\$])$name(?![A-Za-z0-9_\$])').hasMatch(home),
          isTrue,
          reason: name);
    }
  });

  test('the pattern scans are live', () {
    // A call, a tear-off, an alias, a type, a constant and a `show` clause
    // are mentions; a longer identifier, a comment and the home are not.
    expect(
        patternMentionsOutsideHome({
          _patternHome: 'TrainingPattern trainingPattern() {}',
          'lib/a.dart': 'final p = trainingPattern(days, today);',
          'lib/b.dart': 'final f = trainingPattern;',
          'lib/c.dart': 'TrainingPattern? held;',
          'lib/d.dart': 'if (n >= kPatternUsableSessions) {}',
          'lib/e.dart': "import 'x.dart' show sessionDaysOf;",
          'lib/f.dart': 'final d = rows.map(sessionDayOf);',
          'lib/g.dart': 'final p = myTrainingPattern(); // trainingPattern(',
          'lib/h.dart': 'final x = trainingPatternLabel;',
          'lib/i.dart': r'final s = "${trainingPattern(a, b).sessions}";',
        }),
        [
          'lib/a.dart: trainingPattern',
          'lib/b.dart: trainingPattern',
          'lib/c.dart: TrainingPattern',
          'lib/d.dart: kPatternUsableSessions',
          'lib/e.dart: sessionDaysOf',
          'lib/f.dart: sessionDayOf',
          'lib/i.dart: trainingPattern',
        ]);
    // An import, an export and a part of the file are found by the import
    // scan; the file's own name inside a longer file name is not.
    expect(
        ruleFileImportsOutsideAllowlist({
          'lib/a.dart':
              "import 'package:icanbefitter/features/train/services/"
                  "training_pattern.dart';",
          'lib/b.dart': "export '../services/training_pattern.dart';",
          'lib/c.dart': "part 'training_pattern.dart';",
          'lib/d.dart': "import 'my_training_pattern.dart';",
          'lib/e.dart': "// import 'training_pattern.dart';",
        }),
        [
          'lib/a.dart: training_pattern.dart',
          'lib/b.dart: training_pattern.dart',
          'lib/c.dart: training_pattern.dart',
        ]);
    // The key ban sees a read by key, which the token bans do not (the key
    // sits in a string), and passes a source that reads no duration.
    const keyRead = "final s = row['duration_seconds'];\n";
    expect(namesBannedPatternKey(keyRead), isTrue);
    expect(bannedIn(keyRead, _patternBans), isEmpty);
    expect(namesBannedPatternKey("final d = row['date'];\n"), isFalse);
    // The bans: each token in code is found; in a comment or a string it is
    // not; the allowed neighbours are not.
    expect(
        bannedIn(
            'final a = DateTime(2026, 1, 1);\n'
            'final b = DateTime.now();\n'
            'final c = DateTime.parse(s);\n'
            'final d = int.tryParse(s);\n'
            'final e = DateTime.fromMillisecondsSinceEpoch(0);\n'
            'final f = t.toLocal();\n'
            'final g = Hive.box(n);\n'
            "final h = row['x'].duration;\n",
            _patternBans),
        _patternBans);
    expect(
        bannedIn(
            'final a = DateTime\n    (2026, 1, 1);\n'
            'final b = t\n    .toLocal ();\n',
            _patternBans),
        ['DateTime(', '.toLocal(']);
    expect(
        bannedIn(
            '// DateTime(2026), Hive, duration\n'
            "final s = 'DateTime.now() .toLocal() duration';\n"
            'final a = DateTime.utc(2026, 1, 1);\n'
            'final b = a.add(const Duration(days: 1));\n'
            'final c = parseDayKey(k);\n',
            _patternBans),
        isEmpty);
    expect(importsOf("import 'a.dart';\n// import 'b.dart';\nimport \"c.dart\";"),
        ['a.dart', 'c.dart']);
  });

  test('the registry names the usual training weekdays, their file and tests',
      () {
    final lines = File(_registry).readAsStringSync().split('\n');
    String row(String start) => lines.firstWhere((l) => l.startsWith(start),
        orElse: () => fail('no registry row starts with "$start"'));
    const t1 = 'test/features/train/training_pattern_test.dart';
    const tz = 'test/contracts/training_pattern_zone_probe_test.dart';
    const t2 = 'test/features/train/training_pattern_rows_test.dart';
    for (final f in const [t1, tz, t2]) {
      expect(File(f).existsSync(), isTrue, reason: f);
    }
    final wants = <String, List<String>>{
      '| Usual training weekdays |': [
        '`trainingPattern`',
        '`sessionDaysOf`',
        '`sessionDayOf`',
        '(`$_patternHome`)',
        '`captainsLogProvider`',
        t1,
        tz,
        t2,
      ],
      '| Usual training weekdays (the fact) |': [
        '`trainingPattern`',
        'OQ-AS2',
        'AS1c',
      ],
    };
    wants.forEach((start, needles) {
      final r = row(start);
      for (final n in needles) {
        expect(r.contains(n), isTrue, reason: 'row "$start" lacks $n');
      }
    });
    // The hour's row no longer promises that this fact gives it a confidence.
    expect(row('| Usual training hour |').contains('gives it one'), isFalse);
  });

  test('the next-load rule is one pure file with two callers (AS5a-1a, 1b)', () {
    const home = 'lib/shared/repositories/plan_engine/next_load.dart';
    const wanted = {
      'lib/shared/repositories/plan_engine/progression_resolver.dart',
      'lib/features/train/providers/train_provider.dart',
    };
    // OI-731: the assisted-lift rule, which reads one switch and no row.
    expect(importsOf(File(home).readAsStringSync()),
        ['../../../core/utils/assisted_lift.dart', 'models.dart']);
    final callers = <String>[
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File &&
            f.path.endsWith('.dart') &&
            f.path != home &&
            RegExp(r'\bnextLoad\(').hasMatch(f.readAsStringSync()))
          f.path,
    ];
    expect(callers.toSet(), wanted);
    expect(callers, hasLength(2));
    final row = File(_registry)
        .readAsStringSync()
        .split('\n')
        .firstWhere((l) => l.startsWith('| Next load of a lift |'),
            orElse: () => fail('no registry row for the next load'));
    for (final n in const [
      '`nextLoad`',
      '`$home`',
      'test/contracts/next_load_rule_test.dart',
      'test/contracts/next_load_resolver_parity_test.dart',
    ]) {
      expect(row, contains(n));
    }
  });

  test('how a lift moves is one pure rule with one read of the box (AS5a-2)', () {
    final lib = _dartSources('lib');
    List<String> callers(String name) => [
          for (final MapEntry(key: path, value: src) in lib.entries)
            if (RegExp('\\b$name\\(').hasMatch(_strip(src))) path,
        ]..sort();
    expect(callers('liftProgressOf'), [_liftHome, _liftReaderHome]);
    expect(callers('liftsProgress'),
        [_reviewInputsHome, _logProviderHome, _proposalsHome, _liftReaderHome]..sort());
    // One history loop and one Epley for sets: the reader has neither.
    expect(callers('buildBestSetByDate'), [
      'lib/shared/repositories/plan_engine/e1rm_history.dart',
      _liftReaderHome,
    ]);
    expect(_strip(lib[_liftHome]!), isNot(contains('hive')));
    expect(_strip(lib[_liftHome]!), isNot(matches(RegExp(r'DateTime|nowWall'))));
    final row = File(_registry).readAsLinesSync().firstWhere(
        (l) => l.startsWith('| How a lift moves |'),
        orElse: () => fail('no registry row for how a lift moves'));
    for (final n in [
      '`liftProgressOf` (`$_liftHome`)',
      '`liftsProgress` (`$_liftReaderHome`)',
      'test/plan_engine_v4/lift_progress_test.dart',
      'test/contracts/captains_log_lift_progress_behavioral_test.dart',
      'test/contracts/best_set_history_parity_test.dart',
    ]) {
      expect(row, contains(n));
    }
  });
}
