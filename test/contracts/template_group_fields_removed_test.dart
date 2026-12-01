// Landing 2b (coach/app one rule): a template is ONE day everywhere. The
// "group" a coach split once carried lived in five Hive-local fields that
// only `WorkoutRepository.createTemplate` wrote and that the next template
// restore dropped; the coach's `scheduleTemplate` read them as if they were
// durable. They are gone, and so is every promise of a fan-out in the two
// tools' text.
//
// PRESENCE ONLY. The behaviour (each date names its own template, before and
// after a restore) is `coach_template_one_rule_behavioral_test.dart`.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _fields = [
  'group_id',
  'group_day_index',
  'group_total_days',
  'group_name',
  'day_name',
  'template_group_id',
];

// B-pass seat B finding 4c: the camelCase spellings a re-entry would most
// likely use (a tool arg or a Dart field), matched as whole words so the
// superset pairer's `groupIdx` is not a hit. `dayName` is not listed: it is
// the create tool's own day-name argument.
final _camel = RegExp(r'\b(groupId|groupDayIndex|groupTotalDays|groupName)\b');

Iterable<File> _sources(String root, String ext) => Directory(root)
    .listSync(recursive: true)
    .whereType<File>()
    .where((f) => f.path.endsWith(ext));

void main() {
  test('no group field is written or read under lib/', () {
    final hits = <String>[];
    for (final f in _sources('lib', '.dart')) {
      final src = f.readAsStringSync();
      for (final field in _fields) {
        if (src.contains(field)) hits.add('${f.path}: $field');
      }
      for (final m in _camel.allMatches(src)) {
        hits.add('${f.path}: ${m.group(0)}');
      }
    }
    expect(hits, isEmpty);
  });

  test('no group field is read by an Edge Function', () {
    final hits = <String>[];
    for (final f in _sources('supabase/functions', '.ts')) {
      // This repo's tests may name the fields to assert their absence.
      if (f.path.endsWith('_test.ts') || f.path.endsWith('.test.ts')) continue;
      final src = f.readAsStringSync();
      for (final field in _fields) {
        if (src.contains(field)) hits.add('${f.path}: $field');
      }
      for (final m in _camel.allMatches(src)) {
        hits.add('${f.path}: ${m.group(0)}');
      }
    }
    expect(hits, isEmpty);
  });

  test('the camelCase pattern matches a whole word and not groupIdx', () {
    expect(_camel.hasMatch("args.groupId"), isTrue);
    expect(_camel.hasMatch("int groupIdx = 0;"), isFalse);
  });

  test('the walk really reads the files it is meant to guard', () {
    // A sweep that finds nothing is only worth something if it would find
    // the thing: the same walk must see a string that IS there.
    expect(
      _sources('lib', '.dart').where(
          (f) => f.readAsStringSync().contains('scheduleTemplatePairsOf(')),
      isNotEmpty,
    );
    expect(
      _sources('supabase/functions', '.ts')
          .where((f) => f.readAsStringSync().contains('scheduleTemplateTool')),
      isNotEmpty,
    );
  });

  test('neither template tool says "group" any more', () {
    for (final name in ['scheduleTemplate.ts', 'createCustomTemplate.ts']) {
      final src = File('supabase/functions/_shared/tools/plan/$name')
          .readAsStringSync();
      expect(RegExp('group', caseSensitive: false).hasMatch(src), isFalse,
          reason: '$name still speaks of a template group');
    }
  });

  test('scheduleTemplate keeps the sentence the write-claim rule rewrites', () {
    // `write_claim_prompt.ts` replaces this exact sentence
    // (TEMPLATE_OLD_EXAMPLE); without it the rewrite silently does nothing.
    final tool = File('supabase/functions/_shared/tools/plan/scheduleTemplate.ts')
        .readAsStringSync();
    final rule =
        File('supabase/functions/_shared/write_claim_prompt.ts').readAsStringSync();
    const sentence = "'Saved! Want me to schedule it for Mon/Wed/Fri?'";
    expect(rule.contains(sentence), isTrue);
    expect(tool.contains(sentence), isTrue);
  });
}
