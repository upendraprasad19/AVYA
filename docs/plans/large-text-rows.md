# Rows that run past the edge with large system text (OI-363, OI-455, OI-687, OI-715, OI-716)

Status: v5 (both plan reviews and the code review answered, sections 6 to 8). Tier M (over 2 files; a recurrence class; `ai_coach` and the sign-in screen are account tier by path). App only: no server file, no stored value, no text changed. Execution: inline, one worktree (`large-text-rows`), one pull request; the per-screen tests are written by a helper in its own copies.

**In one sentence.** A row that cannot fit on a narrow phone with large text now puts its second part under the first, wraps its sentence or shrinks one fixed word; at the normal text size nothing moves but the six places of section 5.

## 1. What was measured
The app's own widget tests (279 files that pump a widget) were run once more with the app's real font files, at a forced screen width and text size, and every overflow report was collected with the file and line that drew it. A row that no test draws is not in the numbers: 170 of the 421 rows in `lib/` with a text or a widget that cannot give way. Each was read; 26 of them are too wide too by the fonts' own widths (table in section 3, last row), one of them at the NORMAL size on a 320-wide phone: the date on a badge of Profile (67 points of text in 57).

| Screen width, text size | Rows over the edge before |
|---|---|
| 360, normal | none in the phone app (the web dashboard's stat tile only) |
| 320, normal | 1: "change" in the LOG HYDRATION sheet (5 px) |
| 360, x1.3 | 4: the hydration card (17 px), Edit Profile's experience row (17), the diet plan's meal header (1), the YOUR FOODS strip (1, bottom) |
| 320, x1.3 | 14, among them the price on the PRO sheet (3.5) and the PR card's line (31) |
| 360, x2.0 | about 34 |
| 320, x2.0 | 40 to the right, 8 at the bottom |

A release build cuts what runs over, without a word. So the price, a meal's name or the button's label is simply gone.

## 2. The rule
1. **A label and its value or action at the two ends of a line:** `WardTwoEnds` (new Wardroom part). It is the old line while both fit; else the second part stands under the first. So a macro's numbers on the Nutrition tab, whose label was cut before to save them.
2. **A sentence or a name:** `Expanded` / `Flexible`, so it wraps. A sentence is never cut (bug class of OI-714).
3. **One word or number in a box of fixed size** (a chip, a button, a ring's figure, a week chip): `FittedBox(scaleDown)`. It shrinks as far as it must and not further. A sentence or a name never shrinks: a `WardChip` that holds one takes a second line (`wraps: true`: the used-up scans and audits, the workout's name in the day sheet).
4. **Several chips or buttons in a line:** `Wrap`.
5. **A row of more than two fixed parts** (a day of the week list, a food with its five numbers, a closed exercise card): one question, `textRoomIsTight` (`lib/core/utils/text_room.dart`: width under 270 points for each unit of text size), and then the numbers or buttons go under the name. No phone from 320 points up reaches it at the normal text size. A row with more fixed parts says how many points it needs: today's IN PROGRESS row of the week list 360, because on a narrower phone its chip left the workout's name little or no room at the normal size either.
6. **A button, a banner or a header of fixed height whose words may take two lines:** at least that height, not exactly it. A test names the seven buttons that stay in a box of fixed height, with their words: measured, they fit one line at 320 wide and x2.0.

7. **The title of a tab with the streak at its right:** `WardTitleWithBadge` (Home, Nutrition, Train). The title shrinks to its room and the streak grows with the text, so at x2.0 "Upendra" had 56 points beside a streak of 190. In the tight case of point 5 the streak stands under the title.

Point 5 reads the width of the screen, and a wide browser window as the 430 points the app's body has there (`kAppBodyMaxWidth`). A row in a narrower box than the screen says so with `needs` (the coach's previews: 300).

Why a `Wrap` and not Flutter's `OverflowBar` in 1: inside an `IntrinsicHeight` (the workout cards) an `OverflowBar` reports the height of one line and draws two.

Why the text size is asked for a SMALL size (`scale(10) / 10`): since Android 14 large text grows less than small text, so scaling a width of 270 would give a wrong answer.

## 3. What changes
| Part | Where |
|---|---|
| `WardTwoEnds` | Home's RECENT LOGS, the step counter of onboarding, body stats, a scanned product's serving size, the sleep rows of the readiness sheet, the macro rows of the Nutrition tab, the day sheet's date and workout, the two buttons of the prediction card, hydration card (header and total), diet plan (a meal's header), Journey card, exercise picker, template builder, hold chips, badges, nutrition history, the coach's suggested actions, weekly charts, Today's Meals (header and slot), hold roadmap, form and cues |
| wraps | the titles of the barcode, hydration and referral sheets, FREE PLAN, the LISTENING line, a goal in Edit Profile's list, PR card's line (OI-716), the trend chart's empty line, the forecast line, rest day sheet, goal and experience rows of Edit Profile, the title of a coach card, insights, the receipt's PERSONAL RECORDS, VIEW YOUR ROADMAP, the roadmap's finished line and a deployment's name with its weeks |
| shrinks | the preview of the next DELOAD hold, the words of Home's four quick actions, the meal pills of the barcode sheet ('Breakfast' broke in two at the NORMAL size on a 320-wide phone), FREE / PRO in Settings, the letter in the tab header, a two-digit set number, a phase's Roman number on the roadmap and in onboarding, the two words of a seal, an achievement's emoji, UPDATE PASSWORD, BACK on Reports, sign-in buttons, LOG FOOD, the price on the PRO sheet, `WardChip`, week chips and badges (`WardShrinkToBox`), REST DAY, the figures in the calorie ring and the cart score, the macro numbers, titles of the quick water sheet and the food sheet, the failed-photo tile |
| `Wrap` | MAYBE LATER and RESTORE on both PRO sheets, search filters, notification filters, the consent chips under a photo, headers of the warm-up and the collapsible sections, `LoggingToLine` (OI-687: one part for the coach-less AI card, the scan and the search) |
| grows by a line | the three buttons that lead to the PRO sheet (the roadmap, a workout preview, the phase sheet), both red and gold buttons of Delete Account, the three banners under the app's head (changes waiting, sync paused, slow connection), the head of Reports |
| tight layout | the first line of a day in the coach's three plan previews (one shared `DiffDayHeader`: at x2.0 the name it asks the user to confirm had 10 points), a day of the week list, a food of the AI card, the closed exercise card (OI-455), a saved meal (its calories and RE-LOG go below it), Profile's rows (a title may take two lines; LBS/IN and KG/CM stand under 'Units'), Profile's badges row (the badges get a line of their own), the card "Nutrition on target" on Reports (its sentence goes under the number), the headers of Home, Nutrition and Train (the streak goes under the title); the words of the bottom bar stand closer ("Nutrition" was 4 points wider than its fifth of a 320-wide phone from x1.3 on) |
| rows no test drew | wrap: VIEW WORKOUT CARD, AI COACH · INSIGHTS, SCROLL TO SELECT, UPLOAD SCREENSHOT, the two sources of the photo scan, MANAGE SUBSCRIPTION, the two links of the privacy dialog, the support address, the Phase 2 card, "n more to unlock", titles on Reports, the snack bar after a web payment; `Wrap`: the two chips when the plan is ready, PRO with CONFIRMING, source and BASELINE of a comparison, the three tiles of a promotion, the numbers of Reports; shrinks: the numbers of a scanned product, a tile of the weekly report, a badge and its date; tight layout: the Phase 2 preview, the labels under the four bars of Reports, the dose of a warm-up or finisher line |
| height grows | the strip of YOUR FOODS and YOUR EXERCISES (`ownItemsStripHeight`: 68 at the normal size) |

**OI-363** was closed in the code by `4d7b13` (`WardButton` shrinks its label); its two workarounds in the dialog tests go here.

**Not changed:** the web dashboard's tiles (a desktop page) and widgets no screen builds (`water_tracker.dart`, `food_item_tile.dart`, `day_card.dart`, `rest_timer.dart`, `rank_chip_full_width.dart`, `service_record_section.dart`, `profile_banner.dart`, the buttons of `WardInsightQuote`).

## 4. How it is proved
1. **Before and after, with the real fonts:** the same runs on the new code. At 320 and x2.0 one report is left, the framework's own snack bar button in the test's fallback font.
2. **Nothing moves at the normal text size:** the position and size of every text drawn by those tests at 360 wide, old against new.
3. **Rows no test draws:** listed from the source (every `Row` with a text that cannot give way), read one by one and worked out from the fonts' widths; the ones too wide are fixed and have a test now (eight of them only since the code review, section 8), the rest are named in the diagnosis with the reason.
4. **Regression tests:** one case per row, red on the old code; unit tests for the new helpers.
5. **A guard for the class:** a test that reads `lib/` and fails for a new `Row` that pushes two texts apart (a `Spacer`, an empty `Expanded`, `spaceBetween` and its two siblings) and lets neither give way, also when a text stands inside a box. The six rows that stay are named in it by file and parts, each with its reason. It cannot see children that come from a variable or a helper; it says so.
6. Breaks on a copy: each kind of answer of section 2 taken back once.

## 5. Risks and the way back
- **What moves at the normal text size, all of it wanted or under one point and a half:** (a) in Today's Meals the label and the time stand up to 1.1 px lower or higher than before, because a `Wrap` centres where the row used the baseline; (b) a badge's date on a 320-wide phone is no longer cut; (c) today's IN PROGRESS row on a phone narrower than 360 has two lines and shows the workout's name; (d) on a 320-wide phone the numbers of a macro stand under a label they would cut: WATER from the first glass on, PROTEIN from two digits, so two or three of the five rows have two lines there and the card is up to 15 px higher; at 360 and 412 nothing moves; (e) on a 320-wide phone the LOG HYDRATION sheet puts "change" under the chip URINE STATUS · NOT LOGGED, which pushed it 5 px past the edge, so the sheet is 21 px higher; (f) in the barcode sheet on such a phone 'Breakfast' no longer breaks in two.
- **A line that fitted by a hair now breaks earlier:** `WardTwoEnds` keeps 8 px between its parts where a `Spacer` allowed 0; Today's Meals asks for 4, else BREAKFAST with a late time and a four-digit number would break at 320, and so do the macros, whose "WATER 0 / 2800ml" fits a 320-wide phone exactly. In the day sheet a workout's name of about 39 letters goes under the date on a 412-wide phone. Point 2 of section 4 is run at 360 and at 320.
- **A shrunken label becomes small:** only single words and numbers shrink, and only at sizes where they were cut before.
- **The switch-ons change some of the same files** (the Journey card, Nutrition, Reports, the forecast line). The first three (`flip-goal-change-stamp`, `flip-one-forecast`, `flip-captains-log`) are reviewed and wait for a word of the founder, so this change goes first; tried out in a copy, the four together merge without a conflict. One row is left to them: "You've reached your goal weight!" in `weight_projection_callout.dart`, a file `flip-one-forecast` deletes and whose text a test holds until then.
- **Way back:** a revert of the one commit. No stored value, no switch: the old state is a defect at large text and the same picture at the normal size (but for a badge's date on a 320-wide phone, which is no longer cut).
- On a device: the main screens at the largest system text join the phone checks for the next app version.

## 6. Review 1 (needs-changes: no P0, no P1, five P2, four P3), answered in v3
| Finding | Answer |
|---|---|
| P2-1 the DELOAD preview chip was not covered | its words shrink to the chip |
| P2-2 `WardChip` shrank two sentences and a name | `wraps`, section 2 point 3 |
| P2-3 a macro's label got no width at x2.0 | `WardTwoEnds`, section 2 point 1 |
| P2-4 the IN PROGRESS row became tight too late | it says how much it needs, section 2 point 5 |
| P2-5 two rows of Today's Meals move at the normal size | gap 4, and the rest is said in section 5 |
| P3 the two privacy links had a tap area as wide as the dialog | `Flexible` |
| P3 three ways past the guard; one excepted row is reachable | the guard reads them now; the prediction card's row is changed |
| P3 rows missing from section 3 | added |
| P3 'Breakfast' and WORKOUT break inside the word | they shrink |
| P10, fixed heights that cut at x2.0 | section 2 point 6; the figures in three circles shrink (two more: review 2) |
| P5, a name with 10 points in the coach's previews | `DiffDayHeader` |
| P4, `WardShrinkToBox` under an `IntrinsicHeight` would throw | none is; the class says so |

## 7. Review 2 (needs-changes: no P0, no P1, three P2, eight P3), answered in v4
| Finding | Answer |
|---|---|
| P2-1 the test of a growing button stayed green without the fix | it asks for the button's own height; the four others are held by the new `test/contracts/fixed_height_button_guard_test.dart` |
| P2-2 'III' broke in two in its circle on the roadmap from x1.15, and in onboarding at x2.0 | both shrink |
| P2-3 on a 320-wide phone more macro rows take two lines than the plan said; two of them fitted exactly | gap 4, and section 5 says it; the test holds the shrinking and the gap |
| P3 `wraps` in the day sheet had no test; 340 was pinned at 320 only and is little at 340 | a name longer than a line; 360, pinned at 359 and 360 and by the row at 320 and 340 |
| P3 the other rows of the week list cut a name to about five letters at 320 and the normal size | an ellipsis, not a silent cut, and the same as today; named in the diagnosis |
| P3 the banner "changes waiting to sync" is 32 high and takes two lines from x1.4 | all three banners grow, and their sentences are no longer cut |
| P3 UPDATE PASSWORD | shrinks |
| P3 ways past the guard | its head and the diagnosis name what it cannot see |
| P3 a long name in the day sheet moves at 412; two sentences too strong | section 5; corrected |

**Found by the per-screen tests, after review 2** (`profile_screen_subscription_large_text_test.dart` and `reports_screen_large_text_test.dart` draw two screens that no test had drawn whole): Profile's units control, its badges row and the seal of the plan card, the head of Reports, and a saved meal's row. All five are in section 3.

## 8. Code review of `223f35c77` (one P2, ten P3, no false alarm), answered in v5
| Finding | Answer |
|---|---|
| P2 the card "Nutrition on target" on Reports still ran 41 px over at 320 and x2.0 | tight layout: the sentence under the number |
| P3 four tests say "does not fit on one line", which is so in the tests' wide font only | their comments say it |
| P3 eight fixes no test held | a case for each; two rows became small parts of their own so that a test can draw them (`AiCoachEyebrow`, `proActivatedSnackBar`) |
| P3 ways past the row guard | it reads an empty `Expanded` whose box holds a call (that found the brand line of Welcome: 240 of 276 points at x2.0, named in the guard); its head names the rest |
| P3 ways past the button guard | it reads `SizedBox.square`, tight `BoxConstraints` and `FilledButton.tonal` too; its head names the rest |
| P3 `textRoomIsTight` read the whole width of a browser window; a row in a sheet asked late | it counts at most 430; the coach's previews say 300 |
| P3 with TalkBack the badges row reads count, share, badges with large text | accepted: that is the order on the screen from top to bottom, and the total comes before its parts |
| P3 the PR card's line was not centred on its second line | centred, the weight chart's line too |
| P3 the streak left a tab's title a quarter of its size | `WardTitleWithBadge` |
| P3 "Nutrition" broke in the bottom bar at 320 from x1.3 on | the letters stand 0.7 closer |
| P3 a Profile row between the normal size and the tight one cut its title | a title may always take two lines |
