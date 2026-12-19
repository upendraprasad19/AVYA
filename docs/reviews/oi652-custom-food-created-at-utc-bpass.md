---
reviewed_at: 2026-12-07T20:05:00+05:30
staged_against: oi652-custom-food-created-at-utc (commit c392f582f) vs main
blast_radius: account
reviewer: fresh-context-blind-sonnet-agent (adversarial B-pass)
lens_set: [writer_reader_drift, string_vs_instant_comparison, contract_test_soundness, registry_doc_drift]
findings_count: 3
verdict: accepted
---

# Code Review (B-pass) - OI-652 custom food and saved meal created_at stamped in UTC

A fresh, context-blind Sonnet agent reviewed the committed change set read-only (mutants in `git archive` copies). No P0, P1 or P2. Three P3 notes, all verified and fixed in this batch.

## Findings and disposition

### P3-1 - a doc line said "every reader" - **FIXED**
`lib/core/services/CLAUDE.md` said every reader that orders by `created_at` uses the comparator. `saved_meal_key_migrator.dart` orders saved meals by the parsed instant on its own (correct, no defect). The row now says "the three readers" and names the migrator.

### P3-2 - the sibling `updated_at` stamp was not named in OI-662 - **FIXED**
`nutrition_write_service.dart` still writes a local `updated_at` with no offset in the same writer; it is local only (never pushed) and read for equality only. Added to OI-662's Surfaces.

### P3-3 - neighbouring registry ranges were already stale before the change - **FIXED where touched**
`destinationKeyFor` was registered 1981-1990 but sits at 1986-1995; corrected. The gate checks bounds only; the other spot-checked entries (`upsertCustomFood`, `adoptCloudFoodEdits`, `getCustomFoods` and `_ownFoods`, `restoreFoodLog`, `_applyStatedFields`, `saveMealPreset`) were correct.

## Checked and clean
Every other reader of a food or saved meal `created_at` in `lib/` and `supabase/functions/` (the three converted readers; the migrator by instant; server reads order a real timestamptz in SQL; restores copy verbatim); comparator edge cases (null, empty, garbage, Z against +00:00, a total preorder); no equality or hash of the stored stamp is broken (legacy rows keep their fingerprint); all new tests pass under `TZ=Asia/Kolkata` and `TZ=UTC`; mutants of the three readers' operators and the comparator turn tests red (two of them only in neighbour tests, which the diagnose does not claim).

**Verdict: accepted.**

## Tuning entry
- **2026-12-07** - blast-radius account - 3 findings; 0 false_alarm; tuning: none (a doc sentence that says "every reader" needs a grep for the readers it excludes; a mutation list should say which tests, new or neighbouring, catch each mutant).
