---
reviewed_at: 2026-12-04T08:31:04+05:30
staged_against: custom-food-unit (PR 427, head 798b4af1) vs main
blast_radius: platform
reviewer: two fresh-context Sonnet seats (A: lib/ data path, writer, projection, sheet, tests; B: live ground truth, Edge Functions, ledger, registry, docs)
lens_set: [writer_reader_drift, guard_without_its_mirror, unawaited_no_error_sink, blast_radius_mismatch, secrets_in_tree]
findings_count: 10
verdict: accepted
verdict_note: no P0, no P1; one P2 (a test green for the wrong reason) and nine P3 (doc wording, a pin gap, two stated boundaries); every defect folded in the same batch with its own mutant where it is code; findings_count is seat A's 4 plus seat B's 6
---

# Code Review (B-pass) - a custom food or drink measured in g or ml (programme step 6b, OI-558 item 3)

Round 1 of two seats on `798b4af1`, after `land_pr --ci-only` reported `ci-green`. Migration 200 was already applied live.

## Seat A

### Finding A1 - P2 - guard_without_its_mirror
- **file:line:** `test/sync/custom_food_unit_sync_test.dart:160`
- **claim:** the test titled "an unreadable box means ON (M: the catch returns false)" never made the box unreadable (put true, get false, delete, get true on a healthy box), so changing `catch (_) { return true; }` to `return false` in `SyncFlags.customFoodUnitEnabled` reddened nothing. "Unreadable = ON" keeps the feature live when the box is closed.
- **fix:** the test now closes `configBox` and asserts ON, then reopens it (the 6a pattern). Mutant (catch returns false): red (E=1).
- **status:** fixed

### Finding A2 - P3 - guard_without_its_mirror
- **file:line:** `test/contracts/custom_food_unit_behavioral_test.dart:246`
- **claim:** only an untouched save of an approved, submitted ml food was pinned; the flow where an approved, submitted g food is edited to ml (`(approved && wasSubmitted)` bypasses the merged share check) had no test.
- **fix:** a test pins that it stays submitted and approved and the row reads ml (4a's rule; the lock that would refuse the edit is step 4c, OI-588), and the diagnose doc names the limit. Mutant (the approved branch dropped): red (E=3).
- **status:** fixed

### Finding A3 - P3 - blast_radius_mismatch
- **claim:** with the kill switch engaged the sheet still offers ml and the choice is silently dropped. Debug-only (OI-95); the plan states the toggle is deliberately not behind the switch.
- **status:** stated boundary, recorded in the diagnose doc impact list (7)

### Finding A4 - P3 - guard_without_its_mirror
- **claim:** the "exactly two readers of `customFoodUnitEnabled`" test counts text per file, so a comment naming the getter would give a false red; a real third reader still reddens it.
- **status:** brittle in the safe direction, left as is

## Seat B

### Finding B1 - P3 - blast_radius_mismatch
- **file:line:** `docs/diagnoses/2026-12-04-custom-food-weight-unit-7d3f9a.md` tiers 3 and 5 and the `cloud_columns` line said the apply was pending.
- **fix:** tier 3 and tier 5 rewritten as `verified` with the live evidence (`schema_migrations` version, ledger hash, snapshot); the `cloud_columns` line says applied 2026-12-04.
- **status:** fixed

### Finding B2 - P3
- **file:line:** OI-558 item 3 said the column apply still needs the founder's go.
- **fix:** now says the column was applied 2026-12-04 (migration 200) and the `promote-community-item` deploy still needs the founder's own go.
- **status:** fixed

### Finding B3 - P3
- **claim:** OI-589 and OI-590 carried `Identified: 2026-12-03`; the clock read 2026-12-04.
- **fix:** both dates corrected from `TZ=Asia/Kolkata date`.
- **status:** fixed

### Finding B4 - P3
- **claim:** OI-590 said `suggestMeal.ts` has an explicit `cols` list; it selects from `food_database` only, so no coach tool reads an ml custom food server-side today.
- **fix:** the OI text now says it reads `food_database` only and an ml food reaches it only after promotion (which has no unit column).
- **status:** fixed

### Finding B5 - P3 (design note)
- **claim:** `get-community-review-items` selects `submitted_to_db = true, approved = false` with a fixed column list and no unit filter, so an ml row pushed by an OLD build would reach reviewers without its unit. A new client cannot push one (`customFoodShareable` is false for ml); the guard is the `isPromotableFood` mirror. Every account is a testing account.
- **status:** documented in OI-590 (review list carries the unit in step 6e)

### Finding B6 - P3
- **claim:** registry cites such as `nutrition_write_service.dart:1730` start on a doc comment, not the declaration.
- **status:** consistent with how the registry cites ranges (starts at the doc comment); not drift

## Checked, clean (evidence from the seats)
- Live: the column, the CHECK, the privileges (authenticated, anon, service_role), four own-row RLS policies, only `trg_suppress_redundant_updates` on the table; the only function that references the table is `auto_approve_community_item`, which never copies rows; no view or cron references it; nothing live copies the table into `food_database` except `promote-community-item`, which skips ml.
- Edge Functions: the promote guard is the only server read of the unit; the restore reads `select *`; delete-account only deletes; `deno check` and the 5 Deno tests pass.
- Records: ledger hash equals `migration_ledger_hash.dart 200`; `live_schema_columns.json` lists `weight_unit`; 18 registry cites spot-checked; bug class 2.189 present in both files.
- The equivalence argument for the surviving mutant (`customFoodContentChanged(winning, fields)`) was attacked by seat B and no counter-example exists.
- Sheet: toggle only sets `_unit` (no controller or seed moves), an untouched save does not drift per-100 values, the share Switch returns its earlier choice on g, 320 px layout and the 44 dp hit area hold.

## Founder triage notes
No P0 or P1. The two stated boundaries (A3 and the approved g-to-ml edit) are owned by the debug-only switch policy and step 4c.

## Tuning entry

- **2026-12-04** - blast-radius platform - 10 findings counted (4 seat A, 6 seat B), 1 false_alarm-class (B6, a cite style), 0 P0/P1; tuning: a test whose TITLE claims "unreadable box means ON" must actually make the box unreadable (close it), because the catch arm is otherwise unreached and its mutant survives; and a flow pinned only on its untouched-save arm (an approved food) needs the CHANGING arm pinned too (g to ml), since the guard's mirror is the value change, not the no-op.
