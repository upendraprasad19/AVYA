---
reviewed_at: 2026-12-07T13:35:00+05:30
staged_against: oi-626-apply (PR 470, head 690c3bfbc; CI green after one re-run of a shard that could not load a test file) vs main
blast_radius: platform
reviewer: two fresh-context Sonnet seats (1: live database against the file, ledger, immutability, closure; 2: the tests that follow the numbered file, registry, stale text, process)
lens_set: [writer_reader_drift, guard_without_its_mirror, test_passes_for_wrong_reason, blast_radius_mismatch, history_reader]
findings_count: 4
verdict: accepted
verdict_note: no P0, P1 or P2; the P3s folded (rehearsal script robustness, status lines on the plan and the diagnose) or accepted with a stated reason
---

# Code Review (B-pass) - apply migration 205, correct four library food rows live (OI-626 part B)

Seat 1: the file is byte-identical to the reviewed draft (sha256 `0b437409...b8457`, the same from `git show` of the draft, the migration and `migration_ledger_hash.dart`); `list_migrations` holds `20261207065606 food_database_calories_macros_repair`; the four live rows equal asset F1211, F1346, F1388 and F1219 on all eight columns; the live per-100 g scan flags 0 of 1431 rows; the ledger entry is valid JSON with the same field set as 204 and its `applied_at` equals the cloud stamp; Gates 14, 39, the number reservation and the diagnose validator pass; the OI closure is append-only and true. Not verifiable: the live statement text cannot be read back from the migration history, so the match rests on the apply of that file (stated in the ledger note). P3: the docker rehearsal used a fixed container name (two runs at once removed each other's container), a fixed `sleep 2` after `pg_isready` that raced the image's init restart (the fixture landed in the temporary server and was lost), and `echo "$out" | grep -q` under `pipefail` (SIGPIPE can fail a pipeline whose text matched): folded (unique container name, readiness = three TCP answers in a row, here-string greps; 30 of 30 on a loaded host). P3: live `_std` columns are outside the scan (one live row, `beer (lager)`, is alcohol: expected): accepted, the per-100 g columns are what the scan states.

Seat 2: nine mutants of the numbered file (a SET value, a dropped guard, an appended DELETE, `lock_timeout` 0, a block-commented UPDATE, a RAISE replaced by NULL, `IF n < 0`, an extra SET column, a changed uuid) all red against test (d); the either-or state fires with the draft copied back (2 red) and with the migration removed (2 red); 93 test files that mention `supabase/migrations` or `applied_migrations`, 1748 tests, all green; the registry gates pass; docker with `F` unset resolves the numbered file (30 of 30). P3: stale present-tense wording about a draft in the plan and the diagnose: folded as a status line on each. P3: one long registry description line: cosmetic, accepted.

## Tuning entry
- **2026-12-07** - blast-radius platform - 4 findings; 0 false_alarm; tuning: a shared scratch archive collides when two seats run the same docker script (the container name must be unique per run and the readiness probe must use TCP, the init phase answers on the unix socket first); give each seat its own archive copy.
