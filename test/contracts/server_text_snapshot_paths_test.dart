// OI-538 Landing 3d-iii (D1, the "named key the app does not send" class):
// every snapshot path and every snake_case word in the coach's server texts
// names something the app really sends, or is a declared exception with a
// category and a reason.
//
// Input set (stated): the string literals of _shared/captain_manual.ts,
// _shared/completion_tile_routing.ts, _shared/write_claim_prompt.ts,
// _shared/day_swap_routing.ts, _shared/ai_proxy_prompt_parts.ts,
// _shared/captains_log_prompt.ts and every
// non-test file under _shared/tools/; for the three functions that build a
// system prompt (ai-proxy, ai-media-proxy, weekly-report) their prose
// literals (see _proseLiteral). Module specifiers are left out. The OFF
// strings (_shared/parity_text_legacy.ts) are NOT in the set: they are the
// texts as before 3d-iii, served only under DISABLE_COACH_PARITY_TEXT_RULES.
//
// The built snapshot = AiSnapshotBuilder.buildAiContext() on real Hive,
// seeded through the app's writers, PLUS enrichContextForQuery once per
// branch on a fresh copy (the branch list is DERIVED from the builder's
// `context['<key>'] =` literals and every derived key must appear). Keys no
// writer can reach in one fixture are declared in _declared with the file
// that builds them (checked) and a reason.
//
// Checks: (a) `snapshot.<path>` and (b) a bare path from a top-level key
// resolve segment by segment (a `[]` segment needs a seeded element holding
// the next key); (c) a snake_case word is a key at some depth of the built
// snapshot or an entry of _shared/testdata/server_text_words.json, whose
// `tool_field`, `db` and `value` categories are verified mechanically and
// whose other categories carry a reason.
@Timeout(Duration(minutes: 4))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/constants/purchase_mode.dart';
import 'package:icanbefitter/core/services/health_write_service.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_source.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/date_utils.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent.dart';
import 'package:icanbefitter/features/ai_coach/services/ai_snapshot_builder.dart';
import 'package:icanbefitter/features/ai_coach/services/coach_action_log.dart';
import 'package:icanbefitter/features/nutrition/services/diet_strategy_flags.dart';
import 'package:icanbefitter/features/nutrition/services/diet_supplements_flags.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/ts_string_lexer.dart';

const _fn = 'supabase/functions';
const _sharedFiles = [
  '$_fn/_shared/captain_manual.ts',
  '$_fn/_shared/completion_tile_routing.ts',
  '$_fn/_shared/write_claim_prompt.ts',
  '$_fn/_shared/day_swap_routing.ts',
  '$_fn/_shared/ai_proxy_prompt_parts.ts',
  // B-pass seat B (B5): the tool-text table and the weekly-report diet line.
  '$_fn/_shared/parity_declarations.ts',
  '$_fn/_shared/diet_strategies.ts',
  // OI-538 Landing 3d-v: the media reply lead (ai-media-proxy's first text).
  '$_fn/_shared/media_reply_lead.ts',
  // OI-553: the Cart Auditor prompt (the old one sits in the unscanned
  // cart_reply_legacy.ts, like parity_text_legacy.ts).
  '$_fn/_shared/cart_reply.ts',
  // AS6a and AS6b-1: how the coach uses the Captain's Log and the open
  // suggestion of a chat turn.
  '$_fn/_shared/captains_log_prompt.ts',
];
const _promptFunctions = [
  '$_fn/ai-proxy/index.ts',
  '$_fn/ai-media-proxy/index.ts',
  '$_fn/weekly-report/index.ts',
];

List<String> _toolFiles() {
  final out = <String>[];
  for (final e in Directory('$_fn/_shared/tools').listSync(recursive: true)) {
    final p = e.path.replaceAll(r'\', '/');
    if (e is File &&
        p.endsWith('.ts') &&
        !p.contains('/__tests__/') &&
        !p.endsWith('_test.ts') &&
        !p.endsWith('.test.ts')) {
      out.add(p);
    }
  }
  return out..sort();
}

/// A prose literal of a function file: a sentence (spaces, 40+ chars), not a
/// log line (`[tag] ...`) and not a module specifier.
bool _proseLiteral(TsLiteral l) =>
    !l.isImport &&
    l.text.length >= 40 &&
    l.text.contains(' ') &&
    !l.text.trimLeft().startsWith('[');

Map<String, List<String>> _inputLiterals() {
  final out = <String, List<String>>{};
  for (final f in [..._sharedFiles, ..._toolFiles()]) {
    out[f] = [
      for (final l in tsStringLiterals(File(f).readAsStringSync()))
        if (!l.isImport) l.text,
    ];
  }
  for (final f in _promptFunctions) {
    out[f] = [
      for (final l in tsStringLiterals(File(f).readAsStringSync()))
        if (_proseLiteral(l)) l.text,
    ];
  }
  return out;
}

final _wordRe = RegExp(r'\b[a-z][a-z0-9]*(?:_[a-z0-9]+)+\b');
final _snapPathRe =
    RegExp(r'snapshot\.([A-Za-z][A-Za-z0-9_]*(?:\[\])?(?:\.[A-Za-z][A-Za-z0-9_]*(?:\[\])?)*)');
final _barePathRe = RegExp(
    r'(?<![\w.])([a-z][a-z0-9_]*)((?:\[\])(?:\.[a-z][a-z0-9_]*(?:\[\])?)*|(?:\.[a-z][a-z0-9_]*(?:\[\])?)+)');

/// Keys a single fixture cannot reach: top-level key -> the file that builds
/// it (its `'<key>'` literal, and each nested segment's, must be there) and
/// why the fixture does not drive it.
/// A declared key must be BUILT in [keyFile] (the literal `'<key>'` in its
/// code, comments and other strings stripped), and every nested segment a
/// text names must be a key literal inside the body of [block] in
/// [blockFile] (B-pass seat B: `'hold'` used to pass on a doc comment, and a
/// nested key anywhere in the file).
const Map<String,
    ({String keyFile, String blockFile, String block, String reason})> _declared = {
  'hold': (
    keyFile: 'lib/features/ai_coach/services/ai_snapshot_builder.dart',
    blockFile: 'lib/core/services/workout_schedule_read_service.dart',
    block: 'Map<String, dynamic>? holdSnapshotBlock() {',
    reason: 'built only inside a covered free-tier hold week (holdWeek() after '
        'Phase I ends); a hold fixture needs a June clock and a 28-day plan, '
        'which contradicts this fixture\'s week (the hold path is pinned by '
        'coach_snapshot_schedule_as_shown_behavioral_test.dart)',
  ),
  'plan_status': (
    keyFile: 'lib/features/ai_coach/services/ai_snapshot_builder.dart',
    blockFile: 'lib/features/ai_coach/services/ai_snapshot_builder.dart',
    block: 'Map<String, dynamic>? _getPlanStatus() {',
    reason: 'emitted only with the lapse-gap policy on and a 14+ day idle gap; '
        'this fixture trains today',
  ),
  'captains_log': (
    keyFile: 'lib/features/profile/services/coach_block.dart',
    blockFile: 'lib/features/profile/services/coach_block.dart',
    block: 'Map<String, List<String>> coachBlockOf(CaptainsLog log) => {',
    reason: 'added to a chat turn after the builder, behind its own switch '
        '(coach_captains_log_behavioral_test.dart sends it)',
  ),
  'open_suggestion': (
    keyFile: 'lib/features/profile/services/coach_block.dart',
    blockFile: 'lib/features/profile/services/coach_block.dart',
    block: 'Map<String, String>? openSuggestionOf(Proposal p) {',
    reason: 'added to a chat turn after the builder, behind its own switches '
        '(coach_captains_log_behavioral_test.dart sends it)',
  ),
};

// ── the fixture ────────────────────────────────────────────────────────────

/// Friday 2026-11-27 10:00 IST.
final _clock = DateTime.utc(2026, 11, 27, 4, 30);
DateTime _day(int offset) => nowWall().add(Duration(days: offset));

Future<void> _seed() async {
  PurchaseMode.debugOverrideForTests = PurchaseMode.razorpay;
  DietStrategyFlags.debugEnabledOverride = true;
  DietSupplementsFlags.debugEnabledOverride = true;
  await HiveService.instance.configBox.put('disable_snapshot_trim', true);
  await MigratedKey.write('isPro', true);
  await MigratedKey.write('expiresAt',
      DateTime.now().add(const Duration(days: 30)).toIso8601String());
  await UserRepository.instance.updateProfileFields({
    'full_name': 'T',
    'date_of_birth': '1994-03-01',
    'gender': 'male',
    'height_cm': 175,
    'current_weight_kg': 80,
    'target_weight_kg': 74,
    'daily_calories': 2400,
    'protein_grams': 150,
    'carb_grams': 270,
    'fat_grams': 80,
    'diet_preference': 'veg',
    'diet_strategy': 'balanced',
    'diet_supplements': true,
    'days_per_week': 4,
    'city': 'Pune',
  });
  await MigratedKey.write('plan_start_date',
      istMidnight(nowWall()).subtract(const Duration(days: 4)).toIso8601String());
  // This week's plan (Mon 23 .. Sun 29), today Friday planned.
  for (final (offset, status, name) in [
    (-4, 'completed', 'Push Day'),
    (-1, 'completed', 'Leg Day'),
    (-2, 'planned', 'Pull Day'),
    (0, 'planned', 'Push Day'),
    (2, 'planned', 'Leg Day'),
  ]) {
    final date = _day(offset);
    final r = await WorkoutWriteService.instance.upsertScheduled(
      date: date,
      entry: {
        'date': formatDateKey(date),
        'week': 1,
        'phase': 1,
        'type': 'workout',
        'status': status,
        'workout_name': name,
        'exercises': [
          {'exercise_name': 'Bench Press', 'sets': 3, 'reps': '8-12'},
          {'exercise_name': 'Squat', 'sets': 3, 'reps': '6-8'},
        ],
      },
      source: WriteSource.schedSwap,
    );
    expect(r.success, isTrue, reason: 'schedule $offset');
  }
  for (final (offset, name, kg) in [
    (0, 'Bench Press', 60.0),
    (-1, 'Squat', 90.0),
    (-4, 'Bench Press', 57.5),
    (-8, 'Bench Press', 55.0),
  ]) {
    final r = await WorkoutWriteService.instance.logExercise(
      date: _day(offset),
      exerciseName: name,
      sets: [ExerciseSet(weightKg: kg, reps: 8)],
      source: WriteSource.manual,
    );
    expect(r.success, isTrue, reason: r.errorMessage);
  }
  for (final offset in [0, -1, -3]) {
    final r = await NutritionWriteService.instance.logMeal(
      date: _day(offset),
      mealType: 'lunch',
      items: [
        FoodItem(
            name: 'Dal rice',
            quantityG: 300,
            calories: 520,
            protein: 22,
            carbs: 80,
            fat: 10,
            fiber: 8),
      ],
      source: NutritionWriteSource.manualSearch,
    );
    expect(r.success, isTrue, reason: r.errorMessage);
  }
  // Step 6d-iii: one marked meal today, so `meals_today[].items[].unknown_fields`
  // (named by the manual's unknown-value sentence) is a key the app really sends.
  // In the LUNCH slot on purpose: `_resolve` descends into the FIRST `meals_today`
  // element (the first slot in breakfast, lunch, dinner, snack order that holds
  // a meal), and lunch is the first slot this fixture seeds.
  {
    final r = await NutritionWriteService.instance.logMeal(
      date: _day(0),
      mealType: 'lunch',
      items: [
        FoodItem(
            name: 'Home paneer curry',
            quantityG: 200,
            calories: 310,
            protein: 0,
            carbs: 12,
            fat: 24,
            fiber: 3,
            unknown: ['protein']),
      ],
      source: NutritionWriteSource.manualSearch,
    );
    expect(r.success, isTrue, reason: r.errorMessage);
  }
  for (final (offset, kg) in [(-9, 81.0), (-5, 80.6), (-2, 80.2)]) {
    final r = await HealthWriteService.instance.logWeight(
        date: _day(offset), weightKg: kg, source: WriteSource.manual);
    expect(r.success, isTrue);
  }
  await WorkoutRepository.instance.createCustomExercise(
    name: 'Bottle Curl',
    category: 'arms',
    loggingType: 'bodyweight_reps',
  );
  await HiveService.instance.exerciseBox
      .put('bench_press', {'id': 'bench_press', 'name': 'Bench Press'});
  // One coach action the app recorded (recent_actions is absent when empty).
  await CoachActionLog.record(
    ToolIntent(
      id: 'stp_1',
      type: 'generate_hotel_workout',
      payload: const <String, dynamic>{},
      confirmationClass: ConfirmationClass.destructive,
      previewSummary: 'Hotel plan',
      createdAt: DateTime.now(),
    ),
    expectedOwner: HiveUserSession.currentOwnerFullId,
    errorMessage: 'no equipment list',
  );
  await WorkoutRepository.instance.createTemplate(name: 'Upper', days: [
    {
      'dayName': 'A',
      'exercises': [
        {'exerciseId': 'bench_press', 'exerciseName': 'Bench Press', 'sets': 3, 'reps': '8'},
      ],
    },
  ]);
}

/// The enrich branches: each derived `context['<key>'] =` literal -> a message
/// that reaches it with the fixture above.
const Map<String, String> _branchMessages = {
  'exercise_history': 'how is my bench press this week',
  'nutrition_trend': 'how is my protein this week',
  'weight_trend': 'how is my weight this week',
  'step_history_7d': 'how are my steps this week',
  'sleep_7d': 'how is my sleep this week',
  'water_7d': 'how is my water this week',
  'workout_adherence': 'how am i doing',
  'seven_day_nutrition': 'hello',
};

Map<String, dynamic> _deepCopy(Map<String, dynamic> m) =>
    jsonDecode(jsonEncode(m)) as Map<String, dynamic>;

Set<String> _derivedEnrichKeys() {
  final src =
      File('lib/features/ai_coach/services/ai_snapshot_builder.dart').readAsStringSync();
  return {
    for (final m in RegExp(r"context\['([a-z0-9_]+)'\]\s*=").allMatches(src))
      m.group(1)!,
  };
}

class _Built {
  _Built(this.base, this.branches);
  final Map<String, dynamic> base;
  final Map<String, Map<String, dynamic>> branches;

  /// The base plus every key a branch added (a branch's own value).
  Map<String, dynamic> get union {
    final u = _deepCopy(base);
    for (final b in branches.values) {
      for (final e in b.entries) {
        u.putIfAbsent(e.key, () => e.value);
      }
    }
    return u;
  }
}

Future<_Built> _build() async {
  await _seed();
  final base = _deepCopy(AiSnapshotBuilder.instance.buildAiContext());
  final branches = <String, Map<String, dynamic>>{};
  for (final e in _branchMessages.entries) {
    branches[e.key] = _deepCopy(
        AiSnapshotBuilder.instance.enrichContextForQuery(e.value, _deepCopy(base)));
  }
  return _Built(base, branches);
}

// ── path and word resolution ───────────────────────────────────────────────

/// null = resolves; else why not.
String? _resolve(Map<String, dynamic> snap, String path) {
  final segs = path.split('.');
  Object? node = snap;
  for (var i = 0; i < segs.length; i++) {
    final isList = segs[i].endsWith('[]');
    final name = isList ? segs[i].substring(0, segs[i].length - 2) : segs[i];
    if (i == 0 && _declared.containsKey(name)) {
      return _checkDeclared(name, segs.skip(1).map((x) => x.replaceAll('[]', '')));
    }
    if (node is! Map) return "'${segs.sublist(0, i).join('.')}' is not an object";
    if (!node.containsKey(name)) return "no key '$name' under '${segs.sublist(0, i).join('.')}'";
    node = node[name];
    if (isList) {
      if (node is! List) return "'$name' is not a list";
      if (i + 1 < segs.length) {
        final next = segs[i + 1].replaceAll('[]', '');
        final el = node.whereType<Map>().where((m) => m.containsKey(next));
        if (el.isEmpty) return "no seeded '$name' element holds '$next'";
        node = el.first;
      }
    }
  }
  return null;
}

/// Literals of [src] that hold a raw newline inside "..." or '...' (TS forbids
/// it, so one means the lexer started a string where none was), as
/// "offset: quote".
List<String> _quoteRunaways(String src) => [
      for (final l in tsStringLiterals(src))
        if ((src[l.offset] == '"' || src[l.offset] == "'") &&
            src.substring(l.offset, l.end).replaceAll('\\\n', '').contains('\n'))
          '${l.offset}: ${src[l.offset]}',
    ];

/// null = the declared key is built and every nested segment is a key of its
/// builder block; else why not.
String? _checkDeclared(String name, Iterable<String> nested,
    [({String keyFile, String blockFile, String block, String reason})? decl]) {
  final d = decl ?? _declared[name]!;
  final keySrc = File(d.keyFile).readAsStringSync();
  if (!tsStringLiterals(keySrc).any((l) => l.text == name)) {
    return "declared '$name' is not a key literal in ${d.keyFile}";
  }
  final blockSrc = File(d.blockFile).readAsStringSync();
  final at = blockSrc.indexOf(d.block);
  if (at < 0) return "declared '$name': block '${d.block}' not in ${d.blockFile}";
  // The body ends at the brace that closes the block's own `{` (delta D3).
  final open = at + d.block.lastIndexOf('{');
  final end = tsMatchingBrace(blockSrc, open);
  if (end < 0) return "declared '$name': block '${d.block}' never closes";
  final body = blockSrc.substring(at, end + 1);
  final keys = tsStringLiterals(body).map((l) => l.text).toSet();
  for (final n in nested) {
    if (!keys.contains(n)) return "declared '$name' but '$n' is not a key in ${d.block}";
  }
  return null;
}

void _collectKeys(Object? v, Set<String> out) {
  if (v is Map) {
    for (final e in v.entries) {
      out.add(e.key.toString());
      _collectKeys(e.value, out);
    }
  } else if (v is List) {
    for (final e in v) {
      _collectKeys(e, out);
    }
  }
}

final _dbArgRe = RegExp(
    r'''\.(?:from|select|eq|neq|gt|gte|lt|lte|in|is|ilike|like|order|not|or|filter|contains|match|update|upsert|insert|rpc)\(\s*["'`]([^"'`]*)["'`]''');

/// null = the entry is valid; else why not.
String? _checkWordEntry(String word, Map entry, Set<String> dbWords) {
  final cat = entry['category'];
  final file = entry['file'] as String?;
  final reason = (entry['reason'] as String?) ?? '';
  switch (cat) {
    case 'tool_field':
      if (file == null) return 'tool_field needs a file';
      final code = tsCodeOnly(File(file).readAsStringSync());
      return RegExp('\\b$word\\b').hasMatch(code)
          ? null
          : "tool_field '$word' is not a key or field in $file's code (strings stripped)";
    case 'db':
      return dbWords.contains(word) ? null : "db '$word' is in no .from/.select/.eq(...) argument";
    case 'value':
      if (file == null) return 'value needs a file';
      final lits = tsStringLiterals(File(file).readAsStringSync()).map((l) => l.text);
      return lits.contains(word) ? null : "value '$word' is not a string literal in $file";
    default:
      if (cat is! String || cat.isEmpty) return 'no category';
      return reason.length >= 20 ? null : "category '$cat' needs a reason (20+ chars)";
  }
}

Set<String> _dbWords() {
  final out = <String>{};
  final dir = Directory(_fn);
  for (final e in dir.listSync(recursive: true)) {
    final p = e.path.replaceAll(r'\', '/');
    if (e is! File || !p.endsWith('.ts') || p.contains('/__tests__/') || p.endsWith('_test.ts')) {
      continue;
    }
    for (final m in _dbArgRe.allMatches(e.readAsStringSync())) {
      out.addAll(_wordRe.allMatches(m.group(1)!).map((w) => w.group(0)!));
      out.addAll(RegExp(r'[a-z][a-z0-9_]*').allMatches(m.group(1)!).map((w) => w.group(0)!));
    }
  }
  return out;
}

Map<String, dynamic> _wordsAllowlist() => jsonDecode(
        File('$_fn/_shared/testdata/server_text_words.json').readAsStringSync())
    as Map<String, dynamic>;

void main() {
  group('the TS string lexer', () {
    test('quotes, escapes and comments', () {
      final l = tsStringLiterals(
          'const a = "x\\"y"; // "not this"\n/* "nor this" */ const b = \'it\\\'s\';');
      expect(l.map((e) => e.text), ['x"y', "it's"]);
    });
    test('a template: \${...} is one placeholder, nested strings and braces honoured', () {
      final l = tsStringLiterals(r'const t = `a ${f("}", {x: `in`})} b \` c`;');
      expect(l.single.text, 'a $kTsPlaceholder b ` c');
    });
    test('module specifiers are flagged', () {
      final l = tsStringLiterals(
          'import { z } from "npm:zod";\nimport "./side.ts";\nconst m = await import("./m.ts");\nconst s = "text";');
      expect(l.map((e) => e.isImport), [true, true, true, false]);
    });
    test('a regex literal is skipped, division is not a regex', () {
      final l = tsStringLiterals(
          r'const r = /"[\/"]/g; const d = a / b; const s = "after";' '\n'
          r'x.replace(/`/g, "q");');
      expect(l.map((e) => e.text), ['after', 'q']);
    });
    test('// inside a string is not a comment', () {
      final l = tsStringLiterals('const u = "https://x.y"; const v = "z";');
      expect(l.map((e) => e.text), ['https://x.y', 'z']);
    });
    test('a \\uXXXX escape is decoded, a line continuation dropped', () {
      final l = tsStringLiterals('const a = "\\u2014"; const b = "p\\\nq";');
      expect(l.map((e) => e.text), ['—', 'pq']);
    });
    test('a regex after return is skipped; a comment inside \${} is not text', () {
      expect(tsStringLiterals(r'function f(x) { return /"/.test(x); } const s = "after";')
          .map((e) => e.text), ['after']);
      // An apostrophe in a comment inside \${} must not open a string (the
      // weekly-report template, B-pass seat B).
      final l = tsStringLiterals("const t = `a \${x /* it's } */} b`; const u = \"c\";");
      expect(l.map((e) => e.text), ['a $kTsPlaceholder b', 'c']);
      final m = tsStringLiterals("const t = `a \${x // it's\n} b`; const u = \"c\";");
      expect(m.map((e) => e.text), ['a $kTsPlaceholder b', 'c']);
    });
    test('the newline canary fires on a lost quote, not on a template or a continuation', () {
      expect(_quoteRunaways('const a = "x;\nconst b = "y";'), isNotEmpty);
      expect(_quoteRunaways("const a = 'x;\nconst b = 'y';"), isNotEmpty);
      expect(_quoteRunaways('const t = `a\nb`; const s = "p\\\nq";'), isEmpty);
    });
    test('tsMatchingBrace skips braces in strings and comments', () {
      const src = 'f() { a("}"); /* } */ if (x) { y; } // }\n} tail }';
      final open = src.indexOf('{');
      expect(tsMatchingBrace(src, open), src.indexOf('} tail'));
      expect(tsMatchingBrace('g() { {', 4), -1);
    });
    test('tsCodeOnly blanks literal bodies and comments, keeps code', () {
      final c = tsCodeOnly('const a = { k_one: "w_two" }; // w_three\n/* w_four */ x.k_five;');
      expect(c, contains('k_one'));
      expect(c, contains('k_five'));
      expect(c, isNot(contains('w_two')));
      expect(c, isNot(contains('w_three')));
      expect(c, isNot(contains('w_four')));
    });
    test('the real input files lex to many literals and no stray giant one', () {
      final lits = _inputLiterals();
      expect(lits.keys, containsAll(_sharedFiles));
      // B-pass seat B (B5): the tool-text table and the weekly-report diet line.
      expect(lits.keys, containsAll(
          ['$_fn/_shared/parity_declarations.ts', '$_fn/_shared/diet_strategies.ts']));
      expect(lits['$_fn/_shared/captain_manual.ts']!.join().contains('THE CAPTAIN'), isTrue);
      for (final e in lits.entries) {
        // The manual's one long template is exempt on purpose (it holds THE
        // CAPTAIN header); any other literal over 8000 chars, the manual's
        // others included, is a quote the lexer lost (cap was 40000).
        for (final s in e.value) {
          if (e.key.endsWith('/captain_manual.ts') && s.contains('THE CAPTAIN')) continue;
          expect(s.length, lessThan(8000), reason: '${e.key}: a runaway literal');
        }
      }
      // Canary: TS forbids a raw newline inside a "..." or '...' literal, so
      // one means the lexer started a string where none was.
      for (final f in lits.keys) {
        expect(_quoteRunaways(File(f).readAsStringSync()), isEmpty, reason: f);
      }
    });
  });

  group('the built snapshot', () {
    late Directory tempDir;
    setUp(() async {
      tempDir = await setUpHiveForTests();
      setTestClockTo(_clock);
    });
    tearDown(() async {
      resetTestClock();
      PurchaseMode.debugOverrideForTests = null;
      DietStrategyFlags.debugEnabledOverride = null;
      DietSupplementsFlags.debugEnabledOverride = null;
      await tearDownHiveForTests(tempDir);
    });

    test('the fixture reaches every conditional key, under the trim budgets', () async {
      final b = await _build();
      final baseJson = jsonEncode(b.base);
      expect(baseJson.length, lessThan(8500),
          reason: 'base snapshot is ${baseJson.length} chars: the fixture is too big '
              '(a trim would halve or drop keys)');
      final profile = b.base['profile'] as Map;
      expect(profile['diet_strategy'], isNotNull);
      // OI-651: the manual names the strategy by this label.
      expect(profile['diet_strategy_label'], 'Balanced');
      expect(profile['diet_supplements'], isTrue);
      expect((b.base['subscription'] as Map)['list_price_inr'], isA<Map>());
      expect(b.base['daily_targets'], isA<Map>());
      expect((b.base['today_workout'] as Map)['exercises'], isNotEmpty);
      expect(b.base['personal_records'], isNotEmpty);
      expect(b.base['custom_exercises'], isNotEmpty);
      expect(b.base['saved_templates'], isNotEmpty);
      final sessions = (b.base['current_plan_summary'] as Map)['weekly_sessions'] as List;
      expect(sessions, isNotEmpty);
      final derived = _derivedEnrichKeys();
      expect(derived, containsAll(_branchMessages.keys),
          reason: 'the hand table lists a key the builder no longer writes');
      expect(_branchMessages.keys, containsAll(derived),
          reason: 'a new enrich branch has no row in _branchMessages');
      for (final e in b.branches.entries) {
        final json = jsonEncode(e.value);
        expect(json.length, lessThan(9500), reason: '${e.key}: ${json.length} chars');
        expect(e.value.containsKey(e.key), isTrue,
            reason: "branch '${e.key}' did not run ('${_branchMessages[e.key]}'), "
                'or the fixture has no data for it');
      }
      // 4e-ii-a2-ii-b: the manual names weight_trend.change; the fixture's
      // weigh-ins must build it, or path (a) resolves only `entries`.
      final wt = b.branches['weight_trend']!['weight_trend'] as Map;
      expect(wt['change'], isA<String>());
    });

    test('(a)+(b) every snapshot path in the input set resolves', () async {
      final b = await _build();
      final snap = b.union;
      final failures = <String>[];
      for (final e in _inputLiterals().entries) {
        for (final s in e.value) {
          for (final m in _snapPathRe.allMatches(s)) {
            final why = _resolve(snap, m.group(1)!);
            if (why != null) failures.add('${e.key}: snapshot.${m.group(1)} -> $why');
          }
          for (final m in _barePathRe.allMatches(s)) {
            final top = m.group(1)!;
            if (!snap.containsKey(top) && !_declared.containsKey(top)) continue;
            final start = m.start;
            if (start >= 9 && s.substring(start - 9, start) == 'snapshot.') continue;
            final path = '$top${m.group(2)}';
            final why = _resolve(snap, path);
            if (why != null) failures.add('${e.key}: $path -> $why');
          }
        }
      }
      expect(failures.toSet().toList()..sort(), isEmpty);
    });

    test('(c) every snake_case word is a snapshot key or a declared word', () async {
      final b = await _build();
      final keys = <String>{};
      _collectKeys(b.union, keys);
      keys.addAll(_declared.keys);
      final allow = _wordsAllowlist();
      final dbWords = _dbWords();
      final unknown = <String, Set<String>>{};
      final seen = <String>{};
      for (final e in _inputLiterals().entries) {
        for (final s in e.value) {
          for (final m in _wordRe.allMatches(s)) {
            final w = m.group(0)!;
            seen.add(w);
            if (keys.contains(w) || allow.containsKey(w)) continue;
            unknown.putIfAbsent(w, () => {}).add(e.key);
          }
        }
      }
      expect(unknown.keys.toList()..sort(), isEmpty,
          reason: unknown.entries.map((e) => '${e.key}: ${e.value.join(', ')}').join('\n'));
      final bad = <String>[];
      var visited = 0;
      for (final e in allow.entries) {
        visited++;
        final why = _checkWordEntry(e.key, e.value as Map, dbWords);
        if (why != null) bad.add('${e.key}: $why');
        if (!seen.contains(e.key)) bad.add('${e.key}: stale (no input literal uses it)');
        if (keys.contains(e.key)) bad.add('${e.key}: is a snapshot key, needs no entry');
      }
      expect(visited, allow.length);
      expect(visited, greaterThan(50), reason: 'the allow-list did not load');
      expect(bad, isEmpty);
    });
  });

  group('the allow-list checks themselves', () {
    test('a tool_field word only inside a string is refused', () {
      final dir = Directory.systemTemp.createTempSync('stw');
      final f = File('${dir.path}/t.ts')
        ..writeAsStringSync('const a = { real_key: 1 }; const s = "only_in_string";');
      expect(_checkWordEntry('real_key', {'category': 'tool_field', 'file': f.path}, {}), isNull);
      expect(_checkWordEntry('only_in_string', {'category': 'tool_field', 'file': f.path}, {}),
          isNotNull);
      dir.deleteSync(recursive: true);
    });
    test('a value word must be a whole literal; a db word must be in a query argument', () {
      final dir = Directory.systemTemp.createTempSync('stw');
      final f = File('${dir.path}/t.ts')
        ..writeAsStringSync('const a = "whole_word"; const b = "in whole_part text"; // "in_comment"');
      expect(_checkWordEntry('whole_word', {'category': 'value', 'file': f.path}, {}), isNull);
      expect(_checkWordEntry('whole_part', {'category': 'value', 'file': f.path}, {}), isNotNull);
      expect(_checkWordEntry('in_comment', {'category': 'value', 'file': f.path}, {}), isNotNull);
      expect(_checkWordEntry('a_table', {'category': 'db'}, {'a_table'}), isNull);
      expect(_checkWordEntry('a_table', {'category': 'db'}, {'other'}), isNotNull);
      dir.deleteSync(recursive: true);
    });
    test('a declared key: built in code, nested keys inside the builder block only', () {
      expect(_resolve(<String, dynamic>{}, 'hold.is_deload'), isNull);
      expect(_resolve(<String, dynamic>{}, 'hold.sessions_completed'), isNull);
      expect(_resolve(<String, dynamic>{}, 'hold.no_such_key'), isNotNull);
      // A key literal of the same file but outside holdSnapshotBlock.
      final src = File(_declared['hold']!.blockFile).readAsStringSync();
      expect(src.contains("'current_phase'"), isTrue);
      expect(_resolve(<String, dynamic>{}, 'hold.current_phase'), isNotNull);
      expect(_resolve(<String, dynamic>{}, 'plan_status.no_such_key'), isNotNull);
    });
    test('a declared key named only in a comment is refused (delta D1)', () {
      final dir = Directory.systemTemp.createTempSync('decl');
      addTearDown(() => dir.deleteSync(recursive: true));
      File('${dir.path}/block.dart').writeAsStringSync(
          "  Map<String, dynamic>? blk() {\n    return {'inner': 1};\n  }\n  void other() { final m = {'outer': 2}; }\n");
      ({String keyFile, String blockFile, String block, String reason}) decl(String keySrc) {
        File('${dir.path}/key.dart').writeAsStringSync(keySrc);
        return (
          keyFile: '${dir.path}/key.dart',
          blockFile: '${dir.path}/block.dart',
          block: 'Map<String, dynamic>? blk() {',
          reason: 'test',
        );
      }
      expect(_checkDeclared('k', ['inner'], decl("final m = {'k': blk()};")), isNull);
      // Other key literals are present, so only the name test can refuse.
      expect(_checkDeclared('k', ['inner'], decl("/// 'k' is built elsewhere\nfinal m = {'other': 1};")),
          isNotNull);
      expect(_checkDeclared('k', ['inner'], decl("// k\nfinal m = {'kk': 1};")), isNotNull);
      // A key of the same file outside the block is refused.
      expect(_checkDeclared('k', ['outer'], decl("final m = {'k': blk()};")), isNotNull);
    });
    test('an other-category entry without a reason is refused', () {
      expect(_checkWordEntry('x_y', {'category': 'enum'}, {}), isNotNull);
      expect(_checkWordEntry('x_y', {'category': 'enum', 'reason': 'a reason long enough here'}, {}),
          isNull);
    });
    test('the path resolver needs a seeded element for a [] segment', () {
      final snap = <String, dynamic>{
        'a': [
          {'b': 1},
        ],
        'e': <dynamic>[],
      };
      expect(_resolve(snap, 'a[].b'), isNull);
      expect(_resolve(snap, 'a[].c'), isNotNull);
      expect(_resolve(snap, 'e[].b'), isNotNull);
      expect(_resolve(snap, 'a.b'), isNotNull, reason: 'a list read as an object');
      expect(_resolve(snap, 'zz.b'), isNotNull);
    });
  });
}
