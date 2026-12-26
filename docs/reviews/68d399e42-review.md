---
reviewed_at: 2026-12-27T04:00:39+05:30
staged_against: 68d399e4220e0d0afd1a7520ea3f603329363fe1
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, blast_radius_mismatch, guard_without_its_mirror, moved_prose, inserted_lines, test_green_for_the_wrong_reason]
findings_count: 6
verdict: accepted
verdict_note: accepted by the author under the founder's delegation of 2026-12-16; all six findings answered
---

# Code Review — own-fonts (b30f3d57c..68d399e42)

No P0 or P1. The product code is right on every point I could measure with the real files; what I found is test gaps (4 breaks of the type file and 3 more stay green) and a few wrong figures in prose.

## Finding 1 — P2 — test_green_for_the_wrong_reason
- **file:line:** lib/core/theme/typography.dart:42-56 (`_fraunces`), :57-72 (`_dmSans`), :73-90 (`_mono`); test/core/app_fonts_test.dart:57-127
- **claim:** The batch's central promise "sizes, weights, spacing and colours do not change" (plan §2) and "every `AppTypography` style names its family" is pinned by NO test. `app_fonts_test` checks the theme's seed styles (`dmSansFamily`/`frauncesFamily`), the files, and a `copyWith` width; never `AppTypography.h1/body/mono/...` themselves. Four breaks of the type file stay green (7/7 tests pass each).
- **verification:** in my own copy, one break at a time, `flutter test test/core/app_fonts_test.dart`: (a) `_fraunces` `fontFamily: fraunces` -> `dmSans` (every serif headline drawn in DM Sans): green. (b) `_mono` drop `letterSpacing: letterSpacing`: green. (c) `_dmSans` drop `fontWeight: fontWeight` (every base weight lost): green. (d) `_fraunces` drop `fontFeatures: tabularFigures`: green. I read the diff of typography.dart line by line against b30f3d57c: it is byte-equal outside the `GoogleFonts.getFont(` -> `TextStyle(fontFamily:` swap, so there is no bug today; the guard is missing, not the fix.
- **suggested-fix:** a test that walks the named styles (`display, h1, h2, h3, body, bodySm, mono, monoXs, numeric, buttonLabel, displayItalicAccent, titleM, titleS, bodyL, bodyM`) and pins `(fontFamily, fontSize, fontWeight, letterSpacing, height)` per style, with the family per builder (`_fraunces` -> Fraunces, ...).
- **status:** fixed: the fifteen styles are pinned by family, size, weight, spacing, slant, figures and colour. The four breaks are red.

## Finding 2 — P3 — guard_without_its_mirror
- **file:line:** scripts/check_no_raw_google_fonts.dart:24 (`Directory('lib')`); test/contracts/no_raw_google_fonts_test.dart:41-59
- **claim:** The new planted-file test plants only `lib/core/theme/typography.dart`. A gate narrowed to `lib/core` still passes both tests, and lib/ holds no violation today, so the narrowing is invisible.
- **verification:** break `Directory('lib')` -> `Directory('lib/core')`, run `test/contracts/no_raw_google_fonts_test.dart`: 2/2 green.
- **suggested-fix:** plant a second file under `lib/features/x/y.dart` (and `lib/shared/...`) in the same test and expect exit 1.
- **status:** fixed: a second file is planted under `lib/features/`. The break is red.

## Finding 3 — P3 — test_green_for_the_wrong_reason
- **file:line:** lib/features/train/widgets/day_swap_row_trailing.dart:84-85; lib/features/train/screens/train/week_rows.dart:312 (`height: tight ? null : 48`); test/widgets/ward_whole_words_test.dart (last test)
- **claim:** The week's row is a fixed 48 high unless `textRoomIsTight`. Two lines of `h3` 14 (Fraunces line height 1.233, from hhea 1956/-510 of 2000) are 34.5 high at 1.0 and 45.9 at 1.33 (the 360 phone's limit; 40.8 at 1.18 for 320): they fit, as the record says (round 1 #6). But nothing measures it, and `maxLines: 2` -> `3` (three lines = 52 > 48, a RenderFlex overflow in the real row) stays green: the test only expects `_lines == 2` for a name that needs two. The same file keeps `_sizeOf` without `math.min(.., box.maxWidth)` green (3rd break; harmless: the child is at most `maxWidth/scale` wide).
- **verification:** breaks run on `test/widgets/ward_whole_words_test.dart`: `maxLines: 3` -> 10/10 green; `_sizeOf` without min -> 10/10 green. Hhea numbers read from assets/fonts/Fraunces-SemiBold.ttf with python3.
- **suggested-fix:** a test with the real files that pumps the week's row (or `DaySwapNameCell` in a `SizedBox(height: 48)`) with a three-word name at 320 wide, text 1.18, and expects no overflow and the cell's text `didExceedMaxLines` false/true as intended.
- **status:** fixed: the cell is measured with the real letters at the largest text for which the row keeps its 48. Three lines are red. `math.min` in `_sizeOf` changes nothing (the reviewer says so too) and stays as a guard.

## Finding 4 — P3 — blast_radius_mismatch
- **file:line:** lib/features/home/widgets/today_workout_card.dart:248-258 (`maxLines: 3` at :251); docs/plans/own-fonts.md §2
- **claim:** The plan says the title "may take three lines there: 'FULL BODY + CORE' was cut after two". True for a 360 phone at text 1.0 (316 wide). With the real files, "FULL BODY + CORE" is still cut with an ellipsis at 3 lines on a 320 phone (276 wide) at text 1.3, and a hyphenated name ("FULL-BODY STRENGTH A", not a name the plan engine makes today) at 316 and 296 wide at 1.0. No overflow exception in 6 states (plain, rest+next, done, in progress, mode, volume) x 3 widths x 2 scales x 13 names. It is better than the base (2 lines), so not a regression; the plan's sentence is only true for 360 at 1.0.
- **verification:** probe test with `FontLoader` over the 21 files, `TodayWorkoutCard` in widths 316/296/276 x text 1.0/1.3, `RenderParagraph.didExceedMaxLines`: 42 hits, all "FULL-BODY STRENGTH A" or "FULL BODY + CORE" at 276/1.3. (Probe deleted.)
- **suggested-fix:** say "at 360 and text 1.0" in the plan, or let the title go to four lines when `textRoomIsTight`.
- **status:** fixed: four lines where `textRoomIsTight`; the test draws 320 wide with text 1.3. A hyphenated name is made by no plan.

## Finding 5 — P3 — blast_radius_mismatch
- **file:line:** vercel.json:7-12
- **claim:** The 30-day `public, max-age=2592000` on `/assets/assets/fonts/*` is on unversioned names (`DMSans-Bold.ttf`). A corrected or re-cut font keeps the old bytes in browsers and the CDN for up to 30 days (Flutter's service worker adds its own copy); no `immutable`, no fingerprint. No test or gate reads this header (the only test that opens vercel.json is `confirm_web_redirect_test.dart`; removing the whole `headers` block breaks nothing).
- **verification:** `grep -rln vercel.json test scripts .github`; read vercel.json and `scripts/vercel_build.sh` (plain `flutter build web --release`, no hashing of assets).
- **suggested-fix:** either a shorter max-age, or one line in the plan that a font change needs a new file name; and a three-line test that vercel.json holds the header.
- **status:** fixed: the plan says that a changed font file needs a new name, and a test holds the rule and its folder.

## Finding 6 — P3 — moved_prose / inserted_lines
- **file:line:** docs/plans/own-fonts.md §2 ("twenty-one test files import it"); lib/shared/widgets/wardroom/CLAUDE.md:83; lib/shared/widgets/wardroom/wardroom.dart:69-70; docs/diagnoses/2026-12-27-fonts-fetched-at-run-time-b7e05d.md (reader line); docs/playbook/common-pitfalls.md:111-118,257
- **claim:** (a) 20 test files `import 'package:google_fonts'`; the 21st hit of grep is the planted string inside `no_raw_google_fonts_test.dart:57`. (b) wardroom/CLAUDE.md:83 still says "39 export lines (recounted 2026-12-25 with grep -c '^export')"; the barrel now has 40 (base 39, +1 here); the new export is also out of order (`ward_whole_words` before `ward_unit_toggle`). (c) the diagnosis cites reader `app_theme.dart:19`; `AppTheme.dark` is at :18. (d) common-pitfalls item 1 and the row at :257 keep present-tense "The repo bundles no fonts / pubspec has no `fonts:` section / no .ttf in the tree" under a "History since OI-773" note; both are now false as written, the note rescues them only for a reader who reads it.
- **verification:** `grep -rlE "^import 'package:google_fonts" test | wc -l` = 20; `grep -c '^export' wardroom.dart` = 40 (base 39); `grep -n "ThemeData dark" lib/core/theme/app_theme.dart` = 18.
- **suggested-fix:** fix the three numbers; shorten the two pitfall bodies to one past-tense line each.
- **status:** fixed: the figures, the order of the exports, the line of the diagnosis, and both pitfalls stand in the past tense.

## Triage

All six are right and answered in the same branch. No fault in the product but the title at 320 with large text, which is repaired.

## Seat notes

H1 — pubspec fonts and assets: PASS with Finding 5. 21 TTFs; each file's sha256 is found in google_fonts 8.1.0's own tables and under the SAME weight/slant variant as its name and its pubspec entry (python3 over `google_fonts_parts/*.dart`); OS/2 weight and italic bit read from every file equal the pubspec entry; weights asked in lib/: w400-w900 only (no w100-w300, `FontWeight.bold` is 700); italic asked only on Fraunces and DM Sans (DM Sans has no italic file: slanted, as before); JetBrains Mono w900 shows as 800. Size 1,619,964 bytes = 1.6 MB; gzip -9 per file 868,774 = 0.9 MB, as the plan says. All platforms get the same files (a `fonts:` entry is not split by platform); the three OFL texts are listed as assets. Glyph check: DM Sans and Fraunces have the rupee sign, JetBrains Mono has not (as the plan says); Fraunces has no arrows (up, down, right) and no tick or star: the system's font steps in, as before (same files).
H2 — typography.dart / app_theme.dart: PASS. `git diff` shows only the import, the three constants, the doc comment, and `GoogleFonts.getFont('X', ...)` -> `TextStyle(fontFamily: X, ...)` with the identical argument list in three builders and two seed helpers; no `height` was added anywhere (null stays null); `app_theme.dart` is not in the diff. Material's own weights (w500 title/label slots) now draw the real 500 instead of a smeared 400: the intended change. The missing guard is Finding 1.
H3 — app_licences.dart / main.dart: PASS. `LicenseRegistry.addLicense(appLicences)` stands where the inline closure stood (same place in `main`, before `runZonedGuarded`); `appLicences` is lazy (runs when the licence page opens), loads 4 assets listed in pubspec, so a missing file would be a build error, not a runtime one. Remark (not a finding): the stream stops at its first throw, as the single entry did before.
H4 — ward_whole_words.dart: PASS. Probes with real and test letters: width 0 (breaks per letter, no exception), 0.0001 wide (half size), unbounded (Row, horizontal scroll: scale 1), IntrinsicWidth, tight 5 high, a WidgetSpan in the text (also baseline-aligned, also in a baseline Row: no assert), centred multi-line text in a tight box stays centred when shrunk (second line at x 45-75 of 120), relayout on a new text and on text 1.3 (heights 15, 24, 31 as expected), a 3,967-width sweep (60..330 step 0.173, text 1.0/1.3/0.85, fontSize 21.3, letterSpacing -0.3) with no broken word wherever the 0.5 floor allows it. Paint, hit test and `applyPaintTransform` use the same matrix; baseline and dry baseline scale. 
H5 — fixed boxes with bold DM Sans/Fraunces text: PASS for what I measured, partial. Measured with the real files: `TodayWorkoutCard` (6 states x 13 names x widths 316/296/276 x text 1.0/1.3: no overflow exception; cut names in Finding 4), `LogActionRow` at 316/296/276 x 1.0/1.3/1.6 (no exception; HYDRATION shrinks to 83.2 wide at 276 = about 9.2 px type, as its neighbour does). Week's row: by arithmetic from the real line height (Finding 3). Fixed-width text cells I read: compass_tools_sheet:219 (92), ward_session_row:48 (36), preview_workout:354 (24), hold_chip_group:330 (38), subscription_section:249 (92), history_day_sheet:123 (76), workout_log_confirm_card:855 (52): all JetBrains Mono (width is the same in every weight, tested); schedule_template_diff:193 (56) holds "Wed 23" in DM Sans w800 at 11, about 40 wide; exercise_card:1423 (32) holds a one- or two-digit Fraunces number. I did not render every screen.
H6 — gate and tests: PASS with Finding 2. Gate pattern `package:google_fonts/|\bGoogleFonts\b` over `lib/**/*.dart` finds nothing now; the planted test spawns the real gate in a temp dir (3 cases, red/green as asserted). The 20 files that still import the package are tests/helpers only; `google_fonts` is a `dev_dependency` and `pubspec.lock` says "direct dev", so the release plugin list does not carry it. `test/goldens/wardroom/*` still warm the package; no `fontFamily` string assertion elsewhere in test/ expects the old `DMSans_*` names (grep).
H7 — plan reviews: PASS with Findings 3 and 4. Round 1: #1 licences function + test reading its output: in code (app_licences.dart, app_fonts_test); #2 picker test looks at each name: `RegExp('DM ?Sans')` in 8 places, 6/6 green; #3 statements: corrected in CLAUDE.md:217 and :132, process-invariants-detail, wardroom/CLAUDE.md, directory-structure, speech_input_lifecycle, responsive_picker_builder comments; the pitfalls file only got history notes (Finding 6d); #4 centred title: min width kept when scale is 1 (test), and centred when shrunk (my probe); #6 two tight places: by reasoning (Finding 3). Round 2: #3 the width where shrinking begins is looped (96..200 step 0.37 at fontSize 23.7), layout before layout (dry layout and dry baseline asserted); #4 half-size floor in code and tested; #8 three lines in code, tested at 360/1.0 only (Finding 4). No new hole opened by an answer except the narrower claim in Finding 4.
H8 — breaks (8 run, 7 green, none of them in the diagnosis list): 
1. `_fraunces` family -> dmSans: app_fonts_test 7/7 GREEN.
2. `_mono` without letterSpacing: app_fonts_test 7/7 GREEN.
3. `_dmSans` without fontWeight: app_fonts_test 7/7 GREEN.
4. `_fraunces` without tabularFigures: app_fonts_test 7/7 GREEN.
5. gate reads `lib/core` only: no_raw_google_fonts_test 2/2 GREEN.
6. `DaySwapNameCell` `maxLines: 3`: ward_whole_words_test 10/10 GREEN.
7. `_sizeOf` without `math.min`: ward_whole_words_test 10/10 GREEN (equivalent in practice).
8. vercel.json `headers` block removed: no test file reads it (grep); not run.
All restored (diff against HEAD clean for the four touched files).
H9 — false statements: Finding 6 (a-d); Finding 4 (plan sentence). Checked and right: 21 files / 1.6 MB / 0.9 MB compressed; "same files the package fetched, each by checksum"; italic range; `pubspec` line 142 cite; `typography.dart:57` cite for `_dmSans`; sot_registry `typography_canonical_source` text and the `main.dart` 126-139 cite (net line shift 0 above it); gate index line (generated). The record's front matter has no `bpass` field yet (expected before this review is accepted).

Not done
- No `flutter build` of an APK or a web bundle: "what ships" in H1 is read from pubspec and the files, not from a build output; the web first-paint wait and the Flutter service worker's handling of the 21 files are not measured.
- No test run outside the four allowed files and my two probes (14 of 20 runs used); `plate_attribution_surface_test` and the other contract tests the diagnosis names ("nothing registered", etc.) were not run, and the "17/24 tests" counts in the diagnosis are not re-counted.
- Screens other than Home's card, the log row and the week's row were not rendered at 320/360 with text 1.3; the sweep for fixed boxes was by reading the sites, not a full scan of lib/.
- Hindi/other scripts and the Roboto fetch on the web were not tested (no network).
- The week's row was not rendered (needs providers); its fit is arithmetic.

## Tuning entry
- **2026-12-27** - blast-radius account - 6 findings; 0 false_alarm; tuning: none (a type-file change needs one test per builder that pins family, size, weight and spacing, so the next batch that touches a style builder has a guard; no skill table change).
