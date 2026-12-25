# The weekly report's line about the week before is written by the code (OI-754)

Branch `weekly-report-line-by-code` · tier L (Edge Function `weekly-report`) · execution mode: inline · diagnose `c754a9`

## 1. What is wrong, for a person

Since 2026-12-25 23:31 IST a PRO user's weekly report holds two numbers of the 7 days before: planned sessions completed and average protein. The rule is that nobody compares the two weeks: a week off is no failure. In one of four live reports the model did it all the same: "Protein intake trending down", and "Stabilize protein intake at 100g", where 100 g was last week's average and no target. The same report left the earlier sessions out. No number was wrong.

And the headline, whose date the model is only asked to copy, came as "25 December" without the weekday in two of the four, and in reports about empty accounts on the same evening as "Sunday 25 December" (it was a Friday) and "25 May".

## 2. Facts (read 2026-12-26, `main` at 97b7b1752)

| # | Fact | Where |
|---|---|---|
| F1 | Both earlier numbers go into the model's data, in brackets behind this week's, with one rule sentence that asks it to give them and not to judge | `weekly-report/index.ts`, `week_before.ts`, `nutrition_block.ts` |
| F2 | The model's answer is stored and sent as it is, in `summary`; nothing after it reads or changes the text | `index.ts` |
| F3 | The app draws `summary` as plain text with its line breaks | `lib/features/profile/screens/reports_screen.dart` (`_buildAiReportResult`), `weekly_report_card.dart` |
| F4 | The numbers themselves are the app's own rules over 14 dates, tested against 400 seeded fortnights | `week_before_test.ts` |

## 3. The change

The model is told nothing about the 7 days before. When it has answered, the code puts one line into the text, right after the line about nutrition, the last one of the week's verdict:

> — The 7 days before: 3 of 4 planned sessions, 96g protein a day over 5 complete days.

With one of the two numbers the line holds that one; without a number there is no line, as today. When the model wrote no line about nutrition, the line stands before the closing one. The headline is the code's too: a first line that begins with "Sunday brief" gets the right date.

What the model does not know it cannot judge, take for a target or leave out. The rule sentence goes, and the Volume line says "no earlier week to compare with" again, which is true again.

**Weighed and not taken:** a sharper sentence to the model (it was clear, and one report in four broke it; every wording would need its own live test, on every change of the model); a check of the finished text for forbidden words with a second try (costs a call, and the list of words is never complete).

What stays: how the numbers are made, the 14 dates, the limits (3 complete days in both weeks, no earlier number after a break or in the user's first two weeks), the free and PRO gates, the stored row.

## 4. Tests

`week_before_test.ts`: the line with both, one and no number; its place after the nutrition line in the live text of 2026-12-25 and with other signs before the word; without that line; a text of one line; the headline with each wrong form seen live, and what must stay untouched; in `index.ts`, that the prompt holds nothing about the earlier week and that both lines go in after the answer and before the row is stored.
**Breaks:** 17 in a copy, each alone, all caught (two only after their tests were sharpened).

## 5. Order of the live step

1. Two reviews, the code review, GitHub green, merge.
2. The founder's go for the deploy of `weekly-report`; `main` merged first; package from `main`.
3. After it: the four live reports again (`memory/tools/weekly_report_check.py`, test accounts that delete themselves; one of them with meals, so OI-752 must be live first). To read: the line stands once, word for word as the code makes it; the rest of the text names no number of the earlier week; the headline has the right day.
4. Way back: the archive of v66, on the founder's word.
