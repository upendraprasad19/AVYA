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
  'lib/features/profile': {
    'providers/profile_completeness_provider.dart': 'no topic rule names it',
    'screens/credits_licenses_screen.dart': 'no topic rule names it',
    'screens/profile/body_stats.dart': 'lays out a card',
    'screens/profile/build_card.dart': 'lays out a card',
    'screens/profile/daily_completion.dart': 'lays out a card',
    'screens/profile/flush_card.dart': 'lays out a card',
    'screens/profile/launch_url.dart': 'opens a link',
    'screens/profile/open_instagram.dart': 'opens a link',
    'screens/profile/perform_sign_out.dart': 'the sign-out rules are in lib/core/services and lib/features/auth',
    'screens/profile/prediction_card.dart': 'the old Predictions, no topic rule names it',
    'screens/profile/prediction_sheet.dart': 'the old Predictions, no topic rule names it',
    'screens/profile/privacy_dialog.dart': 'no topic rule names it',
    'screens/profile/sign_out_dialog.dart': 'the sign-out rules are in lib/core/services and lib/features/auth',
    'screens/settings_screen.dart': 'its rule is in CLAUDE.md (Screens)',
    'services/body_composition_stats.dart': 'no topic rule names it',
    'services/coach_athlete_state_flag.dart': 'a debug switch',
    'services/workout_box_walks.dart': 'two walks for the export, no topic rule names it',
    'utils/profile_image_url.dart': 'no topic rule names it',
    'widgets/badges_grid.dart': 'looks only',
    'widgets/baseline_grid.dart': 'looks only',
    'widgets/build_stamp.dart': 'looks only',
    'widgets/journey_phase_dots.dart': 'looks only',
    'widgets/menu_item.dart': 'looks only',
    'widgets/profile_banner.dart': 'looks only',
    'widgets/profile_completeness_card.dart': 'looks only',
    'widgets/profile_identity.dart': 'looks only',
    'widgets/profile_row.dart': 'looks only',
    'widgets/section_header.dart': 'looks only',
    'widgets/slim_achievements_card.dart': 'looks only',
    'widgets/stat_card.dart': 'looks only',
  },
  'lib/features/train': {
    'providers/video_render_provider.dart': 'no topic rule names it',
    'services/quote_picker.dart': 'no topic rule names it',
    'utils/set_count_label.dart': 'a label',
    'widgets/day_card.dart': 'looks only',
    'widgets/muscle_recovery_map.dart': 'looks only',
    'widgets/rest_timer.dart': 'no topic rule names it',
    'widgets/rest_timer_modal.dart': 'no topic rule names it',
    'widgets/roadmap_year_band.dart': 'looks only',
  },
  'lib/shared/repositories/plan_engine': {
    'muscle_groups.dart': 'names of muscles',
    'superset_pairer.dart': 'its line is in CLAUDE.md (the pipeline)',
  },
  'supabase/functions': {
    '_shared/body_measurement_sites.ts': 'no topic rule names it',
    '_shared/body_stats_line.ts': 'no topic rule names it',
    '_shared/client_key.ts': 'no topic rule names it',
    '_shared/cron_auth.ts': 'its rule is in CLAUDE.md (cron auth)',
    '_shared/cron_telemetry.ts': 'its rule is in CLAUDE.md (cron telemetry)',
    '_shared/deadline_test_kit.ts': 'for tests',
    '_shared/error.ts': 'its rule is in CLAUDE.md (catch blocks)',
    '_shared/gemini_fake_fetch.ts': 'for tests',
    '_shared/ist_date.ts': 'its rule is in CLAUDE.md (IST)',
    '_shared/like_escape.ts': 'no topic rule names it',
    '_shared/postgrest_fake_fetch.ts': 'for tests',
    '_shared/pr_count.ts': 'no topic rule names it',
    '_shared/quota_refund.ts': 'no topic rule names it',
    '_shared/row_model_label.ts': 'no topic rule names it',
    '_shared/send_notification.ts': 'no topic rule names it',
    '_shared/telegram.ts': 'its rule is in CLAUDE.md (the bot token)',
    '_shared/testdata/capture_push_copy_literals.ts': 'for tests',
    'admin-dashboard-data/index.ts': 'for the founder, the rules in CLAUDE.md are enough',
    'admin-verify-payment/index.ts': 'for the founder, the rules in CLAUDE.md are enough',
    'admin-wipe-storage/index.ts': 'for the founder, the rules in CLAUDE.md are enough',
    'alert-critical-notify/index.ts': 'for the founder, the rules in CLAUDE.md are enough',
    'compute-admin-metrics-daily/index.ts': 'for the founder, the rules in CLAUDE.md are enough',
    'compute-coach-signals/index.ts': 'no topic rule names it',
    'compute-coach-signals/signals.ts': 'no topic rule names it',
    'founder-digest/index.ts': 'for the founder, the rules in CLAUDE.md are enough',
    're-engagement/index.ts': 'no topic rule names it',
    're-engagement/message.ts': 'no topic rule names it',
    'revenuecat-reconcile/index.ts': 'its rules are in docs/architecture/payment.md',
    'revenuecat-reconcile/logic.ts': 'its rules are in docs/architecture/payment.md',
    'revenuecat-sync/index.ts': 'its rules are in docs/architecture/payment.md',
    'revenuecat-sync/logic.ts': 'its rules are in docs/architecture/payment.md',
    'revenuecat-webhook/index.ts': 'its rules are in docs/architecture/payment.md',
    'revenuecat-webhook/logic.ts': 'its rules are in docs/architecture/payment.md',
    'telegram-admin-bot/index.ts': 'for the founder, the rules in CLAUDE.md are enough',
    'video-render-trigger/index.ts': 'no topic rule names it',
    'video-status/index.ts': 'no topic rule names it',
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
  'lib/features/profile': {
    'photo-timeline.md/providers/profile_provider.dart': 'read for the goal only',
    'photo-timeline.md/providers/goal_forecast_provider.dart': 'read for one sentence; its rule is in goal-targets',
    'captains-log.md/providers/goal_forecast_provider.dart': 'read for one entry; its rule is in goal-targets',
  },
  'lib/features/train': {
    'logs-and-completion.md/providers/preview_plan_provider.dart': 'another `hashCode`',
    'receipt-and-edit.md/repositories/workout_repository.dart': 'another `logExercise`',
    'receipt-and-edit.md/widgets/week_selector.dart': 'a field name',
    'set-logging.md/widgets/exercise_card.dart': 'the text means the card of the active workout',
    'active-session.md/widgets/exercise_card.dart': 'the text means the card of the active workout',
    'active-session.md/repositories/workout_repository.dart': 'another `toString`',
    'swaps-and-pickers.md/screens/train/screen.dart': 'the text means the screen of the active workout',
    'templates-and-custom.md/services/log_exercise_logic.dart': 'named as the origin of a bound',
    'train-screen.md/repositories/workout_repository.dart': 'a read in passing',
    'train-screen.md/services/log_exercise_logic.dart': 'named as what the finisher is not part of',
    'hold-and-phases.md/repositories/workout_repository.dart': 'a read in passing',
    'training-facts.md/services/workout_completion_bookkeeping.dart': 'named as a moment in time',
  },
  'lib/shared/repositories/plan_engine': {
    'models.dart': 'data classes',
    'allocator.md/volume_filter.dart': 'said only to keep every slot',
    'progression.md/sequencing_engine.dart': 'named to define the lead; the rule is in allocator',
  },
  'supabase/functions': {
    '_shared/cron_auth.ts': 'its rule is in CLAUDE.md',
    '_shared/cron_telemetry.ts': 'its rule is in CLAUDE.md',
    '_shared/ist_date.ts': 'its rule is in CLAUDE.md',
    'day-swap.md/_shared/subscription.ts': 'the source of the tier; its rules are in payments',
    'push.md/_shared/subscription.ts': 'the source of the tier; its rules are in payments',
    'media.md/_shared/gemini.ts': 'the name of a model',
    'weekly-report.md/_shared/gemini.ts': 'the name of a model',
    'coach-tools.md/_shared/founder_digest_content.ts': 'a shared name only',
  },
};

/// The folder's CLAUDE.md (its growth is also watched by check_context_artifact_budget.dart).
const _maxChars = 40000;

/// A topic: past this, split it by its code files instead of raising the number.
const _maxTopicChars = 25000;

/// Every Edge Function has these: such a name alone names no file.
const _entryFiles = {'index.ts', 'logic.ts'};

class RuleFolder {
  RuleFolder(this.path, this.code, this.claudeMd, this.topics);

  final String path;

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

final _separator = RegExp(r'^\|[-:| ]+\|$');

/// [text] with one word for each block of code: what looks like a list, a table or a heading in there is none.
String _withoutFences(String text) =>
    text.replaceAll(RegExp(r'^```.*?^```$', multiLine: true, dotAll: true), 'code');

/// The first cell of every table row. The row over a `|---|` line is the head of its table.
List<String> _rowsOf(String text) {
  final lines = text.split('\n');
  return [
    for (var i = 0; i < lines.length; i++)
      if (lines[i].startsWith('| ') && !(i + 1 < lines.length && _separator.hasMatch(lines[i + 1])))
        lines[i].substring(2).split(' | ').first,
  ];
}

/// Where a rule can begin: a row's first cell, a list item, a bold start, a line after an empty one (a paragraph, a
/// heading).
List<String> _placesOf(String prose) {
  final lines = prose.split('\n');
  return [
    ..._rowsOf(prose),
    for (var i = 0; i < lines.length; i++)
      if (!lines[i].startsWith('|') &&
          (RegExp(r'^\s*(?:- |\d+\. |\*\*)').hasMatch(lines[i]) || (i > 0 && lines[i - 1].trim().isEmpty)))
        lines[i],
  ];
}

/// The names in an index row: parted by `;` outside quotes and brackets, without the bracket that may follow a name.
/// `in `x`, `y`` at its end tells which functions the topic is about and names no rule.
List<String> _entriesOf(String row) {
  final entries = <String>[''];
  var quoted = false, depth = 0;
  for (final c in row.split(' | ').skip(1).join(' | ').replaceFirst(RegExp(r' \|$'), '').split('')) {
    if (c == '"') quoted = !quoted;
    if (!quoted) depth += c == '(' ? 1 : (c == ')' ? -1 : 0);
    if (c == ';' && !quoted && depth == 0) {
      entries.add('');
    } else {
      entries.last += c;
    }
  }
  return [
    for (final e in entries.map((e) => e.trim()))
      if (e.isNotEmpty && !e.startsWith('in `'))
        ...switch (e.replaceFirst(RegExp(r'\s*\([^()]*\)$'), '')) {
          final name when name.startsWith('"') && name.endsWith('"') => [name.substring(1, name.length - 1)],
          final names => names.split(' / '),
        },
  ];
}

/// What a moved rule leaves behind when only half of it went: a table without a row or without its head, a heading
/// without a word.
List<String> _hollowPlaces(String name, String text) {
  final out = <String>[];
  final all = _withoutFences(text).split('\n');
  final lines = all.where((l) => l.trim().isNotEmpty).toList();
  int level(String l) => RegExp(r'^#+(?= )').firstMatch(l)?.group(0)!.length ?? 0;
  for (var i = 0; i < lines.length; i++) {
    final next = i + 1 < lines.length ? lines[i + 1] : '';
    final head = i + 2 < lines.length && _separator.hasMatch(lines[i + 2]);
    if (_separator.hasMatch(lines[i]) && (!next.startsWith('|') || head)) out.add('$name has a table without a row: ${lines[i - 1]}');
    if (level(lines[i]) > 1 && (next.isEmpty || (level(next) > 0 && level(next) <= level(lines[i])))) {
      out.add('$name has a heading without a word: ${lines[i]}');
    }
  }
  for (var i = 0; i < all.length; i++) {
    if (!all[i].startsWith('|') || (i > 0 && all[i - 1].startsWith('|'))) continue;
    if (i + 1 == all.length || !_separator.hasMatch(all[i + 1])) out.add('$name has rows without a head: ${all[i]}');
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
    for (final m in RegExp(r'[\w/.-]+\.(?:dart|ts)\b').allMatches(body)) {
      final name = m.group(0)!;
      for (final c in f.code.keys) {
        if (c == name || name == '${f.path}/$c' || (!_entryFiles.contains(name) && c.endsWith('/$name'))) {
          needed[c] = name;
        }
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
    bool indexed(String name) => RegExp('(?<!\\w)${RegExp.escape(name)}(?!\\w)').hasMatch(own);
    final prose = _withoutFences(body);
    for (final cell in _rowsOf(prose)) {
      final names = RegExp(r'`([a-z]+(?:_[a-z]+)+)`').allMatches(cell).map((m) => m.group(1)!).toList();
      for (final n in names.isEmpty ? [cell] : names) {
        if (!indexed(n)) out.add('the index does not name "$n" of $topic');
      }
    }
    final places = _placesOf(prose);
    for (final entry in _entriesOf(own)) {
      if (!places.any((p) => p.contains(entry))) out.add('the index names "$entry", where no rule of $topic begins');
    }
    out.addAll(_hollowPlaces(topic, body));
    var inTests = false;
    for (final line in prose.split('\n')) {
      if (line.startsWith('#')) inTests = line == '## Tests pinning the rules here';
      final rest = line.replaceFirst(RegExp(r'^\s*(?:- |\d+\. )?(?:\(D\) )?'), '');
      // A moved item or paragraph is found by its bold start, its first code name, or its first words. A line under
      // another item belongs to that item, unless it has a bold start of its own.
      final bold = RegExp(r'^\*\*(.+?)(?: \(.*?)?[:.]?\*\*').firstMatch(rest)?.group(1);
      if (inTests || (bold == null && !RegExp(r'^(?:- |\d+\. )').hasMatch(line))) continue;
      final name = bold ??
          RegExp(r'^[^`]*`([^`]+)`').firstMatch(rest)?.group(1) ??
          RegExp(r'^([^:(]+)').firstMatch(rest)?.group(1)?.trim();
      if (name != null && !indexed(name)) out.add('the index does not name "$name" of $topic');
    }
    if (text.length > _maxTopicChars) out.add('$topic has ${text.length} characters');
  });
  out.addAll(_hollowPlaces('CLAUDE.md', f.claudeMd));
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
        // A Deno test stands beside its code; the rules bind the code.
        if (RegExp(r'[._]test\.ts$').hasMatch(rel)) continue;
        if (rel.endsWith('.dart') || rel.endsWith('.ts') || rel.endsWith('.sql')) code[rel] = c.readAsStringSync();
      }
      out[_slash(folder.path)] = RuleFolder(
        _slash(folder.path),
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

const _indexHead = '| File | Rules |\n|---|---|\n';
const _rowHead = '| Concept | Writer | Reader |\n|---|---|---|\n';

RuleFolder _fixture({
  String paths = '  - "a.dart"\n  - "sub/**"\n',
  String body = 'Use `alphaWriter` in `a.dart`.',
  Map<String, String> extraCode = const {},
  String index = '$_indexHead| `.claude/rules/one.md` | alpha |\n',
}) =>
    RuleFolder(
      'lib/x',
      {'a.dart': 'void alphaWriter() {}\n', 'sub/b.dart': 'class BetaReader {}\n', ...extraCode},
      index,
      {'one.md': '---\npaths:\n$paths---\n\n# One: alpha\n\n$body\n'},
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
    test('the file every function has is named by its folder only', () {
      Map<String, String> code(String name) => {'fn/$name': '', 'other/$name': ''};
      final general = {'fn/index.ts': 'why', 'other/index.ts': 'why'};
      expect(problemsOf(_fixture(body: 'See `index.ts`.', extraCode: code('index.ts')), generalOnly: general), isEmpty);
      expect(problemsOf(_fixture(body: 'See `fn/index.ts`.', extraCode: code('index.ts')), generalOnly: general),
          ['one.md names "fn/index.ts" of fn/index.ts, which does not load it']);
    });
    test('a name with a hyphen, and one written from the root of the repository', () {
      const file = 'my-fn/index.ts';
      List<String> of(String body) => problemsOf(_fixture(body: body, extraCode: {file: ''}), generalOnly: {file: 'why'});
      expect(of('See `$file`.'), ['one.md names "$file" of $file, which does not load it']);
      expect(of('See `lib/x/$file:12`.'), ['one.md names "lib/x/$file" of $file, which does not load it']);
      expect(of('See `lib/y/$file` and `fn/index.ts`.'), isEmpty);
      final deep = problemsOf(_fixture(body: 'See `tools/c.dart`.', extraCode: {'deep/tools/c.dart': ''}), generalOnly: {'deep/tools/c.dart': 'why'});
      expect(deep, ['one.md names "tools/c.dart" of deep/tools/c.dart, which does not load it']);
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
      expect(problemsOf(_fixture(index: '$_indexHead| `.claude/rules/one.md` | a |\n| `.claude/rules/two.md` | b |\n')),
          ['CLAUDE.md lists two.md, which does not exist']);
    });
    test('a row that the index does not name', () {
      expect(problemsOf(_fixture(body: '$_rowHead| `some_concept` | writer | reader |')),
          ['the index does not name "some_concept" of one.md']);
      expect(problemsOf(_fixture(body: '$_rowHead| A pitfall | avoid | source |')), hasLength(1));
    });
    test('the head of a table is no row, whatever it says', () {
      const table = '| Function | Model |\n|---|---|\n| `other_concept` | x |\n';
      expect(problemsOf(_fixture(body: table)), ['the index does not name "other_concept" of one.md']);
    });
    test('the last row counts too, without a line end after it', () {
      final f = _fixture();
      f.topics['one.md'] = '${f.topics['one.md']!}\n$_rowHead| `last_concept` | x |';
      expect(problemsOf(f), ['the index does not name "last_concept" of one.md']);
    });
    test('half of a moved table or section', () {
      const head = '| Function | Model |\n|---|---|\n';
      expect(problemsOf(_fixture(body: '$head$head| alpha | x |')), ['one.md has a table without a row: | Function | Model |']);
      expect(problemsOf(_fixture(body: '$head\nText.')), ['one.md has a table without a row: | Function | Model |']);
      expect(problemsOf(_fixture(body: '## Gone\n\n## Here\n\nText.')), ['one.md has a heading without a word: ## Gone']);
      expect(problemsOf(_fixture(body: '## Here\n\n### Deeper\n\nText.')), isEmpty);
      expect(problemsOf(_fixture(body: '## Here\n\n```bash\n## a comment\n## another\n```')), isEmpty);
      expect(problemsOf(_fixture(index: '$_indexHead| `.claude/rules/one.md` | alpha |\n\n## Gone\n')),
          ['CLAUDE.md has a heading without a word: ## Gone']);
    });
    test('a name that stands elsewhere in CLAUDE.md, not in the row of its topic', () {
      const index = '$_indexHead| `.claude/rules/one.md` | alpha |\n\n- `some_concept_test.dart`\n';
      expect(problemsOf(_fixture(body: '$_rowHead| `some_concept` | writer | reader |', index: index)),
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
      expect(problemsOf(_fixture(body: '## Tests pinning the rules here\n\n- `some_test.dart`')), isEmpty);
      expect(problemsOf(_fixture(body: '## Tests pinning the rules here\n\n- `some_test.dart`\n\n### More\n\n- `lost_widget` draws it.')),
          ['the index does not name "lost_widget" of one.md']);
      expect(problemsOf(_fixture(body: '## What the Tests miss\n\n- `lost_widget` draws it.')), hasLength(1));
    });
    test('a numbered item, and one under another item', () {
      expect(problemsOf(_fixture(body: '9. **Lost stage** does it.')), ['the index does not name "Lost stage" of one.md']);
      expect(problemsOf(_fixture(body: '9. `lost_stage` does it.')), ['the index does not name "lost_stage" of one.md']);
      expect(problemsOf(_fixture(body: '   - (D) **Lost rule (OI-1).** Text.')), ['the index does not name "Lost rule" of one.md']);
      expect(problemsOf(_fixture(body: '- alpha:\n   - a part of it')), isEmpty);
      expect(problemsOf(_fixture(body: '```yaml\n- first: 1\n```')), isEmpty);
    });
    test('a name that is only a piece of an indexed one', () {
      const index = '$_indexHead| `.claude/rules/one.md` | alpha; `some_concept_log` |\n';
      const row = '$_rowHead| `some_concept_log` | w | r |';
      expect(problemsOf(_fixture(index: index, body: row)), isEmpty);
      expect(problemsOf(_fixture(index: index, body: '$row\n\n- `some_concept` draws it.')),
          ['the index does not name "some_concept" of one.md']);
    });
    test('a rule that is gone, while the index still names it', () {
      for (final (entry, name) in [
        ('`gone_concept` (OI-1)', '`gone_concept`'),
        ('"A pitfall; in / words"', 'A pitfall; in / words'),
        ('Core rule (its date; more)', 'Core rule'),
      ]) {
        List<String> withBody(String body) => problemsOf(
            _fixture(index: '$_indexHead| `.claude/rules/one.md` | alpha; $entry; in `x`, `y` |\n', body: body));
        expect(withBody('A first line,\nthen $name in passing.'), ['the index names "$name", where no rule of one.md begins']);
        for (final body in [
          '$_rowHead| $name | writer | reader |',
          '- $name: words',
          'Words.\n\n1. $name: words',
          '**$name:** words',
          '## $name\n\nWords.',
          'Words.\n\n$name begins a paragraph.',
        ]) {
          expect(withBody(body), isEmpty, reason: body);
        }
      }
      // Two names in one entry: each has its place.
      const both = '$_indexHead| `.claude/rules/one.md` | alpha; `one_a` / `two_b` |\n';
      expect(problemsOf(_fixture(index: both, body: '- `one_a`: x\n- `two_b`: y')), isEmpty);
      expect(problemsOf(_fixture(index: both, body: '- `one_a`: x')), ['the index names "`two_b`", where no rule of one.md begins']);
    });
    test('rows whose head is gone', () {
      expect(problemsOf(_fixture(body: '| alpha | x |\n| alpha | y |')), ['one.md has rows without a head: | alpha | x |']);
      expect(problemsOf(_fixture(body: '```\n| a |\n```')), isEmpty);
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
      expect(problemsOf(_fixture(index: '$_indexHead| `.claude/rules/one.md` | a |\n${'x' * 40000}')), hasLength(1));
    });
  });
}
