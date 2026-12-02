---
staged_against: l4c-on-target (B-pass fold head 72000726 + the hermes folds)
blast_radius: catastrophic
reviewer: claude-sonnet-via-agent (one delta seat on the B-pass fold and three hermes seats on 72000726, context-blind, in detached worktrees; then delta seats on the hermes fold)
lens_set: [L1, L2, L14, L21, L22, L23, L31, L35, L40]
findings_count: 32
verdict: accepted
verdict_note: round 1 (a delta seat on the B-pass fold and three hermes seats) found no P0 / P1, twelve P2 and seven P3, all folded in 2305bf3d or recorded; round 2 (two delta seats on 2305bf3d) found seven P2 and six P3, all folded or recorded, the read deadline removed rather than patched. The staged review of the final commit is the third look.
---

# Hermes cross-lens review: coach/app one rule, Landing 4c (one on-target rule, one completion rule, the morning push reads today)

Plan `docs/plans/2026-12-01-coach-parity-l4.md` (4c); diagnose `4c7e1a` (sections "B-pass folds" and "Hermes folds");
B-pass `docs/reviews/` (staged review file for this branch).

Each seat is a fresh Sonnet agent with no conversation context, in its own detached worktree at `72000726` (CI green).
Every brief carried `docs/agent_brief_preamble.md`, the recorded decisions D-1..D-9, an exhaustive command list and its
lenses. No seat touched the live database, the network or a deploy; only seat HA used the local docker rehearsal.
Reports were saved to the session scratchpad as they arrived (not committed; every finding is in the tables below).

## Round 1: a delta seat on the B-pass fold and three hermes seats

| Seat | Lenses | Sev | Finding | Outcome |
|---|---|---|---|---|
| Delta | fold | P2 | one entry id on two dates was untested (the dedupe map keyed for every date survived) | fixture scenario E, both sides |
| Delta | fold | P2 | the `logged_at` fraction padding was untested (`padStart` survived) | scenario E (`.5` vs `.25` vs none) + `normLoggedAt` edge cases |
| Delta | fold | P2 | protein-gap: a target and no row today was untested (`?? target` survived) | `proteinGapDecisionOf`, behavioural test |
| Delta | fold | P2 | `weeklyNutritionReadsOf`: no profile row (data null, no error) untested | test: "not set", never "unavailable" |
| Delta | fold | P3 | `getNutritionHistory` read from `date_from` while judging from the floor: old rows filled the page budget | the read starts at the floor; test with a 2010 row |
| Delta | record | P3 | morning-alert ended `success` when every veto read failed; 4a's rule says a whole failed read pages | a whole failed facts read ends the row `failed` (a dry run stays `success`) |
| HA | L2, L23 | P2 | one account's stored rows could make the bounds call fail or stall for its whole 100-user chunk (decompression; unmeasured) | a failed bounds chunk is retried one user at a time |
| HA | L31 | P2 | 500 sequential chunks at 50 000 users; a wall-clock cut wrote nothing and left the row open | 4 chunks in flight (a 90 s read budget was added, then removed in round 2: a cut run keeps every unwritten level and its open row pages) |
| HA | L31 | P3 | the cron nutrition reads had no meal_type bound (a direct insert with any meal_type) | protein-gap and morning-alert read only the four slots |
| HA | record | P3 | `data.length > chunk.length` is redundant with the per-row checks | equivalent mutant, recorded |
| HB | L1 | P2 | fraction padding unpinned (as the delta seat) | scenario E |
| HB | L1 | P2 | the compliance percent's rounding unpinned (`Math.floor` survived) | 2 of 3 = 67 test |
| HB | L1 | P2 | `weekOnTarget.hasTarget` any -> every survived | a zero target from mid-window test |
| HB | L1 | P3 | the app's restore drops target entries dated after today (and keeps 400); the port did not | `historyAsOf` in all three readers; scenario F; the Dart parity test builds targets through `mergedHistories` |
| HB | L35 | P3 | an app build from before this change shows 0 % / "null" for a null report value | recorded: every account is a testing account before the store launch; the new build ships with this change |
| HB | record | P3 | `getNutritionHistory`'s comment said pre-floor days are listed | corrected |
| HC | L21 | P2 | re-engagement's handler call of the IST cutoff unpinned | pinned in `message_test.ts` (the call and the rpc argument) |
| HC | L21 | P2 | protein-gap's handler compare and its IST offset unpinned (two survivors) | `proteinGapDecisionOf` + the shared `istDateStr()`, both pinned |
| HC | L31, L22 | P2 | morning-alert's progress / veto failure counts unpinned (two survivors) | handler tests name both and page |

HC also confirmed clean: the cron row ends once on every path; the real pg_cron bodies (`{"mode": ...}`) pass the
strict body; dry runs write and send nothing; no new log line carries user text or health values; deploying
weekly-recalc before migration 195 fails that run closed (nothing written, it pages) and the previous payloads roll
back with 195 present.

Fold mutants: diagnose `4c7e1a`, "Hermes fold mutations" (every one red).

## Round 2: two delta seats on the hermes fold (`2305bf3d`, CI green)

| Seat | Sev | Finding | Outcome |
|---|---|---|---|
| R2A | P2 | the weekly-recalc deadline was pinned by text only; a deadline hit that wrote unread users survived | the deadline is removed (four findings about one mechanism); a cut run keeps every unwritten level and its open row pages (migration 139) |
| R2A | P2 | the deadline's `continue` was removable unseen | removed with the deadline |
| R2A | P2 | the worker's catch was untested | removed: no read in the pool throws; a throw reaches weekly-recalc's own catch (failed, nothing written) |
| R2A | P2 | morning-alert's whole-read rule was proven for one page only | per page (`pageLostAWholeRead`); two-page and zero-user tests |
| R2A | P3 | a mixed run (page 1 schedule, page 2 vetoes) ended `success` | the per-page rule pages it |
| R2A | P3 | the 90 s budget against the wall clock was unverified | removed with the deadline |
| R2A | P3 | the per-user retry multiplied calls on a failure that is not one user's | the retry stops after 3 failures in a row; tests |
| R2B | P2 | `nutritionWindow`'s `todayKey` to `historyAsOf` unpinned | a past window before the first target is judged against it (`assumed`) |
| R2B | P2 | `historyAsOf`'s filter-then-cap order unpinned | 402 + 3 future: 400 kept, ending on or before today |
| R2B | P2 | protein-gap's date filter and counters unpinned (no seam) | presence pins; mutants red |
| R2B | P3 | the gap test could not tell `round` from `ceil` | 118.6 g (31, not 32) |
| R2B | P3 | no dedupe by `from` | recorded: every cloud writer stores one entry per `from` (read) |
| R2B | P3 | a cut log read distorted the judged figures | `logs_truncated`: nothing judged, totals a lower bound |

Fold mutants: diagnose `4c7e1a`, "Round-2 fold mutations" (every one red).

## Verdict

**accepted.** No finding is open. Stated residuals, each quieter or recorded in the diagnose: the decompression cost
of one account's own rows (unmeasured; isolated to that account), a cut weekly-recalc run (unwritten levels kept, the
open row pages), and an app build from before this change reading a null report value as 0 % (testing accounts only
before the store launch).
