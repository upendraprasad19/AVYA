# Drafts of migrations, for the throwaway database only

A migration cannot be committed under `supabase/migrations/` before it is applied to the live project
(`supabase/migrations/CLAUDE.md`). A draft that CI tests must run against waits here:
`scripts/ci/local_supabase.sh migrate` applies every `*.sql` in this folder after the migrations.

- Write it so that a second run does no harm (`CREATE OR REPLACE`, `IF NOT EXISTS`): another branch may meet it when the live
  structure already holds it.
- After the live apply the commit that adds `supabase/migrations/NNN_<slug>.sql` (byte for byte the same, `cmp`) and the
  ledger entry also DELETES the draft. A draft left behind would undo a later version of the same function in CI;
  `test/contracts/restore_bundle_one_statement_test.dart` turns red for it.
- A draft that is a new version of something a migration already made says so in its header, `-- Replaces: NNN_<slug>.sql` (the newest
  migration that makes it). The same test then lets it stand beside that one and older ones, and beside nothing later.
- A draft is graded like the migration it becomes: SECURITY DEFINER in it, or `rls`, `security_definer`, `pseudonymize` in its name, makes
  the branch catastrophic from the first commit (`docs/plans/strict-tier-part2.md`).
- Nothing is ever applied to the live project from this folder.
