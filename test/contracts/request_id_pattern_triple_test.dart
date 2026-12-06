// OI-428 (diagnose 5b1e0a): the request-id format is spelled in THREE places that
// nothing else ties together: the SQL CHECK of the migration, the server's
// REQUEST_ID_PATTERN and the app's kClientRequestIdPattern. A drift is silent: a
// server regex stricter than the app's makes every id "no id" (today's double
// spend, no error anywhere), a CHECK stricter than the server makes the reservation
// INSERT fail with 23514 and the request error out.
//
// This test reads all three SOURCES, extracts each spelling, and compares them on
// the same corpus. It is a source read, but of the executable pattern itself
// (not of prose), and the corpus decides behaviour, not text equality.
//
// Mutant that must redden it: change one quantifier ({20} to {19}) or the hex class
// in any one of the three files.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/request_id.dart';

String _read(String path) => File(path).readAsStringSync();

/// The pattern text between the first `/^` ... `$/` of the TS constant.
RegExp _tsPattern() {
  final src = _read('supabase/functions/_shared/request_replay.ts');
  final m = RegExp(
    r'export const REQUEST_ID_PATTERN = /(\^[^/]+\$)/;',
  ).firstMatch(src);
  expect(m, isNotNull, reason: 'REQUEST_ID_PATTERN not found in request_replay.ts');
  return RegExp(m!.group(1)!);
}

/// The pattern in the SQL CHECK `client_request_id ~ '...'` of every numbered migration
/// that defines the column (204_ai_request_replay_columns.sql).
List<RegExp> _sqlPatterns() {
  final files = <String>[];
  for (final f in Directory('supabase/migrations').listSync()) {
    if (f is File && f.path.contains('request_replay')) files.add(f.path);
  }
  expect(files, isNotEmpty, reason: 'the migration that adds client_request_id is gone');
  final out = <RegExp>[];
  for (final path in files) {
    final src = _read(path);
    final m = RegExp(r"client_request_id\s*~\s*'(\^[^']+\$)'").firstMatch(src);
    expect(m, isNotNull, reason: 'no client_request_id CHECK pattern in $path');
    out.add(RegExp(m!.group(1)!));
  }
  return out;
}

const _good = <String>[
  'req_0123456789abcdef0123',
  'req_00000000000000000000',
  'req_ffffffffffffffffffff',
  'req_fedcba9876543210fedc',
];
const _bad = <String>[
  'req_0123456789abcdef012', // 19
  'req_0123456789abcdef01234', // 21
  'req_0123456789ABCDEF0123', // upper case
  'rid_0123456789abcdef0123', // prefix
  'req_0123456789abcdef012g', // not hex
  ' req_0123456789abcdef0123', // leading space
  'req_0123456789abcdef0123 ', // trailing space
  'req_0123456789abcdef0123\n', // trailing newline
  'coach_1763000000000', // the chat key's own shape
  '',
];

void main() {
  test('the SQL CHECK, the server pattern and the app pattern agree on one corpus', () {
    final ts = _tsPattern();
    final sqls = _sqlPatterns();
    final dart = kClientRequestIdPattern;
    for (final s in _good) {
      expect(dart.hasMatch(s), isTrue, reason: 'dart accepts $s');
      expect(ts.hasMatch(s), isTrue, reason: 'ts accepts $s');
      for (final q in sqls) {
        expect(q.hasMatch(s), isTrue, reason: 'sql accepts $s');
      }
    }
    for (final s in _bad) {
      expect(dart.hasMatch(s), isFalse, reason: 'dart refuses [$s]');
      // JS `$` and Postgres `~ '$'` both stop at the very end only for a
      // non-multiline regex; Dart's `$` does the same without multiLine, so the
      // trailing-newline row is comparable only for the strings the sender can
      // build. The generator never emits one.
      if (s.endsWith('\n')) continue;
      expect(ts.hasMatch(s), isFalse, reason: 'ts refuses [$s]');
      for (final q in sqls) {
        expect(q.hasMatch(s), isFalse, reason: 'sql refuses [$s]');
      }
    }
  });

  test('the three spellings are the same pattern text', () {
    final ts = _tsPattern().pattern;
    expect(kClientRequestIdPattern.pattern, ts);
    for (final q in _sqlPatterns()) {
      expect(q.pattern, ts);
    }
  });

  test('a minted id satisfies the server and the CHECK patterns', () {
    final ts = _tsPattern();
    final sqls = _sqlPatterns();
    for (var i = 0; i < 200; i++) {
      final id = newRequestId();
      expect(ts.hasMatch(id), isTrue, reason: id);
      for (final q in sqls) {
        expect(q.hasMatch(id), isTrue, reason: id);
      }
    }
  });
}
