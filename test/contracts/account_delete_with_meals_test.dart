// OI-752 (docs/plans/delete-account-with-meals.md): an account that holds meals can be deleted.
//
// PRESENCE only. That the sign-in service can delete a user with a row in every table, and that the two triggers still
// work for the user themself, is proven on a real database by scripts/ci/delete_account_check.py (CI job "Supabase
// Integration Tests"). This file says what the check stands on: the newest text of the two functions, and no draft left
// behind that would undo a later one in CI.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _draft = 'supabase/local/drafts/account_delete_with_meals.sql';

List<File> _files(String dir, RegExp name) => !Directory(dir).existsSync()
    ? const []
    : (Directory(dir).listSync().whereType<File>().where((f) => name.hasMatch(f.path)).toList()
      ..sort((a, b) => a.path.compareTo(b.path)));

String _code(File f) => f
    .readAsStringSync()
    .replaceAll('\r\n', '\n')
    .split('\n')
    .where((l) => !l.trimLeft().startsWith('--'))
    .join('\n');

/// The body the database ends up with: the last file that creates [function], migrations first, then the drafts CI adds.
String newestBody(String function) {
  final head = RegExp('CREATE (OR REPLACE )?FUNCTION public\\.$function\\(');
  final files = [
    ..._files('supabase/migrations', RegExp(r'[\\/]\d{3}[a-z]?_\w+\.sql$')),
    ..._files('supabase/local/drafts', RegExp(r'\.sql$')),
  ].where((f) => head.hasMatch(_code(f))).toList();
  expect(files, isNotEmpty, reason: 'no file creates public.$function()');
  final sql = _code(files.last);
  final start = sql.lastIndexOf(head);
  return sql.substring(start, sql.indexOf(r'$$;', start));
}

void main() {
  const guard = "  IF current_user = 'supabase_auth_admin' THEN\n    RETURN NULL;\n  END IF;\n";

  for (final function in const ['nutrition_log_items_rev_trg', 'nutrition_logs_tombstone_trg']) {
    test('$function steps aside for the sign-in service before it touches a table', () {
      final body = newestBody(function);
      expect(body, contains('SECURITY INVOKER'));
      final at = body.indexOf(guard);
      expect(at, isNonNegative);
      expect(at, lessThan(body.indexOf('public.', body.indexOf('BEGIN'))));
    });
  }

  test('the draft is gone once a migration holds it', () {
    final applied = _files('supabase/migrations', RegExp(r'[\\/]\d{3}[a-z]?_account_delete_with_meals\.sql$'));
    expect(applied.length + (File(_draft).existsSync() ? 1 : 0), 1);
  });
}
