// Keeps the rules that load BY TOPIC honest (OI-742, docs/plans/shorter-feature-rules.md).
//
// `<folder>/.claude/rules/<topic>.md` is loaded by Claude Code only when a file that matches its
// `paths:` list is read or edited. The danger is silence: a rule that stops loading looks like
// no rule at all. So for every `.claude/rules` folder under lib/ and supabase/:
//   1. every code file belongs to a topic, or is listed below as "general rules only";
//   2. a code file that a topic NAMES, by file name or by a name declared only there, loads that topic;
//   3. every pattern is a literal path or `dir/**`, and matches something (a rename fails);
//   4. the folder's CLAUDE.md index and the topic files agree;
//   5. no file is past its size limit; at 40,000 characters an on-demand file is cut for a 200K-window model.
// Pure functions over a map path -> text; each has a fixture below that must fail.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Code files that need only the folder's CLAUDE.md, each with the reason.
const _generalOnly = <String, Map<String, String>>{
  'lib/core/services': {
    'app_events_service.dart': 'no topic rule names it',
    'hive_key_migrator.dart': 'no topic rule names it',
    'library_retired_ids.dart': 'a list of ids',
    'local_onboarding_evidence.dart': 'no topic rule names it',
    'provider_retry.dart': 'its rule is in CLAUDE.md (a failed load)',
    'request_gate.dart': 'its rule is in CLAUDE.md (request_gate)',
    'result.dart': 'a type',
    'seed_service.dart': 'no topic rule names it',
    'unit_pref_flags.dart': 'flags',
    'units_pref_adopter.dart': 'no topic rule names it',
    'usage_counter_service.dart': 'its rule is in CLAUDE.md (usage counter)',
    'user_config_migrator.dart': 'its rule is in CLAUDE.md (migrators)',
    'write_result.dart': 'a type',
  },
  'lib/features/ai_coach': {
    'screens/ai_coach/quick_prompts.dart': 'no topic rule names it',
    'screens/ai_coach/status_pill.dart': 'its rule is ADR-0022 (no purchase wording without a purchase mode)',
    'screens/ai_coach/welcome_view.dart': 'no topic rule names it',
    'services/induction_service.dart': 'the onboarding commitment, no topic rule names it',
    'widgets/coach_deep_analysis_card.dart': 'no topic rule names it',
    'widgets/coach_insight_section.dart': 'no topic rule names it',
    'widgets/coach_patterns_card.dart': 'no topic rule names it',
    'widgets/coach_suggested_actions.dart': 'no topic rule names it',
    'widgets/compass_tools_sheet.dart': 'only opens the forms; the forms load their topics',
    'widgets/context_chip.dart': 'looks only',
    'widgets/prediction_card.dart': 'no topic rule names it',
  },
  'lib/features/home': {
    'widgets/ai_insight_card.dart': 'no topic rule names it',
    'widgets/completeness_nudge.dart': 'no topic rule names it',
    'widgets/quick_action_button.dart': 'looks only',
    'widgets/quote_card.dart': 'looks only',
  },
  'lib/features/nutrition': {
    'widgets/calorie_ring_painter.dart': 'looks only',
    'widgets/macro_bar.dart': 'looks only',
  },
};

/// Code files a topic mentions only in passing: `file` (any topic) or `topic/file` -> reason.
const _mentionOnly = <String, Map<String, String>>{
  'lib/core/services': {
    'hive_service.dart': 'a helper every topic calls',
    'hive_user_session.dart': 'a helper every topic calls',
    'guarded_box.dart': 'a helper every topic calls',
    'error_telemetry.dart': 'a helper every topic calls',
    'supabase_service.dart': 'a helper every topic calls',
    'request_gate.dart': 'its rule is in CLAUDE.md',
    'write_result.dart': 'a type every writer returns',
    'food.md/serial_slot.dart': 'the slot sync uses the helper',
    'speech.md/serial_slot.dart': 'the speech service uses the helper',
    'custom-exercises.md/day_swap/day_swap_allowance.dart': 'another `hiveKey`',
    'custom-exercises.md/sync/measurement_push_rules.dart': 'named as the precedent only',
  },
};

/// The folder's CLAUDE.md (its growth is also watched by check_context_artifact_budget.dart).
const _maxChars = 40000;

/// A topic: past this, split it by its code files instead of raising the number.
const _maxTopicChars = 25000;

class RuleFolder {
  RuleFolder(this.code, this.claudeMd, this.topics);

  /// Path relative to the folder -> source.
  final Map<String, String> code;
  final String claudeMd;

  /// File name of the topic -> text.
  final Map<String, String> topics;
}

List<String> patternsOf(String topicText) {
  final m = RegExp(r'^---\npaths:\n((?:  - "[^"\n]+"\n)+)---\n').firstMatch(topicText);
  if (m == null) return const [];
  return RegExp(r'"([^"]+)"').allMatches(m.group(1)!).map((x) => x.group(1)!).toList();
}

bool isPlainPattern(String p) => RegExp(r'^[\w./-]+(/\*\*)?$').hasMatch(p);

bool matches(String pattern, String file) => pattern.endsWith('/**')
    ? file.startsWith(pattern.substring(0, pattern.length - 2))
    : file == pattern;

/// Types, functions, getters and constants declared at top level or as a class member (at most two
/// spaces in). Fields are left out: `userId` or `timeout` is a word, not a pointer to a file.
Set<String> declaredNames(String source) {
  final type = RegExp(r'^(?:(?:abstract|base|final|sealed|interface) )*(?:mixin class|class|enum|mixin|extension type|extension|typedef) (\w+)');
  final constant = RegExp(r'^(?:  )?(?:static )?const (?:[\w<>?, ]+ )?(\w+) =');
  // `final xProvider = ...`, `static final instance = ...`: only at top level or static, so no plain field.
  final value = RegExp(r'^(?:  static |export )?(?:late )?(?:final|const) (?:[\w<>?, ]+ )?(\w+)\s*(?:=|$)');
  final sql = RegExp(r'^\s*CREATE (?:OR REPLACE )?FUNCTION (?:public\.)?(\w+)', caseSensitive: false);
  final function = RegExp(r'^(?:  )?(?! )(?!(?:return|await|throw|if|for|while|else|case|yield|assert|switch|const|new)\b)'
      r'[A-Za-z_][^=;(]*[ >?](\w+)(?:<[^(]*>)?\(');
  final getter = RegExp(r'^(?:  )?(?:static )?[A-Za-z_][^=;(]* get (\w+)\b');
  final out = <String>{};
  for (final line in source.split('\n')) {
    final m = type.firstMatch(line) ??
        constant.firstMatch(line) ??
        value.firstMatch(line) ??
        sql.firstMatch(line) ??
        getter.firstMatch(line) ??
        function.firstMatch(line);
    // A name without a capital or underscore inside (`ensure`, `expired`) is a word too.
    if (m != null && RegExp(r'.[A-Z_]').hasMatch(m.group(1)!)) out.add(m.group(1)!);
  }
  return out;
}

List<String> problemsOf(RuleFolder f,
    {Map<String, String> generalOnly = const {}, Map<String, String> mentionOnly = const {}}) {
  final out = <String>[];
  final patterns = {for (final t in f.topics.entries) t.key: patternsOf(t.value)};
  bool loads(String topic, String file) => patterns[topic]!.any((p) => matches(p, file));

  for (final file in f.code.keys) {
    final assigned = f.topics.keys.any((t) => loads(t, file));
    if (!assigned && !generalOnly.containsKey(file)) out.add('no topic for $file');
    if (assigned && generalOnly.containsKey(file)) out.add('$file is both in a topic and general only');
  }
  for (final g in generalOnly.keys) {
    if (!f.code.containsKey(g)) out.add('general-only file is gone: $g');
  }

  final declaredIn = <String, Set<String>>{};
  f.code.forEach((file, src) {
    for (final n in declaredNames(src)) {
      (declaredIn[n] ??= {}).add(file);
    }
  });
  final usedExceptions = <String>{};
  f.topics.forEach((topic, text) {
    if (patterns[topic]!.isEmpty) out.add('$topic has no paths');
    for (final p in patterns[topic]!) {
      if (!isPlainPattern(p)) {
        out.add('$topic: pattern "$p" is not a literal path or dir/**');
      } else if (!f.code.keys.any((c) => matches(p, c))) {
        out.add('$topic: pattern "$p" matches nothing');
      }
    }
    final body = text.substring(text.indexOf('\n---\n') + 1);
    final needed = <String, String>{};
    for (final m in RegExp(r'[\w/]+\.(?:dart|ts)\b').allMatches(body)) {
      final name = m.group(0)!;
      for (final c in f.code.keys) {
        if (c == name || (!name.contains('/') && c.endsWith('/$name'))) needed[c] = name;
      }
    }
    for (final span in RegExp(r'`([^`\n]+)`').allMatches(body)) {
      for (final m in RegExp(r'\w{6,}').allMatches(span.group(1)!)) {
        final where = declaredIn[m.group(0)!];
        if (where != null && where.length == 1) needed.putIfAbsent(where.single, () => m.group(0)!);
      }
    }
    needed.forEach((file, why) {
      if (loads(topic, file)) return;
      for (final key in [file, '$topic/$file']) {
        if (mentionOnly.containsKey(key)) {
          usedExceptions.add(key);
          return;
        }
      }
      out.add('$topic names "$why" of $file, which does not load it');
    });
    // Only the topic's OWN index row counts: the same name elsewhere in CLAUDE.md is not an index.
    final own = f.claudeMd
        .split('\n')
        .firstWhere((l) => l.startsWith('| `.claude/rules/$topic` |'), orElse: () => '');
    if (own.isEmpty) out.add('CLAUDE.md does not list $topic');
    for (final row in RegExp(r'^\| (.+?) \| ', multiLine: true).allMatches(body)) {
      final cell = row.group(1)!;
      if (cell == 'Concept' || cell == 'Pitfall') continue;
      final names = RegExp(r'`([a-z]+(?:_[a-z]+)+)`').allMatches(cell).map((m) => m.group(1)!).toList();
      for (final n in names.isEmpty ? [cell] : names) {
        if (!own.contains(n)) out.add('the index does not name "$n" of $topic');
      }
    }
    var inTests = false;
    for (final line in body.split('\n')) {
      if (line.startsWith('## ')) inTests = line.contains('Tests');
      if (inTests || !RegExp(r'^(?:- |\*\*)').hasMatch(line)) continue;
      // A moved bullet or paragraph is found by its bold start, its first code name, or its first words.
      final name = RegExp(r'^(?:- )?\*\*(.+?)(?: \(.*?)?:?\*\*').firstMatch(line)?.group(1) ??
          RegExp(r'^- [^`]*`([^`]+)`').firstMatch(line)?.group(1) ??
          RegExp(r'^- ([^:(]+)').firstMatch(line)?.group(1)?.trim();
      if (name != null && !own.contains(name)) out.add('the index does not name "$name" of $topic');
    }
    if (text.length > _maxTopicChars) out.add('$topic has ${text.length} characters');
  });
  for (final k in mentionOnly.keys) {
    if (!usedExceptions.contains(k)) out.add('exception is not needed: $k');
  }
  for (final m in RegExp(r'^\| `\.claude/rules/([\w-]+\.md)` \|', multiLine: true).allMatches(f.claudeMd)) {
    if (!f.topics.containsKey(m.group(1)!)) out.add('CLAUDE.md lists ${m.group(1)}, which does not exist');
  }
  if (f.claudeMd.length > _maxChars) out.add('CLAUDE.md has ${f.claudeMd.length} characters');
  return out;
}

String _slash(String p) => p.replaceAll(r'\', '/');

Map<String, RuleFolder> readRuleFolders() {
  final out = <String, RuleFolder>{};
  for (final root in ['lib', 'supabase']) {
    for (final e in Directory(root).listSync(recursive: true, followLinks: false)) {
      if (e is! Directory || !_slash(e.path).endsWith('/.claude/rules')) continue;
      final folder = e.parent.parent;
      final base = '${_slash(folder.path)}/';
      final code = <String, String>{};
      for (final c in folder.listSync(recursive: true, followLinks: false).whereType<File>()) {
        final rel = _slash(c.path).substring(base.length);
        if (rel.endsWith('.dart') || rel.endsWith('.ts') || rel.endsWith('.sql')) code[rel] = c.readAsStringSync();
      }
      out[_slash(folder.path)] = RuleFolder(
        code,
        File('${base}CLAUDE.md').readAsStringSync(),
        {
          for (final t in e.listSync().whereType<File>())
            _slash(t.path).split('/').last: t.readAsStringSync().replaceAll('\r\n', '\n'),
        },
      );
    }
  }
  return out;
}

RuleFolder _fixture({
  String paths = '  - "a.dart"\n  - "sub/**"\n',
  String body = 'Use `alphaWriter` in `a.dart`.',
  Map<String, String> extraCode = const {},
  String index = '| `.claude/rules/one.md` | alpha |\n',
}) =>
    RuleFolder(
      {'a.dart': 'void alphaWriter() {}\n', 'sub/b.dart': 'class BetaReader {}\n', ...extraCode},
      index,
      {'one.md': '---\npaths:\n$paths---\n\n# One\n\n$body\n'},
    );

void main() {
  final folders = readRuleFolders();

  test('the folders with topic rules are found', () {
    expect(folders.keys, contains('lib/core/services'));
    expect(folders['lib/core/services']!.code.length, greaterThan(150));
    // A folder with an entry below had topics; if they are gone, so are its rules.
    expect(folders.keys, containsAll(_generalOnly.keys));
    expect(folders['lib/core/services']!.topics, isNotEmpty);
  });

  for (final e in folders.entries) {
    test('${e.key}: every rule loads where it is needed', () {
      final problems = problemsOf(e.value,
          generalOnly: _generalOnly[e.key] ?? const {}, mentionOnly: _mentionOnly[e.key] ?? const {});
      expect(problems, isEmpty,
          reason: '${problems.join('\n')}\nadd the file to the `paths:` of the right topic in '
              '${e.key}/.claude/rules/, or to _generalOnly / _mentionOnly in this test with a reason');
    });
  }

  group('each check can fail', () {
    test('a clean fixture has no problem', () => expect(problemsOf(_fixture()), isEmpty));
    test('a new code file without a topic', () {
      final f = _fixture(extraCode: {'new.dart': ''});
      expect(problemsOf(f), ['no topic for new.dart']);
      expect(problemsOf(f, generalOnly: {'new.dart': 'why'}), isEmpty);
    });
    test('a general-only file that is gone, or has a topic', () {
      expect(problemsOf(_fixture(), generalOnly: {'gone.dart': 'why'}), ['general-only file is gone: gone.dart']);
      expect(problemsOf(_fixture(), generalOnly: {'a.dart': 'why'}), hasLength(1));
    });
    test('a rule names a file that does not load it', () {
      final f = _fixture(body: 'See `c.dart`.', extraCode: {'c.dart': ''});
      expect(problemsOf(f, generalOnly: {'c.dart': 'why'}), ['one.md names "c.dart" of c.dart, which does not load it']);
    });
    test('a rule names a function, not the file', () {
      final f = _fixture(body: 'Call `Gamma.gammaWriter()` first.', extraCode: {
        'c.dart': 'class Gamma {\n  Future<Map<String, int>> gammaWriter(int x) async {}\n}\n',
      });
      expect(problemsOf(f, generalOnly: {'c.dart': 'why'}),
          ['one.md names "gammaWriter" of c.dart, which does not load it']);
      expect(problemsOf(f, generalOnly: {'c.dart': 'why'}, mentionOnly: {'one.md/c.dart': 'why'}), isEmpty);
    });
    test('an exception nobody needs', () {
      expect(problemsOf(_fixture(), mentionOnly: {'one.md/a.dart': 'why'}), ['exception is not needed: one.md/a.dart']);
    });
    test('a pattern that matches nothing, is not plain, or is missing', () {
      expect(problemsOf(_fixture(paths: '  - "a.dart"\n  - "sub/**"\n  - "old.dart"\n')),
          ['one.md: pattern "old.dart" matches nothing']);
      expect(problemsOf(_fixture(paths: '  - "a.dart"\n  - "sub/**"\n  - "x_*.dart"\n')),
          ['one.md: pattern "x_*.dart" is not a literal path or dir/**']);
      expect(problemsOf(_fixture(paths: '')), contains('one.md has no paths'));
    });
    test('the index and the files disagree', () {
      expect(problemsOf(_fixture(index: '')), ['CLAUDE.md does not list one.md']);
      expect(problemsOf(_fixture(index: '| `.claude/rules/one.md` | a |\n| `.claude/rules/two.md` | b |\n')),
          ['CLAUDE.md lists two.md, which does not exist']);
    });
    test('a row that the index does not name', () {
      expect(problemsOf(_fixture(body: '| `some_concept` | writer | reader |')),
          ['the index does not name "some_concept" of one.md']);
      expect(problemsOf(_fixture(body: '| A pitfall | avoid | source |')), hasLength(1));
    });
    test('a name that stands elsewhere in CLAUDE.md, not in the row of its topic', () {
      const index = '| `.claude/rules/one.md` | alpha |\n\n- `some_concept_test.dart`\n';
      expect(problemsOf(_fixture(body: '| `some_concept` | writer | reader |', index: index)),
          ['the index does not name "some_concept" of one.md']);
      expect(problemsOf(_fixture(body: '- `some_concept` draws it.', index: index)),
          ['the index does not name "some_concept" of one.md']);
    });
    test('a bullet without a code name', () {
      expect(problemsOf(_fixture(body: '- Plain words (why).')), ['the index does not name "Plain words" of one.md']);
    });
    test('a paragraph that the index does not name', () {
      expect(problemsOf(_fixture(body: '- `lost_widget` draws it.')), ['the index does not name "lost_widget" of one.md']);
      expect(problemsOf(_fixture(body: '**Lost rule (OI-1).** Text.')), ['the index does not name "Lost rule" of one.md']);
      expect(problemsOf(_fixture(body: '## Tests pinning\n\n- `some_test.dart`')), isEmpty);
    });
    test('the ways a name is declared', () {
      expect(
          declaredNames('final fooProvider = 1;\nmixin class MixB {}\n  static final theThing = 2;\n  final String userId;\n'
              'const kMax = 1;\n  bool get isOn => true;\nexport const capLimit = 3;\nCREATE OR REPLACE FUNCTION public.do_it(\n'
              '  static Future<Map<String, int>?> loadAll(\n    return callIt(\n'),
          {'fooProvider', 'MixB', 'theThing', 'kMax', 'isOn', 'capLimit', 'do_it', 'loadAll'});
    });
    test('a file past the size at which it is cut', () {
      expect(problemsOf(_fixture(body: 'x' * 25000)), hasLength(1));
      expect(problemsOf(_fixture(index: '| `.claude/rules/one.md` | a |\n${'x' * 40000}')), hasLength(1));
    });
  });
}
