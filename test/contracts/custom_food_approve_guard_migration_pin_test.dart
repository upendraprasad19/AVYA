// test/contracts/custom_food_approve_guard_migration_pin_test.dart
//
// Programme step 4c (OI-588, docs/plans/custom-food-lock.md 2.6): the community
// approval guard is a SECURITY DEFINER function, so its WHOLE text is pinned
// (comment- and whitespace-insensitive), not just the part its author was
// thinking about: a later edit has to change this pin on purpose.
//
// The SQL was a DRAFT at test/sql/custom_food_approve_guard_security_definer_draft.sql until
// the founder's go; the apply commit (2026-12-05) added
// supabase/migrations/201_custom_food_approve_guard_security_definer.sql, DELETED the draft and
// repointed the rehearsal script. This test still says that EXACTLY ONE of the two exists, so a
// resurrected draft fails it (the `schedule_day_bounds` precedent).
//
// Behaviour is rehearsed by test/sql/custom_food_approve_guard_local.sh (every
// guard term dropped one at a time reddens it); this file is the presence pin.
//
// Mutants (each reddens a test below): a WHERE term dropped or reworded; the
// SECURITY DEFINER or the search_path dropped; the exercise branch changed;
// both the draft and a migration present; neither present; ANY statement naming the
// function in a later migration (a second CREATE OR REPLACE, a DROP FUNCTION and a bare
// CREATE FUNCTION, an ALTER, a GRANT or a REVOKE: bug class 2.36).
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _draft = 'test/sql/custom_food_approve_guard_security_definer_draft.sql';

/// The whole expected function, lower-cased, comments stripped, whitespace
/// collapsed to single spaces.
const _expected = 'create or replace function public.auto_approve_community_item() '
    'returns trigger language plpgsql security definer set search_path to '
    "'public' as \$function\$ declare approve_count int; v_item_type text; "
    'v_item_id uuid; begin v_item_type := new.item_type; v_item_id := new.item_id; '
    "if new.vote = 'approve' then select count(*) into approve_count from "
    'community_reviews where item_type = v_item_type and item_id = v_item_id and '
    "vote = 'approve'; if approve_count >= 10 then if v_item_type = 'food' then "
    'update user_custom_foods set approved = true where id = v_item_id and '
    'approved is not true and submitted_to_db = true and calories_per_100g is not '
    'null and protein_per_100g is not null and carbs_per_100g is not null and '
    'fat_per_100g is not null; '
    "elsif v_item_type = 'exercise' then update user_custom_exercises set "
    'approved_for_library = true where id = v_item_id and approved_for_library = '
    'false; end if; end if; end if; return new; end; \$function\$;';

String _normalise(String sql) {
  final noComments = sql
      .split('\n')
      .where((l) => !l.trimLeft().startsWith('--'))
      .join('\n');
  return noComments.replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();
}

List<File> _migrations() {
  final dir = Directory('supabase/migrations');
  return dir
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('_custom_food_approve_guard_security_definer.sql'))
      .toList();
}

void main() {
  final draft = File(_draft);
  final migrations = _migrations();

  test('exactly ONE of the draft and the migration exists', () {
    final count = (draft.existsSync() ? 1 : 0) + migrations.length;
    expect(count, 1,
        reason: 'the apply commit deletes the draft; before the apply there is '
            'no migration file (Gate 14 and the ledger would fail)');
  });

  test('the whole function text is pinned', () {
    final f = draft.existsSync() ? draft : migrations.single;
    expect(_normalise(f.readAsStringSync()), _expected,
        reason: 'the guard text changed: re-pin on purpose (M: a term dropped; an appended GRANT or statement fails too: every other line of the file is a comment)');
    expect(
        RegExp('create or replace function public\\.auto_approve_community_item')
            .allMatches(_normalise(f.readAsStringSync()))
            .length,
        1,
        reason: 'one function statement; the rollback block is comments');
  });

  test('the four header tags are present', () {
    final f = draft.existsSync() ? draft : migrations.single;
    final text = f.readAsStringSync();
    for (final tag in const [
      'Intent:',
      'Destructive?:',
      'Rollback strategy:',
      'Linked diagnose-doc:'
    ]) {
      expect(text.contains('-- $tag'), isTrue, reason: 'header tag $tag');
    }
  });

  test('no OTHER migration names the function in a statement (a later one '
      'would silently drop or reset the guard)', () {
    // The four migrations that named it BEFORE ours (REVOKE and hardening only; none
    // defines its body). Any other file that names it, in any statement, is a decision
    // that must re-pin this test on purpose: `DROP FUNCTION` + a bare `CREATE FUNCTION`
    // resets the ACL and the body without ever saying `create or replace`.
    const earlier = {
      '053_security_definer_hardening.sql',
      '090_revoke_anon_security_definer_execute.sql',
      '091_security_definer_revoke_from_public.sql',
      '092_community_reviews_select_own_only.sql',
    };
    final others = Directory('supabase/migrations')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.sql'))
        .where((f) => !f.path.endsWith('_custom_food_approve_guard_security_definer.sql'))
        .where((f) => !earlier.contains(f.path.replaceAll(r'\', '/').split('/').last))
        .where((f) => _normalise(f.readAsStringSync()).contains('auto_approve_community_item'))
        .toList();
    expect(others, isEmpty,
        reason: 'only ${migrations.length} migration of ours may define it; '
            'found ${others.map((f) => f.path).toList()}');
  });
}
