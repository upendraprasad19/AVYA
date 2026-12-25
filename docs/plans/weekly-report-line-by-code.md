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
| F3 | The app draws `summary` as plain text with its line breaks | `lib/features/profile/screens/reports_screen.dart` (`_buildAiReportResult`), with the report's first and last day above it |
| F4 | The numbers themselves are the app's own rules over 14 dates, tested against 400 seeded fortnights | `week_before_test.ts` |

## 3. The change

The model is told nothing about the 7 days before, and no longer asked for a headline. The code writes both, in `weekly-report/own_lines.ts`, around the model's text, which stays as it is:

> Sunday brief — Saturday, 26 December. Stand to.
>
> *(the model's text, from the verdict to "Carry on.")*
>
> The 7 days before (13 to 19 December): 3 of 4 planned sessions completed, and 96g protein a day on average over 5 full days.

The line names its days, for the text above calls the report's own days "last week". "Completed", "on average" and "full days" (the app's word) keep it from being read as a target. With one of the two numbers it holds that one; without a number there is no line, as today. It stands at the end, for every reader at the same place, also after a worse week: a fact without a word about it.

A headline that the model writes all the same is taken off: the first lines, as long as they hold nothing but the words a headline is made of. A first line that says anything more (a promotion, a number) stays whole. The line about a promotion asks for it "in the closing" now, no longer "in the header or closing".

An answer of nothing but spaces counts as an empty one: the user gets "please try again", nothing is stored and the free report is not used up.

What the model does not know it cannot judge, take for a target or leave out. The rule sentence goes, and the Volume line says "no earlier week to compare with" again, which is true again.

**Weighed and not taken:** a sharper sentence to the model (it was clear, and one report in four broke it; every wording would need its own live test, on every change of the model); the line beside the one about nutrition and the date corrected inside the model's headline (the first draft: the search for the place and for the date failed on six and on five shapes that the first review tried, once with the loss of a promotion); a check of the finished text for forbidden words with a second try (costs a call, and the list of words is never complete).

What stays: that the brief is called "Sunday brief" on every day (it is its name); how the numbers are made, the 14 dates, the limits (3 complete days in both weeks, no earlier number after a break or in the user's first two weeks), the free and PRO gates, the stored row.

## 4. Tests

`own_lines_test.ts`: the headline's day on both sides of midnight IST; the line with both, one and no number, and its dates over the end of a month and a year; the model's text unchanged between the two; nine headlines of the model that go and seven first lines that stay; an answer without a report, and one that is no text. `week_before_test.ts`: the two numbers, and in `index.ts` that the prompt holds nothing about the earlier week or the date, and that both lines go in after the answer and before the row is stored.
**Breaks:** 28 in a copy, each alone, all caught. Before them the unbroken copy was run: the first time it was red itself, by an older test that looked for the exact text of the changed condition, and two breaks would have counted for nothing.

## 5. Order of the live step

1. Two reviews, the code review, GitHub green, merge.
2. The founder's go for the deploy of `weekly-report`; `main` merged first; package from `main`.
3. After it: the four live reports again (`memory/tools/weekly_report_check.py`, test accounts that delete themselves; one of them with meals, so OI-752 must be live first). To read: the headline once, with the right day; the line once, at the end, word for word as the code makes it; the rest of the text names no number of the earlier week.
4. Way back: the archive of v66, on the founder's word.

## 6. Reviews

**Plan review 1** (2026-12-26, with the first draft; 5 P2, 8 P3; `docs/plan-reviews/weekly-report-line-by-code.md`). Its simplest change was taken, and with it most of its points are gone: the code writes the whole headline and one line at a fixed place, instead of searching in the model's text.
