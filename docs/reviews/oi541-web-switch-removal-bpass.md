---
reviewed_at: 2026-12-02T12:22:29+05:30
staged_against: c6b3f3b1 (three-dot diff origin/main...HEAD, CI green on that head)
blast_radius: platform
reviewer: claude-sonnet-via-skill (two fresh seats, context-blind, read-only)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 5
verdict: accepted
verdict_note: no finding in the code; two doc items fixed, three informational; the founder was not asked to triage (standing permission 2026-12-01, programme step 8)
---

# Code Review (B-pass) - OI-541, PR #391

Seat A: the production code and the identity claim ("no behaviour change on any device": boot order, `migrationBox` open state, native vs web, `kIsWeb`, every caller of the changed functions). Seat B: the evidence and the docs (every removed or rewritten test and what still carries its protection, vacuity of the new pins, every changed registry cite re-opened by text, leftover mentions of the switch, the board move). Both ran read-only; seat A ran the test file (25 passed) and `dart analyze` on the four touched files.

Recorded decisions quoted in both briefs (pre-launch, the founder's two live-web checks passed 2026-12-01, native delete stays, OI-526's other gaps are step 9, no diagnose doc by design). No finding reverses one.

## Finding 1 - P3 - function_exception_swallow (seat A, informational)
- **file:line:** removed `HiveUserSession.isWebWipeKillSwitchOn`; `supabase_service.dart:110` (the `disabled:` argument).
- **claim:** the one observable difference of the removal: the old code evaluated `disabled()` eagerly on every auth event, native included; before `HiveService.init` or with `migrationBox` closed it threw, was caught, returned false and reported `hive_user_session_web_wipe_switch_unreadable`. The new code is silent. Control flow is identical (false = fix on).
- **verification:** `git grep -n "web_wipe_switch_unreadable" -- lib test scripts supabase integration_test docs/blast_radius.yaml docs/sot_registry.yaml`: only the absence pin and history prose; `ErrorTelemetry.highPriorityOpTypes` does not list it.
- **status:** accepted, no change (the plan section 3 and the closed OI entry state the drop).

## Finding 2 - P3 - guard_without_its_mirror (seat A, informational)
- **file:line:** `test/contracts/hive_web_signout_wipe_behavioral_test.dart` absence pins.
- **claim:** a switch re-added under another name and key passes the two pins (they ban the four old tokens and the word `disabled`); a re-added switch that changes behaviour on another key is not caught by T5'.
- **status:** accepted, no change: the pins claim only "the old switch is gone", and are labelled presence-only; T5' / T9' are the behavioural half.

## Finding 3 - P3 - simplification (seat A, informational)
- **file:line:** `hive_user_session.dart:464`: `wipeInPlace` is now a one-use alias for `_isWeb`; T8 pins the literal.
- **status:** accepted, no change (the alias keeps the loop's two branches readable and T8 names it).

## Finding 4 - P3 - writer_reader_drift (seat B)
- **file:line:** `docs/audit/closed_issues.md` OI-541 entry, "Preconditions" paragraph.
- **claim:** the closed entry still said "The removal itself is not started."
- **verification:** `grep -n "removal itself is not started" docs/audit/closed_issues.md`.
- **status:** accepted, fixed ("The removal was done by this entry (see Outcome).").

## Finding 5 - P3 - blast_radius_mismatch / evidence (seat B)
- **file:line:** `docs/plan-reviews/oi541-web-switch-removal.md`.
- **claim:** the record carried no mutation evidence and no `bpass` fields (platform tier needs `bpass: accepted`; with no diagnose doc by design the record is where rule 21's mutation list belongs).
- **status:** accepted, fixed: the record lists the seven mutants (file, change, red test names; the first K7 was a load error and was redone as a compiling K7b) and carries `bpass: accepted` and `bpass_review`.

## Checked and clean
Seat A: both web states (no key, or a stored `true`) give `wipeInPlace = true` and the same reload; native short-circuited before the removed read and its delete branch is byte-identical (T4); `isWeb: kIsWeb` unchanged and pinned (T12); no writer of the key anywhere (the four `migrationBox.put` callers are migrators with their own keys); one non-test caller of each changed function; `auth_provider.dart:1162` and `main.dart:176` unchanged under `_sessionLock`; `highPriorityOpTypes` and every `scripts/`, `supabase/`, `integration_test/` consumer clean; `dart analyze` 0 warnings, no unused import. Seat B: every changed registry cite re-opened by TEXT against the new files (`hive_user_session.dart` 161, 450, 532, 315, 447, 491; `supabase_service.dart` 18-28, 173-238, 262, 301, 306, 382, 410), all equal to the base's text at the base's cite; no other cite of the three files needed to move (the rest are `1-9999`, rangeless or prose); the board move is append-only (13 lines added to `closed_issues.md`); the naming row, nested CLAUDE.md row, diagnose update note and programme row are accurate; no leftover mention of the switch outside history and the new pins; T5' goes red on the old code (the file-exists check), T9' goes red on the old code (the telemetry report), T8 breaks under `_isWeb && x` and `_isWeb || x`, the `disabled` pin is the only thing that catches a re-added `disabled: () => true` (T12 uses `contains`); secrets scan of the added lines clean.

## Founder triage notes
Not asked: the programme's standing permission covers a merge once the reviews pass. Nothing here needs the founder's eye.

## Tuning entry
- **2026-12-02** - blast-radius platform - 5 findings; 0 false_alarm; 0 in the code; tuning: none. A pure removal batch whose new tests were written and run first against the unchanged code, and whose plan took two review rounds, left the B-pass nothing but doc text; for a removal of a switch with no writer, one seat on the code identity claim and one on the evidence is enough.
