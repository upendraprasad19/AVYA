---
reviewed_at: 2026-12-22T00:05:00+05:30
staged_against: 351b5b118 (base c7fb17573)
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, unawaited_no_error_sink, guard_without_its_mirror, blast_radius_mismatch]
findings_count: 4
verdict: pending
---

# Code Review — 351b5b118 (AS2c, PR 591)

## Finding 1 — P2 — guard_without_its_mirror
- **file:line:** lib/features/profile/screens/captains_log_screen.dart:33-41 (`_tellHome`, `_told`)
- **claim:** `_told` is set on the FIRST non-null log of an opening, with whatever is known then. An entry that is `failed` or `needsMore` at that moment and `known` later in the same opening (the TRY AGAIN button, `retryCaptainsLog`; or a log written while the screen is open) is never marked `read`. The user has seen it in the log; Home then announces "Your logs now show: <it>" at the next look on a day with no whole look yet. A true entry, but "new" is false for something the user just read. Same when `opened()` hits a closed guard (restore marker not set) at that one call: it is not retried.
- **input:** weight entry `failed` at open; tap TRY AGAIN; it shows; leave; next day `check()` sees weightDirection known with no map entry, announces it.
- **verification:** read code only, NOT run. A mutant that sets `_told` only once something is known went red in test/home/captains_log_news_slot_test.dart "the log tells Home what is on it, once an opening…" so that test pins the current one-shot on a no-known log; no test covers a log that gains an entry while open.
- **suggested-fix:** call `opened()` again when the known set grows (listen on the log), keep "once" for an unchanged set.
- **status:** fixed. The screen keeps the set of entries Home was told of in this opening and tells it of any new one; a call Home could not take (`opened` now answers whether it could store) is made again with the next change. Test: the retry that brings a second entry back, a refused call, the same entries again (7 breaks, all red).

## Finding 2 — P3 — writer_reader_drift (docs)
- **file:line:** lib/features/profile/services/progress_photo_index.dart:28, lib/features/profile/providers/goal_reached_provider.dart:35, lib/features/profile/CLAUDE.md (photo-index row "a Hive `put` shows in the box only after its disk write"), test/contracts/progress_photo_index_writer_to_reader_test.dart:97
- **claim:** the diff corrects the claim in `.claude/skills/code-review/SKILL.md:93` ("a Hive 2.2.3 put is readable at once"), which is TRUE (box_impl.dart:82-93 `_writeFrames` -> keystore.dart:184-203 `beginTransaction` inserts into the store before the await). Four other live places still state the false version. The skill file's own correction is fine; the repo now contradicts itself.
- **verification:** `grep -rn "shows in the box only"` hit all four; read box_impl.dart and keystore.dart in hive-2.2.3.
- **suggested-fix:** correct or annotate the four; note those queues are then redundant but harmless.
- **status:** fixed. The four statements are corrected; the photo index keeps its queue, for the reason that holds: its revision moves only after the awaited put.

## Finding 3 — P3 — function_exception_swallow
- **file:line:** lib/features/profile/providers/captains_log_news_provider.dart:93 (`if (!stored.readable) return _show(const [])`) and the catch at :100-106
- **claim:** after an exception in `_guarded` the state is left as it was (a card of yesterday can stay on screen across midnight); the unreadable-box branch is not pinned: mutant M1 below survives.
- **verification:** ran M1, all 15 tests green.
- **status:** fixed. A failed look and an unreadable map now clear the card. Test over both; the seat's mutant is red.

## Finding 4 — P3 — blast_radius / docs
- **file:line:** docs/sot_registry.yaml (concept of `_buildTodayRow`, method text "DayDetailSheet getter (line 532)")
- **claim:** the text names line 532; on base the getter was already at 554 and is now at 558. Pre-existing, not caused by this diff; the diff's line_range shifts are right (+4 after the hunk at 536, +2 between 49 and 536; I mapped all 6 structured home_screen.dart cites; none is a bare `line:`). The `524-527` MeasurementDueSlot range did not cover the mount line (530 now, 528 on base) before the diff either.
- **status:** fixed. Both stale lines of the registry point at the right place.

## Founder triage notes

Pending: the delta pass on the fixes.

## Tuning entry
- **2026-12-22** - blast-radius platform - 4 findings (1 P2, 3 P3); 0 false_alarm; tuning: none (a candidate: for a "told once" call, ask whether the set it tells can grow while the screen is open).

## Seat notes

### Results
- C1: guard OK on all paths (flag, `ref.mounted`, token incl. `<anon>`, owner, marker with caught read). Account switch A-B-A rebuilds, empties state, resets `_lookedOn`; the token embeds the Hive owner so `_owner` at build is right (authUserIdTokenProvider). Sign-out empties the card at once. A rebuild during a call is impossible (all synchronous). After an exception the state is stale (F3). Hive put readable at once: TRUE (box_impl.dart:82-93, keystore.dart:184-203, read).
- C2: card cannot be false for restore cases: first look needs the marker (set only in `_settleRestoreMarker`, sync_service.dart:2227-2236, after a succeeded restore; the tick bump follows) and a non-null log; the slot looks again on tick, resume, first frame. False "new" remains: F1, and the plan's stated limit (food/weight restore failure). Twice: no (day string, `read`). Midnight: stays until a check/markRead; day_rollover_service.dart:202 bumps the tick (not run to confirm it fires at midnight in the foreground: UNVERIFIED).
- C3: no provider write in build; listen callback and post-frame callback guarded by `mounted`; lifecycle listener disposed; two taps harmless (idempotent mark, double `go`). Route exists (app_router.dart:566). Mutant M3: swapping markRead and `GoRouter.of` stays green (harmless in fact: no rebuild between them, so the comment "the router first" is not pinned and not needed). X with a closed guard (marker momentarily false) does nothing silently: UNVERIFIED whether `_liveUserId` can be null on a token refresh.
- C4: nothing a user sees differs from base except `opened()`; build body unchanged. Late/failed-first log: F1.
- C5: flag OFF: Home adds no child (conditional element), no provider of this landing is created (slot not mounted; screen asks the flag before `ref.read`); route answers /profile. Flag toggled OFF while the slot is mounted: card stays until Home rebuilds and a tap only navigates (debug panel only; P3, not filed).
- C6: copy true for any set; titles are upper case in code and lower-cased: "protein by meal", "food logging", "usual foods", "weight direction", "training days": read as plain words, no proper nouns or acronyms lost. Wardroom voice OK ("NEW IN YOUR CAPTAIN'S LOG").
- C7: food_search_unknown_values_test: the new wait loops up to 50 x 80 ms until the sheet is gone, then the original `expect(findsNothing)` still runs, so a sheet that never pops still fails; cannot hide a failure. Mutants (exact edits, in my copy):
  1. provider.dart `if (!stored.readable) return _show(const []);` -> `return;` : SURVIVED (captains_log_announced_behavioral_test.dart, 15 green).
  2. screen `_tellHome`: return before `_told = true` when no entry is known : RED (1 test, "the log tells Home what is on it…").
  3. slot onTap: `notifier.markRead();` before `final router = GoRouter.of(context);` : SURVIVED (8 green).
- C8: sot_registry new concept and +4/+2 shifts correct (F4 pre-existing stale text); blast_radius rows, naming, ship-dark entry, both CLAUDE.md rows present (diffstat; contents skimmed, not line-by-line); SKILL.md correction is true, but F2. Repository pattern: notifier reads Hive through `CaptainsLogAnnounced` (a service, as in GoalReachedSeen), no setState for shared state, fonts via AppTypography, IST via `istDateStr(nowWall())`.

### Not done
- No full-suite run, no analyze, no device check; only 2 targeted test files run (3 mutants, one fewer than the 6 allowed).
- F1 reproduced by reading, not by a test run.
- docs/blast_radius.yaml, naming_conventions, ship-dark yaml, athlete-state.md, functionality-flow.md, train-detail.md, open_issues.md, both CLAUDE.md: read by diffstat only, not checked line by line.
- Midnight foreground tick and `_liveUserId` null case unverified (above).
