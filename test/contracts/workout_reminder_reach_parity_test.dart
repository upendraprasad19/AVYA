// First month 2c (docs/plans/2026-12-29-first-month-2c-quarter-hours.md): the app's "will a reminder reach this
// person, and when" answers what the database's own rule answers (CLAUDE.md rule 25).
//
// The fixture is written from the real `workout_reminder_open` by test/sql/workout_reminder_reach_fixture.sh (local
// docker) and holds the hash of the function text it asked, so a change of the rule reddens this test until the
// fixture is written again.

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/services/workout_reminder_reach.dart';

final _fixture = jsonDecode(
        File('supabase/functions/_shared/testdata/workout_reminder_reach_fixture.json').readAsStringSync())
    as Map<String, dynamic>;

const _opens = 'CREATE OR REPLACE FUNCTION public.workout_reminder_open(';

/// The function text of the newest file that creates it, as the script cuts it out: a numbered migration, or the draft
/// of one not applied yet.
String _rule() {
  String? cut(File f) {
    final lines = f.readAsStringSync().replaceAll('\r\n', '\n').split('\n');
    final from = lines.indexWhere((l) => l.startsWith(_opens));
    if (from < 0) return null;
    return '${lines.sublist(from, lines.indexOf(r'$function$;', from) + 1).join('\n')}\n';
  }

  List<File> files(String dir) => Directory(dir).listSync().whereType<File>().where((f) => f.path.endsWith('.sql')).toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  final numbered = files('supabase/migrations').where((f) => RegExp(r'[\\/]\d{3}[a-z]?_[^\\/]*$').hasMatch(f.path));
  final all = [...numbered, ...files('supabase/local/drafts')];
  final texts = [for (final f in all) ?cut(f)];
  expect(texts.length, greaterThanOrEqualTo(2));
  // A later file that changes the function in another form would go unseen.
  final changes = RegExp(r'(create|drop|alter)\s[^;(]*\bworkout_reminder_open\b', caseSensitive: false);
  for (final f in all.skip(all.lastIndexWhere((f) => cut(f) != null) + 1)) {
    expect(changes.hasMatch(f.readAsStringSync()), isFalse, reason: '${f.path}: write it as "$_opens"');
  }
  return texts.last;
}

void main() {
  test('every case: the same minute and the same kind', () {
    final cases = (_fixture['cases'] as List).cast<Map<String, dynamic>>();
    final kinds = <String?, int>{};
    for (final c in cases) {
      final got = workoutReminderOf(usual: c['usual'], wake: c['wake'], morningOn: c['morning_on'] as bool);
      expect((got?.minute, got?.kind.name), (c['minute'], c['kind']), reason: jsonEncode(c));
      kinds.update(c['kind'] as String?, (n) => n + 1, ifAbsent: () => 1);
    }
    expect(cases, hasLength(682));
    for (final kind in [null, 'early', 'morning']) {
      expect(kinds[kind], greaterThan(100), reason: '$kind');
    }
  });

  test('the fixture was written from the rule as it stands', () {
    expect(sha256.convert(utf8.encode(_rule())).toString(), _fixture['rule_sha256'],
        reason: 'run UPDATE=1 sh test/sql/workout_reminder_reach_fixture.sh, then make the app agree');
  });
}
