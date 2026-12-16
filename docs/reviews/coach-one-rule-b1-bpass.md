---
reviewed_at: 2026-12-16T19:50:26+05:30
staged_against: 99362ef55
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 4
verdict: accepted
verdict_note: accepted 2026-12-16 by the author under the founder's delegation in chat ("after the B pass, can you not take that decision"); every finding terminal (3 fixed and mutation-proven, 1 informational), CI green on 6c224fb5.
---

# Code Review — coach-one-rule-b1 (PR #540), B-pass

One fresh Sonnet seat with no conversation context ran over the three-dot diff `origin/main...99362ef55`
(44 files; CI green on that SHA, sweeps ran). It worked in its own isolated worktree and ran 16 mutants.
The fixes below land in one commit on top of 99362ef55.

## Finding 1 — P2 — writer_reader_drift (inserted-lines sub-check)
- **file:line:** docs/sot_registry.yaml, cites of `supabase/functions/streak-guardian/index.ts`, `lib/features/ai_coach/services/pattern_detector.dart`, `lib/features/train/services/coach_day_completion.dart`
- **claim:** these line cites were not remapped after the diff shifted their files. The `check_sot_registry_parity.dart` gate checks only that a range stays inside the file, so CI passed.
- **verification:** `git diff -U0 origin/main...99362ef55 -- supabase/functions/streak-guardian/index.ts` (hunks), then `sed -n 177,182p` (the old cite lands on comments).
- **suggested-fix:** remap every cite from the hunks.
- **status:** accepted (fixed). The author swept every structured `line_range:` / `line:` cite of every diffed file against main's registry through the hunks with a script. That found 27 stale cites, more than the 7 the seat listed:
  - 14 `subscription_service.dart` ranges were off by one after the import was added.
  - 2 `_weightTrendAlert` ranges were mis-set by the author to 227-277 and are now 218-268.
  - `coach_day_completion.dart` `offerTileIfPartial` moved from 264-340 to 275-351.
  - The `expiry-reminder` cites (62-90 moved to 63-91) and its inline preference read (128-133, already stale on main, now 146-150).
  - The five streak-guardian cites and `loggedNameForPlannedExercise` (now 111-123).

  Three cites written in prose (`:733`, `780` / `908`, `434`) were corrected by hand. One reader entry, `pattern_detector.dart` `_streakRisk` in `weekly_streak_counter`, was removed: it is a phantom now, because the card no longer reads `current_streak_weeks`. Its rule is the `streak_risk_rule` concept. Both gates still pass: `check_sot_registry_parity` and Gate 42.

## Finding 2 — P3 — guard_without_its_mirror
- **file:line:** supabase/functions/streak-guardian/index.ts:181-184
- **claim:** the 7-day rule has two guards: the database `.gte` and the `streakRiskEligible` filter after the paged read. In the handler test each guard covers for the other. The filter's removal survived every test.
- **verification:** remove `.filter(...)`, then run `deno test ... streak-guardian/index_test.ts`: 76 passed.
- **suggested-fix:** add a handler case whose fake ignores the `.gte`.
- **status:** accepted (fixed). `makeFake` takes an `ignoreFilter` predicate. The new case "the after-read streakRiskEligible filter alone keeps a 6-day streak out" was mutation-proven with the filter removed (match count 0): 1 of 77 red, then restored. A removed `.gte` was already caught by the Dart source pin in `streak_guardian_eligibility_test.dart`.

## Finding 3 — P3 — guard_without_its_mirror (pin-regex sub-check)
- **file:line:** test/contracts/days_until_expiry_parity_test.dart (group "expiry-reminder uses the one rule")
- **claim:** the pins were plain `contains` checks on the raw source, so a call that survived only inside a comment still passed.
- **verification:** `sed -n 40,60p` on the pre-fix file.
- **suggested-fix:** strip comments and anchor the declarations.
- **status:** accepted (fixed).
  - The source is now comment-stripped by a string-aware stripper, which has a test of its own.
  - `const daysLeft = daysUntilExpiryAt(endDate.getTime(), now.getTime());` and `const daysText = expiryDaysText(daysLeft);` must each appear exactly once.
  - Neither variable may be reassigned.
  - The message slot must read `${daysText}`, and the source may contain no `Math.round(`.

  Two mutants turned the new test red, and both files were restored:
  - the call kept only in a comment, with a hand-written `Math.floor` below it;
  - `daysText` built by hand, with the call in a trailing comment.

## Finding 4 — P3 — guard_without_its_mirror (equivalent mutant, informational)
- **file:line:** lib/core/services/day_swap/day_swap_rules.dart (`days > maxWeeksAhead * 7`)
- **claim:** the day difference is always a multiple of 7, because both dates are Mondays. So `> 56` and `> 57` behave the same, and the +56 / +63 fixture cases are the whole boundary. Not a defect.
- **verification:** mutant `> 56` to `> 57` survives, and it is equivalent.
- **status:** false_alarm (the seat itself says it is not a defect; no change).

## Lenses that returned clean (seat's evidence, summarised)
- **writer_reader_drift (rest):**
  - No code reads `current_streak_weeks` or `streakWeeks` in `streak-guardian/` any more. Fixtures that still carry the field are harmless.
  - No stale pins on the old push texts.
- **function_exception_swallow:** the diff adds no `functions.invoke`.
- **blast_radius_mismatch:** the tiers in `docs/blast_radius.yaml` match the record (platform).
- **secrets_in_tree:** none.
- **unawaited_no_error_sink:** the diff adds no `unawaited(` or `.then(`.
- **guard_without_its_mirror (rest):**
  - Dart `inDays` and TS `Math.trunc` plus `Math.max(0, …)` agree, and the `-0` case is pinned with `Object.is`.
  - DST has no effect, because both sides work on instants.
  - The horizon's today is `istTodayStr()`, and the Monday comes from `mondayOf`.
  - The server horizon test calls the real `validateWeekStart`.
  - `swapDays` and `preview` both check pair, then horizon, then any write or count.
  - The card's cheap gates run before the streak walk.
- **missing_input:** every fixture and test path exists. The 7 Dart files and 5 Deno files ran green.
- **asserted_fixture_value:** all expected values match both implementations: 13 expiry cases, 12 horizon cases, 15 partial-day cases and the streak fixture.

## Mutants run (seat)
16 mutants. 12 turned tests red. Of the 4 survivors, 3 are Findings 2 and 4, plus the Dart-side view of Finding 2 (the registry test keeps the import alone). Full table in the seat's report, kept in the session transcript.

## Founder triage notes
Founder delegated the accept decision to the author in chat on 2026-12-16. Accepted: findings 1-3 fixed (each mutation-proven), finding 4 false_alarm by the seat's own account; CI green on 6c224fb5 with the fixes.

## Tuning entry
- **2026-12-16** - blast-radius platform - 4 findings; 1 false_alarm (informational equivalent mutant); tuning: none to the lenses. The inserted-lines sub-check found 7 stale cites; the author's hunk-mapping sweep over main's registry found 27, plus one phantom reader. Run the sweep before dispatch, not after.
