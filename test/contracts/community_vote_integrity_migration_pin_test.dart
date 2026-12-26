// OI-624 (diagnose 02f70d, migration 203): pins of the APPLIED vote-integrity migration.
//
// The behaviour is test/sql/community_vote_integrity_local.sh (115 checks in a local
// supabase/postgres container, run against this very file). These pins answer different
// questions the harness cannot:
//   1. the applied EXECUTABLE text is still the text that was reviewed and rehearsed (whole
//      file, comment- and whitespace-insensitive: the hash does NOT cover the commented
//      rollback block; that block is pinned line by line on the RAW text below, and the
//      file as a whole is held by the ledger hash, Gate 39),
//   2. the exact statements that carry the races (`FOR KEY SHARE`) and the privilege
//      changes are still there,
//   3. exactly ONE of the draft and the numbered file exists,
//   4. no migration NEWER than 203 gives a client back the privileges 203 took away
//      (UPDATE on community_reviews, DELETE on public.users), creates a policy that lets a
//      client UPDATE or DELETE a vote, or touches the item_type CHECK that the trigger's
//      unknown-type branch relies on: the policy "Users can update own review" and
//      `users_delete_own` stay on the tables and are inert only while those privileges are
//      revoked,
//   5. nothing in `lib/` writes `community_reviews` except `.insert(`.
//
// The scanners read LITERAL SQL text. Dynamic SQL built at run time (`EXECUTE format(...)`, a
// concatenated keyword) and a `--` inside a string literal are not understood: they are the limit
// of a text tripwire, and the live has_table_privilege readback after any later migration is the
// real alarm.
//
// Source pins prove PRESENCE only. The mutation proof of each pin is in the diagnose-doc.
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

const _migrationPath = 'supabase/migrations/203_community_vote_integrity.sql';
const _draftPath = 'test/sql/community_vote_integrity_draft.sql';

/// sha256 of [normalizeSql] over the applied file (migration 203, 2026-12-06). A deliberate
/// change to the applied text is impossible (the ledger hash, Gate 39); a change to THIS
/// value is a decision that needs its own review.
const _normalizedSha256 =
    'f31ec7db1adfa38fbcdbbb116378abffc6eb63d5fb3d871e36666f825cfeefe8';

/// Strips `--` line comments (the file has no string literal holding `--`) and collapses
/// every run of whitespace to one space.
String normalizeSql(String sql) => sql
    .replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '')
    .replaceAll(RegExp(r'--[^\n]*'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// The executable statements of [sql], lower-cased, comment-free, double quotes removed
/// (`"public"."users"` is `public.users`), split on `;`. A split inside a dollar-quoted
/// body only yields fragments; the scanners below look for their keyword ANYWHERE in a
/// fragment, so a grant inside `DO $$ ... $$` or `EXECUTE '...'` is read too.
List<String> statements(String sql) => normalizeSql(sql)
    .replaceAll('"', '')
    .replaceAll(RegExp(r'\s*\.\s*'), '.')
    .split(';')
    .map((s) => s.trim().toLowerCase())
    .where((s) => s.isNotEmpty)
    .toList();

/// Statements of [sql] that hand a client role back what migration 203 took away.
List<String> offendingGrants(String sql) {
  final out = <String>[];
  final roles = RegExp(r'\b(anon|authenticated|public)\b');
  for (final st in statements(sql)) {
    final m = RegExp(r'\bgrant\s').firstMatch(st);
    if (m == null) continue;
    final body = st.substring(m.start + 6);
    final onAt = body.indexOf(' on ');
    if (onAt < 0) continue; // a role membership grant has no ON
    final privs = body.substring(0, onAt);
    final rest = body.substring(onAt + 4);
    final toAt = rest.indexOf(' to ');
    if (toAt < 0) continue;
    final target = rest.substring(0, toAt).trim();
    final grantees = rest.substring(toAt + 4);
    if (!roles.hasMatch(grantees)) continue;
    final hasUpdate = RegExp(r'\b(update|all)\b').hasMatch(privs);
    final hasDelete = RegExp(r'\b(delete|all)\b').hasMatch(privs);
    if (!hasUpdate && !hasDelete) continue;
    // `all tables in schema X` and `alter default privileges ... on tables`: only schema public
    // (or no schema) can reach the two tables.
    final schemaMatch = RegExp(
      r'\bin schema\s+([\w\s,]+?)(\s+to\b|\s+grant\b|$)',
    ).firstMatch(st);
    final schemas = schemaMatch == null
        ? const <String>[]
        : schemaMatch.group(1)!.split(',').map((x) => x.trim()).toList();
    final inOtherSchema = schemas.isNotEmpty && !schemas.contains('public');
    final allTables = target.startsWith('all tables') || target == 'tables';
    var hit = allTables && !inOtherSchema;
    // A comma list is read table by table: one `user_*` neighbour must not hide `users`.
    for (var name in target.split(',')) {
      name = name.trim().replaceFirst(RegExp(r'^(table\s+)'), '');
      name = name.replaceFirst(RegExp(r'^public\.'), '');
      if (name == 'community_reviews' && hasUpdate) hit = true;
      if (name == 'users' && hasDelete) hit = true;
    }
    if (hit) out.add(st);
  }
  return out;
}

/// Statements of [sql] that create a policy on community_reviews which lets a client role
/// UPDATE or DELETE a vote (a policy with no FOR clause is FOR ALL). The client roles still hold
/// the DELETE privilege and the old update policy still exists, both inert only while no policy
/// grants the command (seat L22 of the Hermes pass, 2026-12-06).
List<String> offendingPolicies(String sql) {
  final out = <String>[];
  for (final st in statements(sql)) {
    final m = RegExp(r'\bcreate policy\s').firstMatch(st);
    if (m == null) continue;
    final onMatch = RegExp(
      r'\bon\s+(public\.)?community_reviews\b',
    ).firstMatch(st);
    if (onMatch == null) continue;
    final forMatch = RegExp(
      r'\bfor\s+(select|insert|update|delete|all)\b',
    ).firstMatch(st.substring(onMatch.end));
    final cmd = forMatch?.group(1) ?? 'all';
    if (cmd == 'update' || cmd == 'delete' || cmd == 'all') out.add(st);
  }
  return out;
}

/// Statements of [sql] that touch the item_type CHECK of community_reviews. The vote trigger's
/// unknown-type branch returns the row unjudged and is safe only while that CHECK allows
/// nothing but food and exercise (the CHECK runs after BEFORE triggers): widening it needs a
/// decision about the trigger, so any later statement naming the constraint, or altering the
/// table with an item_type check, is flagged.
List<String> offendingItemTypeChecks(String sql) {
  final out = <String>[];
  for (final st in statements(sql)) {
    if (st.contains('community_reviews_item_type_check')) {
      out.add(st);
    } else if (RegExp(
          r'\balter table\b[^;]*\bcommunity_reviews\b',
        ).hasMatch(st) &&
        RegExp(r'\bcheck\b[^;]*\bitem_type\b').hasMatch(st)) {
      out.add(st);
    }
  }
  return out;
}

/// `REFERENCES [public.]users`: a new table's owner foreign key recreates nothing
/// (OI-718, migration 216). Only this phrase is ignored.
final _foreignKeyToUsers = RegExp(r'\breferences\s+(public\s*\.\s*)?users\b');

/// Statements of [sql] that disable, drop or replace the objects migration 203 created, or
/// recreate the two tables (a fresh table gets the default ACL, which grants ALL to the client
/// roles). A later migration that needs to change them must change this pin on purpose.
List<String> offendingProtectionChanges(String sql) {
  final out = <String>[];
  final names = RegExp(
    r'\b(refuse_own_community_vote|purge_orphan_community_votes|trg_refuse_own_community_vote|trg_purge_orphan_votes_ins|trg_purge_orphan_votes_id)\b',
  );
  for (final st in statements(sql)) {
    if (names.hasMatch(st)) {
      out.add(st);
    } else if (RegExp(
      r'\b(drop|create) table\b[^;]*\b(community_reviews|users)\b',
    ).hasMatch(st.replaceAll(_foreignKeyToUsers, ' '))) {
      out.add(st);
    }
  }
  return out;
}

/// True for a migration file name that sorts AFTER migration 203 in the repo's own order:
/// `NNN_` (3 or 4 digits) with a larger number, or the same number with a letter suffix
/// (`203b_`). The three frozen 14-digit timestamp files are older than 203 and are skipped.
bool isNewerThan203(String name) {
  final m = RegExp(r'^(\d{3,4})([a-z]?)_.*\.sql$').firstMatch(name);
  if (m == null) return false;
  final n = int.parse(m.group(1)!);
  return n > 203 || (n == 203 && m.group(2)!.isNotEmpty);
}

/// Migration files newer than 203 (see [isNewerThan203]) whose text offends.
Map<String, List<String>> newerOffenders(Directory dir) {
  final found = <String, List<String>>{};
  for (final f in dir.listSync().whereType<File>()) {
    final name = f.uri.pathSegments.last;
    if (!isNewerThan203(name)) continue;
    final text = f.readAsStringSync();
    final bad = [
      ...offendingGrants(text),
      ...offendingPolicies(text),
      ...offendingItemTypeChecks(text),
      ...offendingProtectionChanges(text),
    ];
    if (bad.isNotEmpty) found[name] = bad;
  }
  return found;
}

void main() {
  group('the applied text', () {
    late final String raw;
    setUpAll(() => raw = File(_migrationPath).readAsStringSync());

    test('whole file, comments and whitespace aside, is the reviewed text', () {
      final digest = sha256.convert(utf8.encode(normalizeSql(raw))).toString();
      expect(
        digest,
        _normalizedSha256,
        reason: 'migration 203 changed: it is applied and immutable',
      );
    });

    test('both item reads in both triggers are the exact FOR KEY SHARE statements', () {
      final n = normalizeSql(raw);
      for (final s in const [
        'SELECT f.user_id INTO v_owner FROM public.user_custom_foods f WHERE f.id = NEW.item_id FOR KEY SHARE;',
        'SELECT e.user_id INTO v_owner FROM public.user_custom_exercises e WHERE e.id = NEW.item_id FOR KEY SHARE;',
        'PERFORM 1 FROM public.user_custom_foods f WHERE f.id = NEW.id FOR KEY SHARE;',
        'PERFORM 1 FROM public.user_custom_exercises e WHERE e.id = NEW.id FOR KEY SHARE;',
      ]) {
        expect(RegExp(RegExp.escape(s)).allMatches(n).length, 1, reason: s);
      }
    });

    test('the privilege changes and the function ACLs are present once each', () {
      final n = normalizeSql(raw);
      for (final s in const [
        'REVOKE DELETE ON public.users FROM anon, authenticated;',
        'REVOKE UPDATE ON public.community_reviews FROM anon, authenticated;',
        'REVOKE ALL ON FUNCTION public.refuse_own_community_vote() FROM PUBLIC, anon, authenticated;',
        'REVOKE ALL ON FUNCTION public.purge_orphan_community_votes() FROM PUBLIC, anon, authenticated;',
      ]) {
        expect(RegExp(RegExp.escape(s)).allMatches(n).length, 1, reason: s);
      }
    });

    test(
      'no DROP outside the commented rollback (supautils locks 23 live tables for it)',
      () {
        final n = normalizeSql(raw).toUpperCase();
        expect(n.contains('DROP POLICY'), isFalse);
        expect(n.contains('DROP TRIGGER'), isFalse);
        expect(n.contains('DROP FUNCTION'), isFalse);
      },
    );

    test(
      'the draft is deleted and the numbered file exists (exactly one of the two)',
      () {
        expect(File(_migrationPath).existsSync(), isTrue);
        expect(
          File(_draftPath).existsSync(),
          isFalse,
          reason: 'the draft is deleted in the apply commit',
        );
      },
    );
  });

  group('no newer migration gives the privileges back', () {
    test('migrations numbered above 203 hold no such grant', () {
      expect(newerOffenders(Directory('supabase/migrations')), isEmpty);
    });

    test('migration 203 itself holds none (its rollback is commented)', () {
      expect(offendingGrants(File(_migrationPath).readAsStringSync()), isEmpty);
    });

    // The scanner must see every spelling; each is a mutant of "someone re-grants it".
    for (final bad in const [
      'GRANT UPDATE ON public.community_reviews TO authenticated;',
      'GRANT ALL ON TABLE public.community_reviews TO anon, authenticated;',
      'GRANT UPDATE (vote) ON public.community_reviews TO authenticated;',
      'GRANT SELECT, UPDATE ON community_reviews TO PUBLIC;',
      'GRANT DELETE ON public.users TO authenticated;',
      'GRANT ALL ON TABLE users TO anon;',
      'GRANT UPDATE ON ALL TABLES IN SCHEMA public TO authenticated;',
      'GRANT ALL ON ALL TABLES IN SCHEMA public TO anon;',
      'ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT DELETE ON TABLES TO authenticated;',
      'ALTER DEFAULT PRIVILEGES GRANT ALL ON TABLES TO anon;',
      '/* note */ GRANT UPDATE ON public.community_reviews TO authenticated;',
      "DO \$\$ BEGIN GRANT UPDATE ON public.community_reviews TO authenticated; END \$\$;",
      "DO \$\$ BEGIN EXECUTE 'GRANT DELETE ON public.users TO authenticated'; END \$\$;",
      'GRANT DELETE ON public."users" TO authenticated;',
      'GRANT DELETE ON "public"."users" TO anon;',
      'GRANT DELETE ON public.user_profile, public.users TO authenticated;',
      'GRANT UPDATE ON TABLE public.community_reviews, public.user_progress TO PUBLIC;',
    ]) {
      test('flags: $bad', () {
        expect(offendingGrants(bad), hasLength(1));
      });
    }

    for (final fine in const [
      'GRANT SELECT ON public.community_reviews TO authenticated;',
      'GRANT INSERT ON public.community_reviews TO authenticated;',
      'GRANT UPDATE ON public.users TO authenticated;',
      'GRANT DELETE ON public.user_custom_foods TO authenticated;',
      'GRANT UPDATE ON public.community_reviews TO service_role;',
      'GRANT EXECUTE ON FUNCTION public.refuse_own_community_vote() TO service_role;',
      'REVOKE UPDATE ON public.community_reviews FROM anon, authenticated;',
      'GRANT SELECT, UPDATE ON ALL TABLES IN SCHEMA analytics TO authenticated;',
      'GRANT DELETE ON public.users_archive TO authenticated;',
      'GRANT DELETE ON public.app_users TO authenticated;',
      'GRANT authenticated TO some_role;',
    ]) {
      test('allows: $fine', () {
        expect(offendingGrants(fine), isEmpty);
      });
    }

    for (final bad in const [
      'CREATE POLICY p ON public.community_reviews FOR DELETE TO authenticated USING (true);',
      'CREATE POLICY p ON community_reviews FOR UPDATE TO authenticated USING (true);',
      'CREATE POLICY p ON public.community_reviews TO authenticated USING (true);',
      'CREATE POLICY "Users can delete own review" ON public.community_reviews FOR ALL USING (auth.uid() = reviewer_id);',
    ]) {
      test('flags a policy: $bad', () {
        expect(offendingPolicies(bad), hasLength(1));
      });
    }

    for (final fine in const [
      'CREATE POLICY p ON public.community_reviews FOR SELECT USING (auth.uid() = reviewer_id);',
      'CREATE POLICY p ON public.community_reviews FOR INSERT WITH CHECK (auth.uid() = reviewer_id);',
      'CREATE POLICY p ON public.user_custom_foods FOR DELETE USING (auth.uid() = user_id);',
    ]) {
      test('allows a policy: $fine', () {
        expect(offendingPolicies(fine), isEmpty);
      });
    }

    test('a grant inside a block comment is not read as code', () {
      expect(
        offendingGrants(
          '/* GRANT UPDATE ON public.community_reviews TO anon; */ SELECT 1;',
        ),
        isEmpty,
      );
      expect(
        offendingGrants(
          '/* a\n GRANT DELETE ON public.users TO anon;\n */ SELECT 1;',
        ),
        isEmpty,
      );
    });

    test('a grant hidden behind a comment is not read as code', () {
      expect(
        offendingGrants(
          '-- GRANT UPDATE ON public.community_reviews TO anon;\nSELECT 1;',
        ),
        isEmpty,
      );
    });
  });

  group("what counts as a newer migration, and what removes 203's protections", () {
    for (final yes in const [
      '203b_fix.sql',
      '204_x.sql',
      '1000_x.sql',
      '999_x.sql',
    ]) {
      test('$yes is newer than 203', () => expect(isNewerThan203(yes), isTrue));
    }
    for (final no in const [
      '203_community_vote_integrity.sql',
      '202_food_database_weight_unit.sql',
      '20260328000001_video_renders.sql',
      '041_chunks',
      'README.md',
    ]) {
      test('$no is not', () => expect(isNewerThan203(no), isFalse));
    }

    for (final bad in const [
      'ALTER TABLE public.community_reviews DISABLE TRIGGER trg_refuse_own_community_vote;',
      'DROP TRIGGER trg_refuse_own_community_vote ON public.community_reviews;',
      'CREATE OR REPLACE FUNCTION public.refuse_own_community_vote() RETURNS trigger LANGUAGE plpgsql AS \$f\$ BEGIN RETURN NEW; END \$f\$;',
      'DROP FUNCTION public.purge_orphan_community_votes();',
      'CREATE OR REPLACE TRIGGER trg_purge_orphan_votes_ins BEFORE INSERT ON public.user_custom_foods FOR EACH ROW EXECUTE FUNCTION public.x();',
      'DROP TABLE public.community_reviews;',
      'CREATE TABLE public.users (id uuid);',
    ]) {
      test(
        'flags: $bad',
        () => expect(offendingProtectionChanges(bad), hasLength(1)),
      );
    }

    test('allows an unrelated statement', () {
      expect(
        offendingProtectionChanges(
          'CREATE TABLE public.user_progress (id uuid);',
        ),
        isEmpty,
      );
    });

    for (final bad in const [
      'GRANT UPDATE ON ALL TABLES IN SCHEMA extensions, public TO authenticated;',
      'GRANT UPDATE ON public . community_reviews TO authenticated;',
    ]) {
      test('flags: $bad', () => expect(offendingGrants(bad), hasLength(1)));
    }

    test('a policy named like a command is read by its real FOR clause', () {
      expect(
        offendingPolicies(
          'CREATE POLICY "x for select y" ON public.community_reviews FOR UPDATE USING (true);',
        ),
        hasLength(1),
      );
    });
  });

  group('a foreign key to users is not a new users table (OI-718)', () {
    test('allows: a new table that references public.users', () {
      expect(
          offendingProtectionChanges(
              'CREATE TABLE public.t (u uuid REFERENCES public.users(id) ON DELETE CASCADE);'),
          isEmpty);
    });
    for (final bad in const [
      'CREATE TABLE public.users (id uuid);',
      'CREATE TABLE public.users (id uuid, by_user uuid REFERENCES public.users(id));',
      'DROP TABLE public.t, public.users;',
      'CREATE TABLE public.t (LIKE public.users);',
      'CREATE TABLE public.community_reviews (u uuid REFERENCES public.users(id));',
    ]) {
      test('flags: $bad', () {
        expect(offendingProtectionChanges(bad), hasLength(1));
      });
    }
  });

  group('the unknown-type branch stays safe', () {
    for (final bad in const [
      'ALTER TABLE public.community_reviews DROP CONSTRAINT community_reviews_item_type_check;',
      'ALTER TABLE public.community_reviews ADD CONSTRAINT x CHECK (item_type IN (\'food\', \'exercise\', \'meal\'));',
      'ALTER TABLE community_reviews ADD CHECK (item_type <> \'x\');',
    ]) {
      test('flags: $bad', () {
        expect(offendingItemTypeChecks(bad), hasLength(1));
      });
    }

    test('allows an unrelated ALTER of community_reviews', () {
      expect(
        offendingItemTypeChecks(
          'ALTER TABLE public.community_reviews ADD COLUMN note text;',
        ),
        isEmpty,
      );
    });

    test(
      'no migration numbered above 203 touches the item_type CHECK (covered by newerOffenders)',
      () {
        expect(newerOffenders(Directory('supabase/migrations')), isEmpty);
      },
    );
  });

  group('the commented rollback block is pinned on the RAW text', () {
    test('every rollback statement is present once, with both client roles', () {
      final raw = File(_migrationPath).readAsStringSync();
      for (final s in const [
        '-- BEGIN;',
        "-- SET LOCAL lock_timeout = '5s';",
        '-- DROP TRIGGER IF EXISTS trg_purge_orphan_votes_ins ON public.user_custom_foods;',
        '-- DROP TRIGGER IF EXISTS trg_purge_orphan_votes_id ON public.user_custom_foods;',
        '-- DROP TRIGGER IF EXISTS trg_purge_orphan_votes_ins ON public.user_custom_exercises;',
        '-- DROP TRIGGER IF EXISTS trg_purge_orphan_votes_id ON public.user_custom_exercises;',
        '-- DROP TRIGGER IF EXISTS trg_refuse_own_community_vote ON public.community_reviews;',
        '-- DROP FUNCTION IF EXISTS public.purge_orphan_community_votes();',
        '-- DROP FUNCTION IF EXISTS public.refuse_own_community_vote();',
        '-- GRANT UPDATE ON public.community_reviews TO anon, authenticated;',
        '-- GRANT DELETE ON public.users TO anon, authenticated;',
        '-- COMMIT;',
      ]) {
        expect(
          RegExp(
            '^${RegExp.escape(s)}\\s*\$',
            multiLine: true,
          ).allMatches(raw).length,
          1,
          reason: s,
        );
      }
    });

    test('the runbook DO-block rollback does the same as the commented block', () {
      final rb = File(
        'test/sql/community_vote_integrity_rollback_do.sql',
      ).readAsStringSync();
      final n = normalizeSql(rb);
      for (final s in const [
        "SET LOCAL lock_timeout = '5s';",
        'DROP TRIGGER IF EXISTS trg_purge_orphan_votes_ins ON public.user_custom_foods;',
        'DROP TRIGGER IF EXISTS trg_purge_orphan_votes_id ON public.user_custom_foods;',
        'DROP TRIGGER IF EXISTS trg_purge_orphan_votes_ins ON public.user_custom_exercises;',
        'DROP TRIGGER IF EXISTS trg_purge_orphan_votes_id ON public.user_custom_exercises;',
        'DROP TRIGGER IF EXISTS trg_refuse_own_community_vote ON public.community_reviews;',
        'DROP FUNCTION IF EXISTS public.purge_orphan_community_votes();',
        'DROP FUNCTION IF EXISTS public.refuse_own_community_vote();',
        'GRANT UPDATE ON public.community_reviews TO anon, authenticated;',
        'GRANT DELETE ON public.users TO anon, authenticated;',
      ]) {
        expect(RegExp(RegExp.escape(s)).allMatches(n).length, 1, reason: s);
      }
      expect(n.startsWith('DO \$rb\$ BEGIN SET LOCAL lock_timeout'), isTrue);
    });
  });

  group('the client only inserts votes', () {
    test(
      'no .update / .upsert / .delete follows a community_reviews table call in lib/',
      () {
        final bad = <String>[];
        final call = RegExp(
          r'''from\(\s*['"]community_reviews['"]\s*\)\s*\.\s*(update|upsert|delete)\b''',
        );
        for (final f in Directory(
          'lib',
        ).listSync(recursive: true).whereType<File>()) {
          if (!f.path.endsWith('.dart')) continue;
          if (call.hasMatch(f.readAsStringSync())) bad.add(f.path);
        }
        expect(bad, isEmpty);
      },
    );

    test('the only write is the .insert( of castCommunityVote', () {
      final src = File(
        'lib/shared/repositories/submissions_repository.dart',
      ).readAsStringSync();
      expect(
        RegExp(
          r'''from\('community_reviews'\)\.insert\(\{''',
        ).allMatches(src).length,
        1,
      );
    });

    test('the scanner sees each write verb', () {
      final call = RegExp(
        r'''from\(\s*['"]community_reviews['"]\s*\)\s*\.\s*(update|upsert|delete)\b''',
      );
      for (final v in const ['update', 'upsert', 'delete']) {
        expect(
          call.hasMatch("client.from('community_reviews').$v({})"),
          isTrue,
        );
        expect(
          call.hasMatch('client\n  .from("community_reviews")\n  .$v({})'),
          isTrue,
        );
      }
      expect(
        call.hasMatch("client.from('community_reviews').insert({})"),
        isFalse,
      );
      expect(
        call.hasMatch("client.from('community_reviews').select()"),
        isFalse,
      );
    });
  });
}
