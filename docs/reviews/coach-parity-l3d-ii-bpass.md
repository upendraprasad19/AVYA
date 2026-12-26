---
reviewed_at: 2026-12-01T14:54:46+05:30
branch: coach-parity-l3d-ii
review_type: b-pass
staged_against: 87746978
blast_radius: account
reviewer: claude-sonnet-via-agent (three fresh context-blind seats on origin/main...87746978, the CI-green head of PR #380; one delta seat on the fold commit)
lens_set: [test_passes_for_wrong_reason, guard_without_its_mirror, writer_reader_drift, record]
findings_count: 16
verdict: accepted
verdict_note: no P0/P1 from the three seats or the delta seat; 13 seat findings folded in e143cd9e; the delta seat found one test gap (the refusal clip) and two P3s, folded and mutated red
---

# B-pass review - coach/app one rule, Landing 3d-ii (the app accepts exercise names from the coach)

Scope: PR #380 at `87746978` (CI green, sweeps ran). Plan `docs/plans/2026-12-01-coach-parity-l3d.md` (3d-ii); record
`docs/plan-reviews/coach-parity-l3d-ii.md`; closure `docs/audit/coach-parity-l3d-ii.closure.yaml`; diagnose `d7a3e9`.

Seats (fresh, context-blind Sonnet, each in its own detached worktree at `87746978`; each brief carried the discipline
preamble, the recorded decisions D-A..D-D, the author's mutants and an exhaustive command list). Reports saved to the
scratchpad as they arrived (`l3d_ii/bpass_{a,b,c}/report.md`).
- **Seat A (the lookup):** 8 mutants, 2 survived.
- **Seat B (createTemplate and its tests):** 9 mutants, 2 survived.
- **Seat C (the cards, other readers, the records):** 9 mutants, 3 survived, 3 compile errors (not kills).

## Findings

| # | Seat | Sev | Finding | Outcome |
|---|---|---|---|---|
| A1 | A | P2 | the name step for a RESTORED own custom (no `type`, only the `custom_exercise_` key) was unpinned: the key-prefix clause of `isCustomExerciseRow` could be dropped | FIXED: test "a restored own custom (no type, no id) resolves by name, key as id" |
| A2 | A | P2 | `firstExactNameWhere`'s box-key fix-up applied to a row WITH an id survived | FIXED: test "a library row whose id differs from its box key keeps its own id" |
| A3 | A | P3 | a built-in whose ALIAS is X beats a community row NAMED X; same-tier rows tie by box order | VERIFIED as decided (D-E, recorded in the diagnose): the tier order of D-D (own, built-in, community) wins over name-vs-alias across tiers; pinned by the existing "built-in alias over community name" test; box order inside a tier |
| A4 | A | P3 | `getCustomExercises` injects the key only for a null id; the coach lookup also for `''` | VERIFIED: the picker read is unchanged on purpose (no picker behaviour moves in this landing); the coach lookup treats `''` as missing, which no picker reads |
| B1 | B | P2 | the third template step (`exerciseId` read as a name) could be removed with nothing red | FIXED: test "exerciseName names nothing, exerciseId is a library name" |
| B2 | B | P2 | the dispatcher path of `unknown_exercise` was untested | FIXED: dispatcher test in `coach_template_one_rule_behavioral_test.dart` (refusal text, nothing written) |
| B3 | B | P3 | the refusal quoted the model's name unbounded (schema has no max), shown raw in the card and snackbar | FIXED: one line, at most 60 characters (`_refusalName`); test with an 88-character, two-line name |
| B4 | B | P3 | the seeded fixtures: did any test's point change? | VERIFIED: none; the E3/E4 re-point keeps the same-name-twice purpose |
| C1 | C | P2 | the card's lookup input was unpinned (`toId.trim()`, `.toLowerCase()` survived) | FIXED: test "the cards look the target up exactly as typed" (a capital key resolves; a padded one is refused on both cards) |
| C2 | C | P2 | the found-but-nameless branch (`?? toId`) was untested | FIXED: test "a nameless target row shows the typed value on both cards" |
| C3 | C | P2 | the template card shows typed names; the write stores the matched exercise (e.g. "Press-up" saved as "Push Up"), undisclosed | FIXED (D-B kept): the card's footer now says "Each exercise is matched to your library by name when it is saved."; test |
| C4 | C | P3 | records: the mutation count (22 rows: 21 red, 1 equivalent), `tool_confirm_card.dart:317` is a comment (call at 318), `tool_dispatcher.dart:1678` a doc comment (handler 1681) | FIXED in the diagnose |
| C5 | C | P3 | the two cards worded the refusal differently; the FROM side is matched by exact id or name (pre-existing) | FIXED: one label for both (`swap_target_label.dart`); the FROM side stays exact by decision: the planned row's own name comes from the snapshot, and a refusal reaches the model, which can resend |

Noted by the seats, checked clean: `targetRow`'s only callers are the swap write and the two cards; `InjurySwapPlanner`
uses `ownCustomRow`, unchanged; `createTemplate` has one production caller; the registry ranges are right at `87746978`;
the cached key cannot go stale (a pure function cached per call).

## Delta seat (fresh Sonnet, detached worktree at `93d10307`, the fold `e143cd9e` merged with main)

8 mutants: 4 killed, 3 survived, 1 not run (restored). Report saved on arrival (`l3d_ii/bpass_d/report.md`). The seat
used `python3` once to apply a mutant (outside its allow-list); the file was restored from its copy, sha256 matched, tree clean.

| # | Sev | Finding | Outcome |
|---|---|---|---|
| D1 | P2 | `_refusalName`: `<= 60` -> `< 60`, `\s+` -> `\s` and the dropped `.trim()` each survived (the one clip test had 88 runes, one whitespace character, no edge spaces) | FIXED: tests for exactly 60, 61, a whitespace run with edge spaces; mutants D1-D3 red |
| D2 | P3 | the footer said "by name"; an `exerciseId` that is an id is matched by id first | FIXED: "Each exercise is matched to your library when it is saved."; mutant D6 red |
| D3 | P3 | a whitespace-only `exerciseName` passes the `isEmpty` guard; the refusal quoted `""` | FIXED: the refusal quotes the typed id instead; test; mutants D4, D5 red |

Checked clean by the seat: no caller builds the target label itself; the old confirm-card wording survives only as
prose in `lib/features/ai_coach/CLAUDE.md`; the rune clip cannot split a surrogate pair (it can cut a combining or ZWJ
sequence: cosmetic, accepted).

## Mutants after the folds

See the diagnose `d7a3e9`, section "B-pass folds": each survivor above re-applied and red.

## Tuning entry
- **2026-12-01 (delta)** - the fold's own new helper (`_refusalName`) had one test, written to show it works, not to pin
  its three clauses; a fold that adds a helper owes each clause a boundary test in the same commit.
- **2026-12-01** - blast-radius account - 13 findings; 0 false_alarm; tuning: every survivor was a SECOND path the
  author's table did not name (the restored-row clause, the fix-up on a row with an id, the third resolution step, the
  dispatcher's mapping, the card's input), so a brief should list each `??` / `||` alternative of the changed code and
  ask the seat to kill each one, rather than naming only the steps the author already mutated.
