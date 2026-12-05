// test/contracts/custom_food_approve_guard_migration_pin_test.dart
//
// Programme step 4c (OI-588, docs/plans/custom-food-lock.md 2.6): the community
// approval guard is a SECURITY DEFINER function, so its WHOLE text is pinned
// (comment- and whitespace-insensitive), not just the part its author was
// thinking about: a later edit has to change this pin on purpose.
//
// The SQL lives as a DRAFT at test/sql/custom_food_approve_guard_security_definer_draft.sql
// until the founder's go; the apply commit adds supabase/migrations/<N>_custom_food_approve_guard_security_definer.sql,
// DELETES the draft and repoints the rehearsal script, and this test says that
// EXACTLY ONE of the two exists (the `schedule_day_bounds` precedent).
//
// Behaviour is rehearsed by test/sql/custom_food_approve_guard_local.sh (every
// guard term dropped one at a time reddens it); this file is the presence pin.
//
// Mutants (each reddens a test below): a WHERE term dropped or reworded; the
// SECURITY DEFINER or the search_path dropped; the exercise branch changed;
// both the draft and a migration present; neither present; a second
// CREATE OR REPLACE of the function in a later migration.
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
    "fat_per_100g is not null and weight_unit is distinct from 'ml'; "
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

  test('no OTHER migration re-creates the function (a later one would '
      'silently drop the guard)', () {
    final others = Directory('supabase/migrations')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.sql'))
        .where((f) => !f.path.endsWith('_custom_food_approve_guard_security_definer.sql'))
        .where((f) {
      final t = _normalise(f.readAsStringSync());
      return t.contains('function public.auto_approve_community_item') &&
          t.contains('create or replace function') &&
          RegExp('create (or replace )?function (public\\.)?auto_approve_community_item')
              .hasMatch(t);
    }).toList();
    expect(others, isEmpty,
        reason: 'only ${migrations.length} migration of ours may define it; '
            'found ${others.map((f) => f.path).toList()}');
  });
}
