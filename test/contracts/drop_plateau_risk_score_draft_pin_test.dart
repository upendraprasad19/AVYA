// test/contracts/drop_plateau_risk_score_draft_pin_test.dart
//
// OI-606 (founder go 2026-12-19, plan docs/plans/oi606-drop-plateau-risk-score.md): the migration that drops
// coach_memory.plateau_risk_score and the third output column of compute_coach_signals_for_user was reviewed as a
// DRAFT and applied 2026-12-19 as migration 215. Its behaviour (values unchanged for every fixture user, the guards, the exact ACL, the rollback, ten
// mutants) is proven in a local database by test/sql/drop_plateau_risk_score_local.sh. This file is the PRESENCE pin:
// the function body is migration 197's byte for byte except the two `return query` lines, 197's body is the one the
// draft's md5 guard names, and the statements that make it safe are present.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

// Applied 2026-12-19 as migration 215 (copied byte for byte from the reviewed draft, which is deleted).
const _draft = 'supabase/migrations/215_drop_plateau_risk_score.sql';
const _m197 = 'supabase/migrations/197_coach_signals_no_plateau.sql';
const _liveMd5 = '5a4599c625fbd8d7d7be6354d38404af';

String _body(String sql) {
  final m = RegExp(r'\$function\$(.*?)\$function\$', dotAll: true).allMatches(sql).toList();
  if (m.length != 1) throw StateError('expected one function body, found ${m.length}');
  return m.single.group(1)!;
}

void main() {
  final text = File(_draft).readAsStringSync();
  final body197 = _body(File(_m197).readAsStringSync());

  test('the change is ONE applied migration: the draft is gone and no other file carries it', () {
    expect(File('test/sql/drop_plateau_risk_score_draft.sql').existsSync(), isFalse);
    final holders = [
      for (final f in Directory('supabase/migrations').listSync().whereType<File>())
        if (f.path.endsWith('.sql') &&
            !f.path.endsWith('all_migrations_combined.sql') &&
            f.readAsStringSync().contains('drop_plateau_risk_score'))
          f.path.split('/').last,
    ];
    expect(holders, ['215_drop_plateau_risk_score.sql']);
    final ledger = (jsonDecode(File('backups/applied_migrations.json').readAsStringSync()) as List)
        .cast<Map<String, dynamic>>()
        .where((e) => e['migration'] == '215')
        .toList();
    expect(ledger, hasLength(1));
    expect(ledger.single['slug'], 'drop_plateau_risk_score');
    // the applied file is the draft byte for byte, so it keeps the draft's header line
    expect(text.contains('-- DRAFT:'), isTrue);
  });

  test("197's body is the live body the md5 guard names", () {
    expect(md5.convert(utf8.encode(body197)).toString(), _liveMd5);
    expect(text, contains("IS DISTINCT FROM '$_liveMd5' THEN"));
  });

  test("the new body is 197's with only the two return lines changed", () {
    final expected = body197
        .replaceFirst('    return query select 0::real, null::real, 0::real;', '    return query select 0::real, 0::real;')
        .replaceFirst('  return query select v_dropout, null::real, v_upgrade;', '  return query select v_dropout, v_upgrade;');
    expect(expected, isNot(body197), reason: 'both return lines must be found in 197');
    expect(_body(text), expected);
    expect(_body(text).contains('null::real'), isFalse);
  });

  test('the statements that make it safe are present, in order', () {
    final order = [
      "SET LOCAL lock_timeout = '5s';",
      'LOCK TABLE public.coach_memory IN ACCESS EXCLUSIVE MODE;',
      'IF EXISTS (SELECT 1 FROM public.coach_memory WHERE plateau_risk_score IS NOT NULL) THEN',
      'DROP FUNCTION public.compute_coach_signals_for_user(uuid);',
      ' returns table(dropout_risk_score real, pro_upgrade_probability real)',
      ' security definer',
      " set search_path to 'public'",
      'REVOKE ALL ON FUNCTION public.compute_coach_signals_for_user(uuid) FROM PUBLIC;',
      'REVOKE ALL ON FUNCTION public.compute_coach_signals_for_user(uuid) FROM anon;',
      'REVOKE ALL ON FUNCTION public.compute_coach_signals_for_user(uuid) FROM authenticated;',
      'GRANT EXECUTE ON FUNCTION public.compute_coach_signals_for_user(uuid) TO service_role;',
      'ALTER TABLE public.coach_memory DROP COLUMN plateau_risk_score;',
      "IS DISTINCT FROM '{postgres=X/postgres,service_role=X/postgres}' THEN",
    ];
    var at = -1;
    for (final s in order) {
      final i = text.indexOf(s, at + 1);
      expect(i, greaterThan(at), reason: 'missing or out of order: $s');
      at = i;
    }
  });

  test('the four header tags are present', () {
    for (final tag in ['-- Intent: ', '-- Destructive?: yes', '-- Rollback strategy: inline', '-- Linked diagnose-doc: ']) {
      expect(text.contains(tag), isTrue, reason: tag);
    }
  });
}
