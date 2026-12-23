# Drafts of migrations, for the throwaway database only

A migration cannot be committed under `supabase/migrations/` before it is applied to the live project
(`supabase/migrations/CLAUDE.md`). A draft that CI tests must run against waits here:
`scripts/ci/local_supabase.sh migrate` applies every `*.sql` in this folder after the migrations. After the live apply the
file moves to its minted number, byte for byte, in the commit that also updates the ledger. Nothing here is ever applied
to the live project from this folder.
