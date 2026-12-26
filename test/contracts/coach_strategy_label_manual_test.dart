// OI-651 (docs/plans/coach-one-rule-batch5.md, PR 3b; root CLAUDE.md rule 25):
// the coach names the diet strategy by the app's own label. The manual's
// bullet (supabase/functions/_shared/captain_manual.ts, "What the app sends")
// lists the labels; they must be `DietStrategy.values[*].label`, in order,
// and the proxy's size log line must carry the strategy word exactly once.
// The app half (the snapshot carries that label for each stored strategy) is
// in diet_strategy_targets_writer_to_reader_test.dart.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/constants/diet_strategies.dart';

String _stripTsComments(String src) => src
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
    .split('\n')
    .where((l) => !l.trimLeft().startsWith('//'))
    .join('\n');

int _count(String hay, String needle) => hay.split(needle).length - 1;

void main() {
  final manual = _stripTsComments(
      File('supabase/functions/_shared/captain_manual.ts').readAsStringSync());
  final proxy = _stripTsComments(
      File('supabase/functions/ai-proxy/index.ts').readAsStringSync());

  String bullet() {
    final lines = manual
        .split('\n')
        .where((l) => l.contains('snapshot.profile.diet_strategy_label'))
        .toList();
    expect(lines, hasLength(1), reason: 'one bullet names the label');
    return lines.single;
  }

  test('the bullet lists exactly the app labels, in the enum order', () {
    final m = RegExp(r'as the app shows it: (.+?) \(snapshot\.profile\.diet_strategy is')
        .firstMatch(bullet());
    expect(m, isNotNull, reason: 'the enumeration is where the test reads it');
    final listed = m!
        .group(1)!
        .split(RegExp(r', | or '))
        .map((s) => s.trim())
        .toList();
    expect(listed, [for (final s in DietStrategy.values) s.label]);
  });

  test('the bullet names the key path and the default the app sends', () {
    final b = bullet();
    expect(b, contains('snapshot.profile.diet_strategy is the same value as a key'));
    expect(b, contains('a snapshot without the key = ${kDefaultDietStrategy.label})'));
    expect(b, contains('names the plan, not the strategy'));
    expect(b, contains('Where there is no snapshot at all (a report)'));
    expect(
        b,
        contains('${DietStrategy.lowCarb.label} is not '
            '${DietStrategy.keto.label}'));
    expect(b, contains('Name the strategy only with this label'));
  });

  test('the proxy logs the strategy word once, inside the size line', () {
    const call = r'snapshot_strategy=${snapshotStrategyLogValue(snapshot_json)}';
    expect(_count(proxy, call), 1);
    expect(_count(proxy, 'snapshotStrategyLogValue('), 1,
        reason: 'the only call');
    final line = proxy.split('\n').singleWhere((l) => l.contains(call));
    // B-pass finding 4: the call sits in the size line's OWN template
    // literal: one console.log, no backtick between its start and the call,
    // and the literal closes right after it.
    expect(
        RegExp(r'^\s*console\.log\(`\[ai-proxy\] system_prompt_size=[^`]*'
                r'snapshot_strategy=\$\{snapshotStrategyLogValue\(snapshot_json\)\}`\);\s*$')
            .hasMatch(line),
        isTrue,
        reason: line);
    expect(
        proxy,
        contains(
            'import { snapshotStrategyLogValue } from "../_shared/diet_strategies.ts";'));
  });
}
