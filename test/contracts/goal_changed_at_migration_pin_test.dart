// AS6d-2: the column holds an instant and is empty until the app sends one. The
// SQL is read from the draft before the live apply and from the numbered
// migration after it (supabase/local/drafts/README.md).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/services/goal_change_stamp.dart';

void main() {
  final files = [
    for (final dir in ['supabase/local/drafts', 'supabase/migrations'])
      for (final f in Directory(dir).listSync().whereType<File>())
        if (RegExp(r'(^|/)(\d{3}_)?user_profile_goal_changed_at\.sql$')
            .hasMatch(f.path.replaceAll(r'\', '/')))
          f,
  ];

  test('one file: the draft or the migration, never both', () {
    expect(files, hasLength(1), reason: '$files');
  });

  test('one column, with a zone, empty by default, behind a lock timeout', () {
    final sql = files.single
        .readAsStringSync()
        .replaceAll(RegExp(r'--[^\n]*'), '')
        .replaceAll(RegExp(r'\s+'), ' ');
    expect(
        sql,
        contains("SET lock_timeout = '5s'; ALTER TABLE public.user_profile "
            'ADD COLUMN IF NOT EXISTS $kGoalChangedAtKey timestamptz; '
            'RESET lock_timeout;'));
    expect('ALTER TABLE'.allMatches(sql), hasLength(1));
  });
}
