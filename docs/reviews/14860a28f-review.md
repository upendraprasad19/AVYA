---
reviewed_at: 2026-12-22T00:25:00+05:30
staged_against: 14860a28f (origin/main...HEAD of as2d1-health-days, PR 592)
blast_radius: feature
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, blast_radius_mismatch, guard_without_its_mirror]
findings_count: 5
verdict: accepted
---

# Code Review — PR 592, the Reports readiness line (OI-725)

## Finding 1 — P2 — guard_without_its_mirror
- **file:line:** lib/features/profile/widgets/readiness_trend_card.dart:67-69
- **claim:** Each square has `ValueKey('readiness-${c.date}')`. The old code had no keys. Two history rows with the same `date` give a duplicate-key `FlutterError` in debug and in tests. `readinessHistory()` (health_read_service.dart:98-108) takes every `readiness_*` key and trusts the `date` inside the row, so the key and the date can differ (a restore or hand-written row). The key exists only for the test.
- **verification:** I built `ReadinessTrendCard(history: [c, c], todayKey: '2026-12-21')` in a copy: "FlutterError: Duplicate keys found." Release builds strip the assert, so this is a debug and test crash, not a release one.
- **suggested-fix:** key by index (`ValueKey('readiness-$i')`), or de-duplicate by date in `readinessOfLastDays` (the line would also stop counting two rows of one day twice).
- **status:** fixed. The keys are gone; the test reads the squares themselves, and draws two rows with one date.

## Finding 2 — P3 — unmentioned layout change
- **file:line:** readiness_trend_card.dart:54 (`width: double.infinity`)
- **claim:** The old card sat in `Column([card, SizedBox])` with no width, so it shrank to its content and was centred. The new card is full width. This is likely better, but the diagnose doc says "display only" and does not mention it. No test sees it.
- **verification:** old `_buildReadinessTrend` (git show origin/main:reports_screen.dart ~l.581-640) against the new Container.
- **suggested-fix:** state it in the doc, or drop the width to stay byte-identical.
- **status:** stated in the diagnose doc. Full width is what the cards around it have.

## Finding 3 — P3 — mutants that live
- **file:line:** readiness_trend_card.dart:77-81 (`_colorOf`), :54 (`margin`)
- **claim:** Swapping red to green in `_colorOf` and removing the bottom margin both leave all 4 tests green. Colours and the gap are untested. The diagnose "mutation_proof" lists 7 mutants and all of those are caught, but it does not say colour is out of scope.
- **verification:** mutants m10 and m12 below.
- **suggested-fix:** assert one square's `BoxDecoration.color`, or say it is not covered.
- **status:** fixed for the colours: the test names all 14, and both colour mutants redden. The gap below the card stays untested, it is spacing only.

## Finding 4 — P3 — wrong line cite
- **file:line:** docs/diagnoses/2026-12-21-readiness-line-counts-check-ins-not-days-8c1f5e.md (`ist_handling`, line 445)
- **claim:** `istTodayStr()` is at reports_screen.dart:443, not 445.
- **verification:** `grep -n istTodayStr lib/features/profile/screens/reports_screen.dart`.
- **suggested-fix:** cite 443.
- **status:** fixed.

## Finding 5 — P3 — stale window after midnight
- **file:line:** reports_screen.dart:441-443
- **claim:** `todayKey` and the history are read inside `_buildContent`, once per build. With the screen open across IST midnight, the window stays on yesterday until something rebuilds it. The old code had no "today", so this is a new (small) staleness. `ref.watch` was never used for the history, so reactivity is unchanged.
- **verification:** read of both versions.
- **suggested-fix:** none needed; say so in the doc, or accept.
- **status:** stated in the diagnose doc. No change.

## Result lines
1. Old: the newest 30 rows, any date, and the strip came from the same rows. New: rows dated in the 30 IST days ending today, the strip is the newest 14 of those. 0 rows: no card (same as before). 1: "1 check-in" (old said "1 check-ins"). 3: "3 check-ins". 31 on 31 days: counts 30 (the oldest drops). Only older than 30 days: no card (old drew it). Broken date: left out (old counted it). Two rows of one day: both counted, and debug throws on the key (F1). Dated tomorrow: left out. After midnight, screen open: stale until rebuild (F5). Every number on the card is true for the window it states.
2. parseDayKey gives UTC calendar dates; `first = today - 29 days`, both ends included; the test pins days 0, 29 in and 30 out. The IST key comes from `istTodayStr()` and the dates are strings, so the device zone has no effect (New York gives the same window). OK.
3. The strip shows the newest 14 check-ins inside the same 30 days; they are a subset of what the line counts. It shows check-ins, not days, so a gap is not drawn. No untrue words. OK.
4. Moved: keys, text, colours, padding, spacing, 14/reverse, empty check all match. Not lost: ref.watch (none before), loading and error (not in this widget). Changed: width (F2), singular "check-in", keys (F1), empty means "none in 30 days" (intended), margin moved into the card (equal gap, none when empty). Unused import readiness.dart removed correctly.
5. Mutants on a copy (13 runs, 4 tests): m1 no upper bound RED (1 fail); m2 window 29 days RED (1); m3 31 days RED (3); m4 strip 13 RED (1); m5 singular flipped RED (1); m6 green counts yellow RED (2); m7 strip not reversed RED (1); m8 bad today returns all rows RED (1); m9 red counts green RED (2); m10 colour red to green SURVIVES; m11 empty check on whole history RED (1); m12 margin removed SURVIVES; m13 `$_days` to literal 30 equivalent.
6. grep of test/, docs/sot_registry.yaml and the CLAUDE.md files for `_buildReadinessTrend`, `_readinessColor`, `readinessHistory`, `last 30 days`: no other test or doc names the moved code. The registry rows at docs/sot_registry.yaml:14072-14079 are correct. The source-text test in the new file pins the mount.
7. The diagnose doc: line cite 445 is wrong (F4). Everything else I could check is true (4 tests, 7 mutants reported red; my 13 agree). "Display only" omits the width change (F2). OI-725 entry: its Surfaces and Fix shape match the code. Note that this branch also adds OI-724 to open_issues.md, which is another landing's entry.
8. Not needed: the per-square ValueKey (F1), the `width: double.infinity` unless wanted.

## Not done
- No device or visual check of the card (width, colours).
- Did not run the full Reports screen test folder or any other test file.
- Did not check that `dart run scripts/validate_diagnose_doc.dart` passes on the doc.

## Founder triage notes
Accepted by the author under the founder's delegation (2026-12-16): no P0 or P1, every finding fixed or stated. The reviewed commit was green on GitHub; the fixes land only on a green run of their own commit.

## Tuning entry
- **2026-12-22** - blast-radius feature - 5 findings; 0 false_alarm; tuning: none.
