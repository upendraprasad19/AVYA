---
reviewed_at: 2026-12-02T08:51:46+05:30
branch: l4c-on-target
review_type: b-pass
staged_against: 2b03e595
blast_radius: catastrophic
reviewer: claude-sonnet-via-agent (three fresh context-blind seats on f1953628..2b03e595, the CI-green head of PR #388; one delta seat on the fold commit 72000726)
lens_set: [writer_reader_drift, test_passes_for_wrong_reason, guard_without_its_mirror, fail_direction, scale, record]
findings_count: 27
verdict: accepted
verdict_note: three seats; one P1 (migration 195's bounds read every listed week row with no count bound, so one account could stall a 100-user chunk), thirteen P2 (an entry-id dedupe the app does and the port did not; carbs / fat / fiber unpinned; failed reads untested in weekly-report; an unbounded coach-tool range; protein-gap reading a second target; six morning-alert pins) and seven P3; all folded in 72000726 with every fold mutant red; the delta seat on the fold found four P2 test gaps and two P3, all folded in 2305bf3d with its survivors red
---

# B-pass review - coach/app one rule, Landing 4c (one on-target rule, one completion rule, the morning push reads today)

Scope: PR #388 at `2b03e595` (CI green; `f1953628` = the main commit it branches from). Plan
`docs/plans/2026-12-01-coach-parity-l4.md` (4c); record `docs/plan-reviews/l4c-on-target.md`; diagnose `4c7e1a`.

Seats (fresh, context-blind Sonnet, each in its own detached worktree at `2b03e595`; each brief carried the discipline
preamble, the recorded decisions D-1..D-9, the author's mutants and an exhaustive command list). Reports saved to the
session scratchpad as they arrived (not committed).
- **Seat A (migration 195's draft, the completion port, weekly-recalc):** SQL mutants on copies through the docker
  rehearsal plus code mutants; three SQL and three code mutants survived.
- **Seat B (the nutrition rule, its four readers and the Reports card):** the fiber-ceiling, weekly-report
  failed-read and dedupe mutants survived.
- **Seat C (the morning push):** 11 mutants, 6 survived.

## Findings

| # | Sev | Finding | Outcome |
|---|---|---|---|
| A1 | P1 | 195 read every listed week row (`@>` over owned rows, no count bound): one hostile manifest stalls a 100-user chunk | FIXED: a manifest over 260 entries is `manifest_skipped`; each listed week by key lookup (a MATERIALIZED list joined on the primary key); cases u12 / u13; mutants B23-B28 KILLED |
| A2 | P2 | weekly-recalc's empty-run guard unpinned | FIXED: an empty run is a quiet success with no rpc; mutant red |
| A3 | P2 | the window (4) and today unpinned in weekly-recalc | FIXED: the rpc's `from` / `to` asserted; mutants red |
| A4 | P2 | the zero-window guard untested with a row on today | FIXED: zero and negative windows; mutant red |
| A5 | P2 | non-object day values only tested as a string | FIXED: every JSON type in u13; `m_typeany` KILLED |
| A6 | P3 | the size boundary and `skipped_weeks > 1` untested | FIXED: u8 (a mid-size week twice); `m_weekthr` / `m_skipone` KILLED |
| A7 | P3 | `loadBounds` accepted an unasked or duplicated user | FIXED: the chunk fails; two mutants red |
| A8 | P3 | the app's restore keeps every key and the 260 bound unstated | FIXED: stated in `schedule_completion.ts`'s header and the diagnose |
| B1 | P2 | no entry-id dedupe (the app keeps the last entry in a slot, the newest copy across slots) | FIXED: `mealEntriesOfCloudRows` + `normLoggedAt`; fixture scenario D (the pre-fold port fails it); tie rule stated |
| B2 | P2 | parity compared only kcal / protein | FIXED: carbs / fat / fiber and every average on both sides; fiber mutant red |
| B3 | P2 | weekly-report's failed reads untested | FIXED: `weeklyNutritionReadsOf`; three mutants red |
| B4 | P2 | `getNutritionHistory` range unbounded (millions of day objects) | FIXED: `MAX_JUDGED_DAYS` 3653, `judged_from`; two mutants red |
| B5 | P3 | the card said "Not judged yet" on a failed read and labelled a cached pre-4c percent "of judged days" | FIXED: "Not available" / "(earlier rule)"; mutants red |
| B6 | P3 | protein-gap read `protein_grams` / the snapshot and a raw sum | FIXED: today's `target_history` entry and the restore's entries; four mutants red |
| C1 | P2 | the chunk window came from the last user | FIXED: mixed-date chunk test; mutant red |
| C2 | P2 | the veto asks' template ids unpinned | FIXED: asserted; mutant red |
| C3 | P2 | the failed-read summary unpinned | FIXED: handler test; two mutants red |
| C4 | P2 | yesterday and `p_quarter` from the real clock (the test clock equalled it) | FIXED: test clock in 2031; two mutants red |
| C5 | P2 | rest from the snapshot survived | FIXED: index test; mutant red |
| C6 | P2 | the 56-day floor unpinned | FIXED: a 60-day-old last workout; mutant red |
| C7 | P3 | `loadDayVetoes` unwrapped although the header said "never throws" | FIXED: `safely("vetoes")`; a failed veto read silences every user; mutant red |

## Delta seat (fresh, context-blind, detached worktree at `72000726`)

14 mutants on the fold, 4 survived. It confirmed by reading the 195 redesign (no cast can raise; 260 read, 261
skipped; non-array manifests take `ELSE false`), the card predicates against the real report shape, and that
`loadBounds` fails closed.

| # | Sev | Finding | Outcome |
|---|---|---|---|
| D1 | P2 | one entry id on two dates untested | FIXED in 2305bf3d: fixture scenario E, both sides; mutant red |
| D2 | P2 | the `logged_at` fraction padding untested | FIXED: scenario E + `normLoggedAt` cases; mutant red |
| D3 | P2 | protein-gap: a target with no row today untested | FIXED: `proteinGapDecisionOf`; mutant red |
| D4 | P2 | `weeklyNutritionReadsOf` with no profile row untested | FIXED: test; mutant red |
| D5 | P3 | getNutritionHistory read from `date_from` while judging from the floor | FIXED: the read starts at the floor; mutant red |
| D6 | P3 | morning-alert ended `success` when every veto read failed | FIXED: a whole failed facts read ends the row `failed`; mutants red |

## Mutants after the folds

Every fold mutant is in the diagnose (`4c7e1a`: "Fold mutations", "Hermes fold mutations"), all red; SQL B1-B28 and
the seats' S / m mutants KILLED in the docker rehearsal.

## Tuning entry
- **2026-12-02** - blast-radius catastrophic - 27 findings; 0 false_alarm; tuning: a port that matches the app on
  every rule it names can still miss a rule the app applies on the way IN (the restore's entry-id dedupe, the
  history merge's future-date drop): give each seat the app's RESTORE path, not only the reader, and ask "what does
  the phone hold after a restore of these exact rows?". Second: a test whose clock equals the real date cannot see a
  real-clock mutant; put every handler test clock in a distant year.
