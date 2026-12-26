---
reviewed_at: 2026-12-24T08:58:00+05:30
staged_against: d76ca545f
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, blast_radius_mismatch, guard_without_its_mirror, moved_prose, inserted_lines]
findings_count: 7
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16); every finding is terminal, GitHub's checks were green on the reviewed branch head 916cfc635 (PR 629)
---

# Code Review - d76ca545f (OI-720 WardRailBox)

Result: 0 P0, 0 P1, 1 P2, 6 P3. The widget, its four callers' geometry/colours, the registry ranges and the tests are sound; the scan has holes and two doc statements are unsupported.

## Finding 1 - P2 - guard_without_its_mirror
- **file:line:** test/widgets/ward_rail_box_test.dart:72 (regex `\bBorder(?:Directional|\.symmetric)?\(`)
- **claim:** the scan does not read `Border.only(...)`, the usual way to write a one-sided or two-sided border. A lib file with `BoxDecoration(borderRadius: ..., border: Border.only(top: BorderSide(color: red), left: BorderSide(color: green, width: 3)))` passes the scan. The wardroom CLAUDE.md row says "a scan ... fails on one", the plan lists only "a border built outside the BoxDecoration and a side of width 0" as unseen.
- **verification:** mutant M1 (new `lib/zz_mut1.dart` with that decoration): `ward_rail_box_test.dart` stays 7/7 green. A direct call of `twoColouredRoundedBorders` on it returns `[]`. Flutter 3.41.4 `box_border.dart:681-716` throws for it.
- **suggested-fix:** match `Border\.(?:only|symmetric|fromBorderSide)?` / add `.only`, add a case to the finder-check list.
- **status:** false_alarm. Flutter 3.41.4 has no `Border.only`: `box_border.dart` defines `Border(`, `.fromBorderSide`, `.symmetric`, `.all` and `BorderDirectional(` (lines 435, 443, 455, 466, 807). The mutant file does not compile; the scan reads text, so it stayed green. The scan reads the three spellings that can hold two colours.

## Finding 2 - P3 - guard_without_its_mirror
- **file:line:** test/widgets/ward_rail_box_test.dart:60-93; docs/plans/oi720-rail-box.md ("Tests", scan bullet)
- **claim:** a `border:` held in a variable or const (`border: _rail`) is not seen (the plan says so), and `lib/` has 43 `Border(` sites. Mutant M3 (`const _rail = Border(top: red, left: green 3); BoxDecoration(borderRadius: .., border: _rail)`) stays green. Acknowledged, not a false statement; noted because the CLAUDE.md row and the OI close text ("fails on the next one") state it without the limits.
- **status:** fixed: the Wardroom row, the closing text of the OI, the diagnose document and the scan's own comment say that a border held in a variable is not seen.

## Finding 3 - P3 - scan false positive
- **file:line:** test/widgets/ward_rail_box_test.dart:55-58, 85-91
- **claim:** a side with `style: BorderStyle.none` and another colour is flagged (probe `NONE-STYLE` returned `[{a, b}]`; mutant M5 in lib turned the scan red). Flutter ignores such a side (`_distinctVisibleColors`, then `paintNonUniformBorder`), so it is a legal box. A commented-out box inside `/* */` is flagged too (probe `BLOCK`). Fails loudly, so harmless; the plan names only "width 0" as unseen.
- **status:** fixed: a side with `BorderStyle.none` and a box inside `/* */` are left out; each has a case and a mutant (red).

## Finding 4 - P3 - widget edge
- **file:line:** lib/shared/widgets/wardroom/ward_rail_box.dart:45
- **claim:** `padding + EdgeInsets.only(left: railWidth - 1)` is negative for `railWidth < 1` when `padding.left < 1 - railWidth`; the Container then fails `padding.isNonNegative` (container.dart:272). Probe: `railWidth: 0`, no padding: assertion; with `padding: all(4)` and rail 0 or 0.5: no error. No caller passes under 1 (3, 3, 3, 2 or 1). A constructor assert and a doc line would say it.
- **status:** fixed: the constructor asserts `railWidth >= 1`, the doc line says why; a test and a mutant (red).

## Finding 5 - P3 - test coverage
- **file:line:** test/widgets/ward_rail_box_test.dart:195-205 (notifications test)
- **claim:** the task asks about a read (faded) notification; no test pumps `read: true`. Mutant M2 (`opacity: item.read ? 1.0 : 1.0`) leaves the file 7/7 green and no other test file names the screen with opacity. The Opacity line is untouched by the diff, so behaviour is unchanged; the gap is old but the caller's refactor sits under it.
- **status:** fixed: the notifications test draws a read one too and reads the three strengths; two mutants (red).

## Finding 6 - P3 - docs, unsupported statement
- **file:line:** docs/diagnoses/2026-12-24-rail-box-two-colour-border-with-radius-7a20c5.md (impact_analysis); docs/plans/oi720-rail-box.md ("What a user sees")
- **claim:** "A notification's category cell no longer pokes out past [the corners]". In `notifications_screen.dart:327-340` the Row has the default centre cross axis and the cell is `vertical: 14` padding plus its label (one or two lines of 8 px text, about 38-48 px), while the row is at least about 62 px (12 + 17 + 4 + 17 + 12): the cell never reaches a corner, with or without the clip (arithmetic, not a render). The statement is the only stated user-visible gain for the clip on notifications; I could not find a case where it holds.
- **suggested-fix:** drop it or say the clip only matters for content that overflows.
- **status:** fixed: the sentence is out of the plan and of the diagnose document; the plan says what the clip is for.

## Finding 7 - P3 - visual
- **file:line:** lib/shared/widgets/wardroom/ward_rail_box.dart:51-57
- **claim:** the rail strip spans the full height including the top and bottom hairline rows, so in the first `railWidth` px the rail colour is solid to the top and bottom edge; the old border mitred the left side against the translucent top and bottom lines. A 1-2 px difference at the corners of the banners (and a 1 px narrowing at the rounded corner). The plan says content is "to the pixel"; the corners of the rail are not claimed identical. Not a defect.
- **status:** accepted as it is, and said: the plan and the diagnose document name the 1 to 2 px at two corners.

## C1 notes (no finding)
Tight, loose and unbounded (horizontal scroll) all size correctly (probe: 22x20 unbounded, 100x50 loose, 800x600 tight-ish). Radius 0, rail 1, rail 8 over radius 2: no error. Tap on the rail strip reaches an outer GestureDetector, a tap on the inner content reaches the inner one. The rail covers the hairline and fill, ClipRRect clips both.

## Founder triage notes
Dispositions by the author, 2026-12-24: 1 false alarm (finding 1, checked in the SDK), 5 fixed, 1 accepted and written down. Five mutants of the fixes, all red. The seat's open items: the full suite and the gates ran on GitHub for 916cfc635 (17 checks, all green); the merge brought nothing under the widget's folder, the Plan screen or the notifications screen.

## Tuning entry
- **2026-12-24** - blast-radius account - 7 findings; 1 false_alarm (a constructor Flutter does not have: a mutant of a text scan must also compile, or it proves nothing); tuning: none (lens idea of the seat: a scan that reads source text must be run against every constructor spelling of the thing it scans, not only the one in the file it replaces).

## Seat notes
C1 WardRailBox: ok except F4 (rail < 1, no padding asserts); layout/clip/hit/radius 0/rail 1 verified by probe.
C2 callers: geometry equals the old border (inset = padding + rail); colours identical to the old code for all four; notification gold rail 2, normal transparent 1 (same pixels as old line2 left); read/unread Opacity untouched; no taps or semantics added or removed. Differences: round corners now (intended), rail corner (F7), clip (F6).
C3 tests: 7/7 green in the seat (about 2 s of test time, 70 s with pub get); no zone or font dependence found (pixel test reads colours only; banner tests use the app theme as before). The Plan-screen test is a source pin, not a render. Mutants (mine, numbered):
 - M1 lib/zz_mut1.dart with Border.only two colours + radius: file green (survived) -> F1.
 - M2 notifications_screen.dart `item.read ? 0.6 : 1.0` -> `1.0 : 1.0`: file green (survived) -> F5.
 - M3 lib/zz_mut3.dart border held in a const: green (survived) -> F2.
 - M4 ward_rail_box.dart `bottom: 0` -> `bottom: 1`: 1 red (caught).
 - M5 lib/zz_mut5.dart `BorderStyle.none` side: 1 red (false positive) -> F3.
 Also ran green in the seat: streak_warning_banner_clock_test (6), subscription_expiry_banner_test (10), subscription_expiry_banner_behavioral_test (4), purchase_expiry_banner_mode_none_test (4), purchase_literal_inventory_test (27).
C4 docs: sot_registry plan_screen ranges 584-599 -> 578-593 are right (text at 578 is `notifier.setAnswer('diet_preference'`, shift -6 matches the hunk); no other registry cite of the four files; "13 of 13" tests = 7 + 6 correct; 36 exports correct (grep -c = 36); 23 mutants = 8+9+1+5 matches; writer/reader lines match. False/unsupported: F6 only.

### Not done
- No render of a device or a real screen; no check of the Plan screen error line painted (source pin only).
- Not run: the full suite, analyze, the other tests that read the four files' source (diet_plan_*, onboarding_*; only the five listed above ran).
- Gate scripts (pre-commit loop, sot parity gate, blast radius) not run.
- No check that docs/diagnoses/INDEX.md lines are right (untracked local build).
- Seat copy is at 916cfc635 (merge head), not d76ca545f; the diff of lib/ between them was not compared (the merge only adds main).
