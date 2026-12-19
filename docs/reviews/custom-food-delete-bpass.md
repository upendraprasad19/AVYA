---
reviewed_at: 2026-12-03T22:45:00+05:30
staged_against: custom-food-delete (PR 416, head f44f03ec9) vs main
blast_radius: platform
reviewer: two fresh-context Sonnet seats (A: writer side and the tests that pin it; B: reader side, drain, restore, sheet)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 8
verdict: accepted
verdict_note: no P0 or P1 from either seat; every real finding folded in the same batch (commit 40275c85a) with its own mutant; one seat B finding disproved; findings_count is seat A's itemised count (1 P2, 7 P3), seat B's findings are folded under the same dispositions
---

# Code Review (B-pass) - delete a custom food (programme step 4b, OI-577)

Two fresh Sonnet seats reviewed PR 416 at `f44f03ec9`, told to find bugs, not validate. Neither found a
P0 or P1. Every real finding was verified by me against the code and folded in the same batch
(CLAUDE.md 4.2: no deferrals), each pinned by a new mutant (N1 to N10 in the diagnose doc `b3c7d4`).

## Seat A (writer side), 1 P2 and 7 P3

| # | Finding | Disposition |
|---|---|---|
| P2-1 | Edit's cancel-before-put ordering has no test | folded: a test closes the user box and asserts the stored row is untouched; mutant N5 (edit puts first) red |
| P3-1 | A failing queue step has no test | folded: a failing queue step fails the delete with every key intact; mutant N6 red |
| P3-2 | The "one failure report" bound cannot see zero | folded: `expect(reports, 1)` |
| P3-3 | Dead helper `PendingCustomFoodDeletes.sendable` | folded: deleted, with its now-unused import |
| P3-4 | Four copies of "which id does this key show" | folded: one rule `shownCustomFoodId` in `custom_food_rules.dart`, used by the writer, the settle, the drain and the delete; mutants N4, N9, N10 red |
| P3-5 | The registry omits the cancel sites and the `_onUserChanged` reset | folded: three cites added to concept `custom_food_delete`, parity and completeness gates green |
| P3-6 | Save's `!_deleting` gate is untested | folded: the sheet test parks the writer and asserts Save is dead; mutant N8 red |
| P3-7 | Create and edit now fail whenever the user box is unreadable | folded: stated in the diagnose doc and the nested rule (a failed cancel must fail the write) |

## Seat B (reader side), no P0 or P1

Folded: every request is aborted at the SDK level, not only by the backstop (N1); the first settle
timeout ends the pass's drain (N2); an owner check at the top of each drain entry (N3); the
`_onUserChanged` resets sit before every statement that may throw (N7). One finding disproved:
a stale fingerprint after a re-create (P3-1 of seat B): `_projectCustomFood` includes
`created_at` and a re-create mints a fresh one, so the fingerprint changes.

## Verification of the fold

Ten new mutants: 8 red on the first run; the two survivors (N3, N9) were test gaps (the N3 test
returned at the pre-send check before the loop top; no test used an id-less row) and are fixed;
re-run red. 76 mutants in all, 76 red, lib files byte-identical. Whole-project `flutter analyze`:
0 warnings, 0 errors. The four new test files and their neighbours pass.

## Founder triage notes

None needed: no finding was left open.

## Tuning entry

- **2026-12-03** - blast-radius platform - 8 findings counted (seat A), 1 false_alarm (seat B's stale fingerprint); tuning: none. A test for a parked writer must not hold the user at null (`quiet()`), or the drain returns before the guard under test and the test passes for the wrong reason; a loop-top guard is reachable only through a path that continues the loop with the owner changed (a failed send), so mutate it before trusting a seam test.
