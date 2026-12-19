---
reviewed_at: 2026-12-07T11:20:00+05:30
staged_against: oi-626-food-calories (PR 467, head 52ffe5ff8; CI green on that head, sweeps ran) vs main
blast_radius: account
reviewer: two fresh-context Sonnet seats (1: data truth, the draft SQL, the seed, the rehearsal script; 2: the new tests, mutants, the registry, the OI board, the process)
lens_set: [writer_reader_drift, guard_without_its_mirror, test_passes_for_wrong_reason, blast_radius_mismatch, history_reader]
findings_count: 11
verdict: accepted
verdict_note: no P0 or P1; both P2 and every P3 folded in the fix commit that follows this review (scanner std rule, SQL pin, edge fixtures, _std rehearsal cases, stale prose)
---

# Code Review (B-pass) - library food rows whose own numbers contradict each other (OI-626 part A)

Seat 1 (live SELECTs, OFF API, docker rehearsal, two seed mutants): all eight corrected values re-derived and correct; the draft SQL clean (uuid v5, numeric equality, one-row guard, no `updated_at`, FK triggers not fired); the seed clean (`putAll` keyed by id, nothing deletes or skips); no test or Deno file depends on the old values or on version 9. P3-1: the rehearsal did not tell whether the draft guards the `_std` columns (a draft with the four `_std` guards removed stayed 26 of 26 green). P3-2: `SET LOCAL lock_timeout` is a no-op outside a transaction block (accepted: the DO block is atomic and the UPDATEs take only row locks; same as migration 202).

Seat 2 (mutants on a copy; 15 touched files +231 green; all gates PASS): P2-1 the scanner and the SQL pin never looked at the `*_std` columns (F1000 `calories_std` 168 to 1 stayed green; the live F1211 symptom was `calories_std`); P2-2 the SQL half was loosely pinned (one guard's RAISE replaced by NULL, `IF n < 0`, an appended `DELETE`, `lock_timeout` '0', a `/* */`-commented UPDATE: all green); P3 exact-edge scanner mutants (`>=` for `>` on the floor and on the sum) and the null fallback survived; P3 the numbered-migration branch bound history to the live asset; P3 stale prose (`lib/features/nutrition/CLAUDE.md:108`). Clean: no `closes-oi:`, the draft is under `test/sql/`, OI-626 stays OPEN, OI-641 and OI-642 well-formed and their counts re-verified, the fixture byte-equal to the four `origin/main` rows.

## Fold

- Scanner: new rule `std_mismatch` (a `_std` further than 1.0 + 2% from per-100 g x serving / 100; the asset's worst gap is 0.4 on F1354), edge fixtures at 102.9 and 103.1, an exact-30 floor and exact-105 sum fixture, a null-macro fixture.
- SQL pin: lock_timeout exactly '5s' first, no DELETE/INSERT/TRUNCATE/DROP/ALTER/CREATE/GRANT/REVOKE/COPY, exactly four UPDATEs on `public.food_database`, each followed by its own `GET DIAGNOSTICS` / `IF n <> 1 THEN RAISE EXCEPTION '... <id> expected 1 row, updated %'` / `END IF`, `/* */` comments stripped; SET values compared to literal corrected constants, not the live asset.
- Rehearsal: four cases that drift only a `_std` column (30 of 30 PASS; the draft with the `_std` guards dropped now FAILS the script).
- 11 further mutants of the new pins, all red (listed in the diagnose doc).

## Tuning entry
- **2026-12-07** - blast-radius account - 11 findings; 0 false_alarm; tuning: a self-consistency scan must cover EVERY column family the readers rank by (here `*_std`, not only `*_per_100g`), and a SQL text pin must pin each guard per statement, the allowed statement kinds and the comment forms, because the author's docker mutants are not a CI gate.
