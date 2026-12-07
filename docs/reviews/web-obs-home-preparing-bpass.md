---
reviewed_at: 2026-12-07T16:13:00+05:30
staged_against: 223b8dc76
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 4
verdict: accepted
---

# Code Review: web-obs-home-preparing (OI-646) at 223b8dc76

One fresh context-blind seat (read-only command list), on the committed three-dot diff `origin/main...HEAD` of the head that CI passed
(`land_pr --ci-only`: `result: ci-green`, `sweeps: ran`). No P0, P1 or P2. The seat said it did not open the registry line ranges; the
session did that part itself (below).

## Finding 1 - P3 - guard_without_its_mirror (order after the build)
- **file:line:** lib/shared/services/pro_phase_advance.dart (the `finally` of `_runAdvanceWith`) against `ensureProPhaseAfterRestore`
- **claim:** on the ensure path the signal ends inside `_runAdvanceWith`; the streak reckon and `bumpRestoreCompleted` run after it, so Home
  repaints at the end of the build and once more from the tick, and the streak chip can show the pre-reckon value for that moment.
- **verification:** read the order in `ensureProPhaseAfterRestore`.
- **status:** accepted as stated; cosmetic and self-healing. Written into OI-647 item (6).

## Finding 2 - P3 - style
- **file:line:** lib/shared/services/pro_phase_advance.dart (end of `_runAdvanceWith`)
- **claim:** a stray blank line between the `finally` block and the closing brace.
- **status:** fixed in the commit that carries this review.

## Finding 3 - P3 - home_today_slot semantics
- **file:line:** lib/features/home/services/home_today_slot.dart
- **claim:** `building` wins even when today's row exists and is completed: the done card is replaced by the preparing card for the build.
- **status:** no change. A build runs only when the phase is expired, that is when today is past `plan_end`; a row for today in the old
  window is the rare case, and its phase number is not committed yet. The code comment and the plan state the choice.

## Finding 4 - P3 - a lapsed PRO user during a build
- **file:line:** lib/features/home/widgets/home_phase_slot_card.dart
- **claim:** `preparing` maps to the PRO card whatever `isPro` says, so a user whose PRO lapses mid-build sees "preparing" until the build
  ends, then the free card.
- **status:** no change; the build that is running is theirs, and the free card follows at its end.

## Checked by the seat and found sound
The raise sits directly before the `try`, after guards that neither await nor throw; every exit after it passes the `finally`; the key is
read once, the count cannot go negative; the re-indented body was compared line by line and no statement changed. The tick never fires
during a widget build on any caller. The provider removes its listener on dispose and answers false in an account-swap window. The plan
provider's listener is the false edge only and is re-registered on rebuild. For `building == false` the slot rule equals the old rule for
every (row, expired, PRO) combination. The provider tests mutate the stored row between edges, so they fail without the watches; the test
that derives a Monday from the real clock does not depend on the weekday.

One statement of the seat is NOT relied on: it read the lock as still held when the plan provider rebuilds at the false edge. The rebuild
is scheduled, and plan review round 4 traced the lock as released by then; the diagnose doc and OI-647 keep the stricter reading (the repair
can start at the end of a failed build).

## Checked by the session (the seat did not)
- Registry line ranges (inserted-lines sub-check): all 64 `line_range` entries of the five edited lib files were recomputed from a line map
  of each file (old line to the same line's new number) and re-read by script against the method names; the five entries whose prose
  `method:` text does not literally appear in their range are prose rows that never named a symbol, unchanged in content.
- `check_sot_registry_parity`, `check_bug_class_numbers_unique` (197 / 197) and the context budget pass on the head.

## Founder triage notes
None needed: no finding above P3.

## Tuning entry
- **2026-12-07** - blast-radius account - 4 findings; 0 false_alarm; tuning: none. One seat finished in under two minutes and skipped the registry sub-check it was asked for; the brief should ask for the registry spot-check FIRST, before the code questions, when the diff shifts lines in registered files.
