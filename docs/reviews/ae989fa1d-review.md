---
reviewed_at: 2026-12-16T19:10:00+05:30
staged_against: ae989fa1d (three-dot diff origin/main...HEAD, PR 538)
blast_radius: account
reviewer: claude-sonnet-via-skill (fresh subagent, read-only)
lens_set: [writer_reader_drift, guard_without_its_mirror, asserted_fixture_value, missing_input, unawaited_no_error_sink]
findings_count: 5
verdict: pending
verdict_note: advisory at account tier; every finding fixed in the next commit of this branch
---

# Code Review — ae989fa1d

## Finding 1 — P2 — missing_input / layout
- **file:line:** lib/features/train/screens/train/week_rows.dart (name Row, EX box, status box)
- **claim:** the 20 dp mark cannot shrink; with the real IN PROGRESS chip (about 116 dp with chevron) the cell can drop under 20 dp and the Row overflows; a FIXED 40 dp EX box also took 11 dp the old row did not.
- **verification:** checked in a widget test; confirmed (a fixed EX box overflowed an IN PROGRESS row at 360 dp).
- **status:** accepted — new `DaySwapNameCell` (a cell under 24 dp draws nothing), EX box now `minWidth: 30`, ⇅ slot exactly 32 dp.

## Finding 2 — P2 — asserted_fixture_value
- **claim:** the layout test used `Text('TODAY')` and not the real chip, so `name width > 40` passed by a wide margin and could not catch finding 1.
- **status:** accepted — the test now uses the real `DaySwapNameCell` and `DaySwapRowTrailing`. It uses fixed stand-ins of real-font widths because `flutter test` renders any Text in a wide fallback font (an own measurement of TODAY came out 74.5 dp against 54 on the phone: the author made that mistake first, the reviewer's estimate was the closer one).

## Finding 3 — P3 — stale docs
- **claim:** the `daySwapRowTrailingSlot` doc comment, `docs/architecture/train-detail.md` and the `day_swap_engine` registry row still described the MOVED chip and DONE-wins; no reader entry for the new mark.
- **status:** accepted — all three rewritten; a `DaySwapMovedMark` reader entry added (`is_swapped`).

## Finding 4 — P3 — guard_without_its_mirror
- **claim:** switch OFF or a date-less day renders no ⇅ slot, so those rows are 40 dp wider than dated rows.
- **status:** false_alarm — cosmetic only, no reader depends on it; the switch-OFF layout was already "no slot" before this change.

## Finding 5 — P3 — test blindness
- **claim:** the source pin matched only the exact `'⇄ MOVED'` literal; the 32 dp test used `find.byType(SizedBox).first`.
- **status:** accepted — the pin now matches any quoted string containing `MOVED` in `lib/features/train` and `lib/core/services/day_swap` (comments stripped); the slot test finds the SizedBox inside `DaySwapRowTrailing`.

## Lenses returned clean
writer_reader_drift (no other `movedTag` consumer in lib/test/supabase/scripts; `firstOrNull` fine on sdk ^3.11.1; date with no row and a swapped rest row both handled), unawaited_no_error_sink (nothing added), kill-switch consistency (`DaySwapMovedMark` does not read the switch, `DaySwapDragWrapper` never referenced the chip).

## Founder triage notes
Pending.

## Tuning entry
- **2026-12-16** - blast-radius account - 5 findings; 1 false_alarm; tuning: none (a reviewer's width estimate beat the author's `flutter test` measurement, which runs in a fallback font; the known class is in memory `feedback_measure_the_font_before_claiming_a_layout`).
