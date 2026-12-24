# OI-720: a rounded box with a rail in a second colour, drawn once

Date: 2026-12-24. Tier `account` (one line of the onboarding Plan screen). Display only: no data, no sync, no words change. No switch: a debug build stops reporting an error, a release build gets the round corners the design has.

**One sentence.** Four places give a box round corners and a left rail in another colour through one `BoxDecoration`, which Flutter refuses on every paint of a debug build; one widget draws the rail as a child instead.

## What exists (read at `63a6b8728`)
- `streak_warning_banner.dart:48`, `subscription_expiry_banner.dart:45`, `plan_screen.dart:316` (`_errorBanner`), `notifications_screen.dart:318` (an important notification only): `borderRadius` with a `Border` whose left side has another colour. `Border.paint` allows a radius only when all visible sides share one colour (and none of them has the width 0); in a debug build it throws, in a release build it draws the border with square corners over a rounded fill.
- Not affected (one colour in two widths, or some sides without a line): `ward_radio_row.dart:36`, `quote_card.dart:26`, the sheets of `media_picker.dart`, `scan_meal_section.dart`, `exercise_picker_sheet.dart`, the three paywall bodies, `flush_card.dart` (OBS-10).
- `test/widgets/streak_warning_banner_clock_test.dart` allows that one report (`kKnownPaintReport`).

## Change
`WardRailBox` (`lib/shared/widgets/wardroom/ward_rail_box.dart`, exported by the barrel): a clipped stack of the box (fill, 1 px line in one colour, radius) and a strip of `railWidth` on its left edge. The content is inset by `railWidth - 1` more on the left, so it stands to the pixel where the old border put it. The four places use it with their old colours; a normal notification passes no rail colour, because its see-through line drawn twice would show stronger on the left. The exception in the streak test goes.

## Tests (each mutated once)
- The inner rect equals the one of the old border, for rails of 1, 2 and 3 px; the strip covers the left edge from top to bottom.
- The expiry banner in both kinds, an important beside a normal notification, the streak banner: no report on paint; only the important one has the gold rail.
- Each caller's fill, line, rail and corner: read from the drawn box for the two banners and the notifications; the Plan screen's error line, which shows only after a failed finish, is pinned as written.
- A scan of `lib/`: no `BoxDecoration` with a radius and a `Border(` of two colours. It reads each side's colour wherever it stands, counts a side held in a variable as its own colour, and passes one colour in two widths. It compares text: two names for one colour would be flagged. A border built outside the `BoxDecoration` and a side of width 0 are not seen.
- The painted pixels: the rail over line and fill, a round corner, no second line without a rail colour.

## What a user sees
The corners of the four boxes are round now (2 px; 6 px on a notification, where the 2 px gold rail follows the corner and so narrows over its first and last pixels). No text, colour, size or tap target changes. The rail runs over the ends of the top and bottom line; the old border met them at a slant, a difference of 1 to 2 px at two corners. The box now clips what stands in it to its corners: content that does not fit is cut at the edge (in a debug build with Flutter's yellow stripe). No caller has such content today.
