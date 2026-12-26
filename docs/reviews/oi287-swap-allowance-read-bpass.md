---
reviewed_at: 2026-12-08T21:16:06+05:30
staged_against: 53d3cf2a1
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 9
verdict: accepted
verdict_note: two context-blind Sonnet seats on the CI-green head 53d3cf2a1 (PR 487). The read-only seat ran lenses 1-5, 7 and 8; the mutation seat ran lens 6 with 98 mutants in a throwaway copy. No P0, P1 or P2. Every P3 was folded in this branch; finding 2 needs no code change.
---

# Code Review (B-pass): oi287-swap-allowance-read (PR 487)

The batch covers the five web observations of 2026-12-08:
- the swap count per device (OI-287), via a read-only mode of `consume-day-swap`;
- the Home calendar swap mark;
- the done card's minutes and exercise count;
- DONE as the tap target for the workout card.

Plan record: `docs/plan-reviews/oi287-swap-allowance-read.md` (4 rounds, converged).

## Finding 1 — P3 — writer_reader_drift (inserted lines)
- **file:line:** `docs/sot_registry.yaml` (concept `day_swap_allowance` and the engine row): prose cites `recordSwap (confirmed :66)` and `day_swap_allowance.dart :64-76`.
- **claim:** `recordSwap` moved from line 66 to line 77 (span 77-90). The `line_range:` for this file is the `1-9999` sentinel, so no gate sees the prose cite.
- **verification:** `grep -n "Future<DayAllowance> recordSwap" lib/core/services/day_swap/day_swap_allowance.dart` prints 77.
- **status:** accepted, fixed: three cites repointed to `:77` / `:77-90`.

## Finding 2 — P3 — design residue (informational)
- **file:line:** `lib/core/services/day_swap/day_swap_allowance.dart:263-268`
- **claim:** a swap whose consume call never reached the server is given back by the next read, because an unlisted week reads 0.
- **verification:** read the lines; the test "a stored week the server does not list reads 0" covers it.
- **status:** false_alarm as a defect. This is the plan's recorded "server wins both ways" decision. The server still enforces the limit at every consume, and the function's doc comment states it.

## Findings 3-9 — P3 — guard_without_its_mirror (mutation survivors)
All eight realistic survivors were killed by new tests. The mutants were re-run on the worktree, each file restored after its run. Each reddened exactly the intended test:

| Mutant | Change | New test (file) |
|---|---|---|
| A7 | throttle `<` to `<=` | "the resume window ends at exactly two minutes" (`test/contracts/day_swap_allowance_writer_to_reader_test.dart`) |
| B12b | past stored weeks kept in the merge | "a past stored week is dropped by a read, also when nothing else changed" |
| B17 | `changed` ignores the dropped past week | same test (revision bump) |
| B16a | `same()` ignores `pro` | "a tier-only change writes" |
| B16b | `same()` ignores `limit` | "a limit-only change writes" |
| B29 | consume `limit < 1` to `< 0` | "a consume reply with a limit below 1 writes nothing" |
| C2 | resume trigger loses its `_liveUserId == null` guard | "no live user: a resume sends no read" (`test/sync/day_swap_allowance_restore_triggers_test.dart`) |
| U18 | not-done count prefers the logged count | "a not-done day with exercises counts the plan, never the logged count" (`test/core/done_day_numbers_test.dart`) |

- **B10** (`|| _consumesInFlight > 0` after the read) is redundant with the gen check, because `recordSwap` bumps `_mutationGen` before it starts a consume. It is kept and documented in a comment at the line. Status: accepted.
- **B1** (the allowance's owner-null early return) is shadowed by the `userBox` try/catch, which also returns. There is no behaviour difference, so it is equivalent. Status: false_alarm.
- **D2, D8, D11** (`read_mode.ts` type guards that a later check also enforces) are equivalent mutants. Status: false_alarm.

## Checked clean (summary of the seats' evidence)
- **Lens 2:** the read call goes through `callFunction(spendsQuotaPerCall: true)`. On error: a 400 is silent, other statuses go to `recordNonFatal`, and `finally` clears the in-flight flag.
- **Lens 3:** `day_swap_allowance.dart` is at platform tier (`docs/blast_radius.yaml`), `supabase/functions/**` is at platform, and the record says platform.
- **Lens 4:** no credential-shaped literals.
- **Lens 5:** every `unawaited(...)` wraps a function that cannot throw or that has a telemetry sink.
- **Lens 7:**
  - the read is filtered to the caller's `user_id` and the `day_swap` key on the service-role client;
  - it calls no `consume_quota`;
  - a read request that also carries `week_start` spends nothing.
- **Lens 8:** at the IST Monday boundary, `currentWeekWindowIso` is inclusive (`gte`). A `used` above the limit reads 0 left. Home, Train and the receipt count the same list.
- **Mutation seat totals:** 98 mutants, 84 killed before the fold. All 8 realistic survivors are killed after it.

## Founder triage notes
None needed: no P0, P1 or P2, and every P3 is folded or recorded above.

## Tuning entry
- **2026-12-08** - blast-radius platform - 9 findings; 4 false_alarm (B1, D2, D8, D11 are equivalent mutants; finding 2 is a recorded decision, counted with them); tuning: none. The mutation seat ran in a throwaway `git archive` copy with its own git repo. This avoided the shared-worktree hazard and cost nothing in setup.
