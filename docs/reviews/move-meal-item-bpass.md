---
reviewed_at: 2026-12-04T03:10:00+05:30
staged_against: move-meal-item (PR 422, head bc23f1d13) vs main
blast_radius: account
reviewer: two fresh-context Sonnet seats (A: the writer, nutrition_write_service.dart; B: sheet, card, screen wiring, tests, registry, docs)
lens_set: [writer_reader_drift, guard_without_its_mirror, unawaited_no_error_sink, blast_radius_mismatch, function_exception_swallow]
findings_count: 15
verdict: accepted
verdict_note: no P0 or P1 from either seat; the 5 P2 and every P3 that was a defect were folded in the same batch with their own mutants; findings_count is seat A's 6 plus seat B's 9
---

# Code Review (B-pass) - move one food out of a combined meal (programme step 5b, OI-558 item 6)

Two fresh Sonnet seats reviewed PR 422 at `bc23f1d13`, told to find bugs, not validate. Neither found a P0 or
P1. Each finding was checked by me against the code and fixed in the same batch (CLAUDE.md 4.2: no deferrals).

## Seat A (writer) - 0 P0, 0 P1, 1 P2, 5 P3

- **A1 P2 guard_without_its_mirror - `moveMealItem` checked `_movesInFlight` but never claimed it.** An
  un-awaited `moveMealLog` (the Edit Macros save) could act on the already-shrunk row while the split's write was in
  flight; a failing write then lost the food (the round 3 pattern, left open for the split against the whole move).
  Identical twin foods also passed the identity guard twice. FIXED: the split claims the row around its `putAll`
  (added directly before the try, released in a `finally`). Tests: twin foods leave one moved; an un-awaited
  `moveMealLog` during a split is refused. Mutant M23 (no claim) red.
- **A2 P3 unawaited_no_error_sink - `return moveMealLog(...)` was not awaited**, so a throw before moveMealLog's own
  try (a NaN total in the clamp) skipped moveMealItem's catch and telemetry; the sheet had no try/catch. FIXED:
  `return await`, and the sheet wraps the writer call (a throw becomes a retryable failure, the latch is released).
  Sheet test: a throwing closure; mutant S3 red.
- **A3 P3 - Hive throwing AFTER the commit (compaction)** reported `fail` with the UI stale. FIXED: the catch checks
  the new key is committed and then refreshes and fans out and returns ok. New seam `debugAfterMoveItemPutForTests`;
  test T6(e); mutant M24 red.
- **A4 P3 - `V == 0` with `S > 0`** (zero-valued items under a stored override) gives the moved food 0 kcal. Day
  total conserved. STATED in the diagnose doc `7c1f4a`; no code change (garbage-in, the only alternative is an
  arbitrary share).
- **A5 P3 - `bad_date` / `bad_slot` are not stale codes.** no_change_needed: a row with a non-canonical date is never
  rendered (readers match `date` exactly), a bad slot cannot be picked; "Could not move" is right. Stated in 7c1f4a.
- **A6 P3 - the public test seam needs a reset.** VERIFIED: the test file's `tearDown` clears both seams.

## Seat B (UI, tests, registry, docs) - 0 P0, 0 P1, 4 P2, 5 P3

- **B1 P2 - no fixture had a zero-calorie item with macros**; mutants "guard reads raw calories" and "allocation uses
  raw calories" survived. FIXED: T1 fixture + a pinned allocation (195/105) + the real writer accepting the
  fallback kcal the sheet sends; the test helper now sends the sheet's number. Mutants M25, M26 red.
- **B2 P2 - the screen wiring and the kill switch had zero coverage.** FIXED: `moveMealOwnerChanged` extracted (pure,
  shared by the screen's closures), `test/contracts/move_meal_wiring_test.dart` (flag on a real config box, owner rule,
  presence pins over the screen: onMove, the menu case, the flag read, both closures behind the guard, the argument
  names). Mutants S7 to S14 red.
- **B3 P2 - `maybePop` / `pop` could pop the page under an exiting sheet** (two token flips, or a write result
  arriving during the close animation). FIXED: one `_close()` that pops only while the sheet's route is current and
  only once, the owner-change close queued once. Test: two flips plus a late result on a sheet opened from a pushed
  page. The three overlapping guards are redundant with each other by design; removing them together reddens it.
- **B4 P2 - the busy latch never released on a throw.** FIXED with A2.
- **B5 P3 - a dismissed sheet lost the result.** FIXED: `PopScope(canPop: !_busy)` and `enableDrag: false`; test: a
  barrier tap in flight does not dismiss. Mutant S4 red.
- **B6 P3 - test gaps.** FIXED: `bad_index` in the stale loop, a stale code on the one-food path, the dismiss-in-flight
  test, the chip beside a real swipe-to-delete, the T5 name now says it checks the suite's zone and the source ban is
  the guard.
- **B7 P3 - stale registry cites** (several already stale before this batch and shifted instead of recomputed).
  FIXED by anchor: `_PopulatedSlotCard.build` 142-215, the dismissible block 232-322, the two classes 31-371, the
  water readers 346-347 / 346, the TODAY'S MEALS block 282-300, the prose caller lines 1212 / 1292. Parity gate green.
- **B8 P3 - doc counts and chip semantics.** FIXED: mutant and test counts corrected (26 writer, 30 sheet/wiring; 75
  tests in four new files), `excludeSemantics: true` on the chip so a screen reader says it once.
- **B9 P3 - `lib/core/services/CLAUDE.md` +13.3% against a 15% soft band.** no_change_needed: `check_context_artifact_budget`
  PASS (13 within band, 0 warned); not re-recorded because no tracked doc drifted past the band.

## Verified clean by the seats

Claim leak and release paths in `moveMealLog`; the order of refusals in `moveMealItem`; allocation conservation for
integer totals; row fields vs `logMeal`; Hive 2.2.3 `putAll` semantics; slot-sync handling of the split rows (also
with `disable_nutrition_slot_sync` set); date handling; every caller and pin of `moveMealLog`; the kcal the sheet shows
vs the kcal the guard compares; the token ledger count; navigator/messenger capture; the legacy `snack` row; chip
layout, keys and gestures; registry cites for the new and shifted writer entries; the gates (god-screen, key
canonical, no widget Hive read).

## Founder triage notes

None needed: no P0 or P1.

## Tuning entry

- **2026-12-04** - blast-radius account - 15 findings counted (6 seat A, 9 seat B), 0 false_alarm; tuning: none to the skill. Two classes were found by both the plan reviews and the B-pass: (1) a claim added to one writer path must be mirrored on EVERY writer of the same key (the split claimed nothing while the whole move did), and (2) a test fixture family that never contains a zero-calorie item hides every mutant of the Atwater fallback. Debugging class 2.187 added with the batch.
