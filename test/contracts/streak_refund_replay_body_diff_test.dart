// OI-674 refund replay: the migration that REPLACES `_settle_streak_freezes_at`
// restates the whole 300-line body of migration 207 (an applied migration is
// immutable). This pins that the new body is 207's body plus the refund
// changes and NOTHING else: every line 207 has is still there, in order, except
// the three payout lines that moved one level deeper, and every added line sits
// in one of three named places. A silent edit elsewhere in the body fails here.
//
// This file does NOT check what the lines inside the replay block do (a changed
// line there passes here): that is test/sql/streak_settle_local.sh (cases R1..).
// Run: flutter test test/contracts/streak_refund_replay_body_diff_test.dart
library;

import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

const _open = 'CREATE OR REPLACE FUNCTION public._settle_streak_freezes_at(';
const _close = r'$fn$;';

List<String> _body(String sql) {
  final i = sql.indexOf(_open);
  expect(i, isNonNegative);
  expect(sql.indexOf(_open, i + 1), -1, reason: 'one definition per file');
  final j = sql.indexOf(_close, i);
  expect(j, greaterThan(i));
  return sql.substring(i, j + _close.length).split('\n');
}

String _replayFile() {
  final applied = Directory('supabase/migrations')
      .listSync()
      .whereType<File>()
      .where((f) => RegExp(r'[/\\]\d{3}[a-z]?_streak_settle_refund_replay\.sql$')
          .hasMatch(f.path))
      .toList();
  expect(applied.length, lessThanOrEqualTo(1));
  return applied.isNotEmpty
      ? applied.single.readAsStringSync()
      : File('test/sql/streak_refund_replay_draft.sql').readAsStringSync();
}

/// Longest common subsequence: which lines of [a] and of [b] are unmatched.
({List<int> onlyA, List<int> onlyB}) _diff(List<String> a, List<String> b) {
  final n = a.length, m = b.length;
  final t = List.generate(n + 1, (_) => List<int>.filled(m + 1, 0));
  for (var i = n - 1; i >= 0; i--) {
    for (var j = m - 1; j >= 0; j--) {
      t[i][j] = a[i] == b[j] ? t[i + 1][j + 1] + 1 : max(t[i + 1][j], t[i][j + 1]);
    }
  }
  final onlyA = <int>[], onlyB = <int>[];
  var i = 0, j = 0;
  while (i < n && j < m) {
    if (a[i] == b[j]) {
      i++;
      j++;
    } else if (t[i + 1][j] >= t[i][j + 1]) {
      onlyA.add(i++);
    } else {
      onlyB.add(j++);
    }
  }
  while (i < n) {
    onlyA.add(i++);
  }
  while (j < m) {
    onlyB.add(j++);
  }
  return (onlyA: onlyA, onlyB: onlyB);
}

void main() {
  late List<String> old;
  late List<String> now;
  late ({List<int> onlyA, List<int> onlyB}) d;
  setUpAll(() {
    old = _body(
        File('supabase/migrations/207_streak_settle.sql').readAsStringSync());
    now = _body(_replayFile());
    d = _diff(old, now);
  });

  test('no migration redefines the function under a file name the tests do not read', () {
    final definers = Directory('supabase/migrations')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.sql') && f.readAsStringSync().contains(_open))
        .map((f) => f.uri.pathSegments.last)
        .toList();
    final known = RegExp(r'^\d{3}[a-z]?_streak_settle(_refund_replay)?\.sql$');
    expect(definers.where((n) => !known.hasMatch(n)), isEmpty,
        reason: 'a new definition of the inner function: read it here and in the harness (RSQL)');
  });

  test('every line of migration 207 survives, except the three payout lines', () {
    expect([for (final i in d.onlyA) old[i]], [
      '      v_avail := v_avail + 1;',
      "      v_used := v_used || ('refund:' || v_entry);",
      '      v_refunded := v_refunded || v_entry;',
    ]);
    // ... and they are still there, one level deeper, behind the replay.
    final at = now.indexOf('      IF NOT v_blocked THEN');
    expect(at, isNonNegative);
    expect(now.sublist(at + 1, at + 5), [
      '        v_avail := v_avail + 1;',
      "        v_used := v_used || ('refund:' || v_entry);",
      '        v_refunded := v_refunded || v_entry;',
      '      END IF;',
    ]);
  });

  test('every added line is in the declarations, the age bound or the replay', () {
    int line(String s) {
      final i = now.indexOf(s);
      expect(i, isNonNegative, reason: s);
      expect(now.indexOf(s, i + 1), -1, reason: 'unique: $s');
      return i;
    }

    final decl0 = line('  v_week jsonb;');
    final declN = line('  v_xtxt text;');
    final age0 = line("    CONTINUE WHEN ('refund:' || v_entry) = ANY (v_used);") + 1;
    final ageN = line('    CONTINUE WHEN v_d < v_monday - 7;');
    final replay0 = line('    IF v_owed AND v_avail < v_cap THEN') + 1;
    final replayN = line('      IF NOT v_blocked THEN') + 4;

    bool allowed(int i) =>
        (i >= decl0 && i <= declN) ||
        (i >= age0 && i <= ageN) ||
        (i >= replay0 && i <= replayN);
    final stray = [
      for (final i in d.onlyB)
        if (!allowed(i)) '${i + 1}: ${now[i]}',
    ];
    expect(stray, isEmpty, reason: 'a line changed outside the refund step');
    expect(declN - decl0 + 1, 4);
    expect(ageN - age0 + 1, 3);
  });

  test('the security mode, the search path and the signature are restated', () {
    final head = now.take(14).join('\n');
    expect(head, contains('SECURITY DEFINER'));
    expect(head, contains("SET search_path = ''"));
    expect(now.take(14).toList(), old.take(14).toList(),
        reason: 'the signature and the header lines are 207\'s');
  });
}
