---
reviewed_at: 2026-12-26T01:54:55+05:30
staged_against: fbf68c77caffed71fbbb84c559b7ebf0063e5732
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, clock_zone_dependence, prompt_contradiction, doc_drift, alert_noise, word_loss, test_observability]
findings_count: 7
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16); every finding is answered and GitHub was green on the reviewed commit
---

# Code Review — weekly-report: the code writes the headline and the line about the 7 days before (OI-754)

Base 97b7b17522519a33e003b477d9c063d178a2e489, head fbf68c77caffed71fbbb84c559b7ebf0063e5732. Counts: P0 0, P1 0, P2 0, P3 7. Unbroken state: `deno test` 80 passed (UTC and TZ=America/New_York), `deno check index.ts` clean, four Dart contract files (lifetime meter, canonical target, server text snapshot paths, coach one-rule registry) all passed. No finding blocks the merge; F1 and F2 are the ones worth a fix before the deploy.

## Finding 1 — P3 — guard_without_its_mirror
- **file:line:** supabase/functions/weekly-report/own_lines.ts:59, supabase/functions/weekly-report/index.ts:608-613
- **claim:** `withOwnLines` returns a non-string unchanged, and the handler's empty guard is `report.summary === ""`. A JSON answer whose `summary` is missing, null, a number or a list (`{}`, `{"top_wins":[]}`) therefore gets no headline and no 502: the row is stored, the free user's one lifetime report is consumed (consume_quota, index.ts:695), and the app shows a card with no text (reports_screen.dart:743 reads `summary ?? ''`). That is the plan's harm (a) for one more shape of "no report in it"; the plan lists "a JSON answer with an empty summary" only. `own_lines_test.ts` pins "left alone" for undefined/null/12/["a"]/{a:1} as the wanted result, so the handler consequence was not looked at.
- **verification:** ran `withOwnLines(undefined, "H", "B")` (returns undefined) in my script; read index.ts:586-613 (`report = JSON.parse(...)`, no shape check) and :695. Not a regression (the same row was stored before), so P3.
- **suggested-fix:** in the handler, a `typeof report.summary !== "string"` goes to `emptyAnswer()` before the insert, next to the `=== ""` test; add the one source pin and one handler-free test of a helper that says "no report" for every non-string.
- **status:** fixed: `withOwnLines` gives "" for everything that is no text, so the handler sends "please try again" before the row and the count; tested for five shapes.

## Finding 2 — P3 — word_loss
- **file:line:** supabase/functions/weekly-report/own_lines.ts:41-52
- **claim:** `isHeadline` drops any leading line whose words are all headline names or fillers (`to the of for`, digits), when one of them is a day/month/brief word. So a first line that carries a real count is lost: "Sunday: 3 of 4", "Sun 3 of 4" with nothing after (kept only if another word like "sessions" follows), "May 3 of 4", "Mon 2 of 3" then "Tue 1 of 1" (both lines go), "Dec 2026", "Friday". The plan (section 3) says "3 of 4" stays; it does so only with no day/month word beside it. Likelihood is low (the prompt starts with "LAST WEEK VERDICT", sessions lines start with "Sessions:"), but the loss is silent and of a number.
- **verification:** `~/.deno/bin/deno run --allow-read k2.ts` (my 37 texts, oracle = every word of the input is in the output unless it sits in a stripped leading line): lost words for "Sunday: 3 of 4\nCarry on.", "Mon 2 of 3\nTue 1 of 1\nCarry on.", "May 3 of 4\nSessions fine.", "Dec 2026\n\n\nVerdict", "Friday\nSessions: 3", "Sat\n3\nof 4" (the "sat" goes), "Thu 4th\nWed\nTue\nverdict".
- **suggested-fix:** a line that has the pattern `\d+ of \d+` (a count) is never a headline; or take "of" out of the fillers unless it sits between a number and a month word.
- **status:** fixed: a line that holds a count (`3 of 4`) is never a headline; three lines of the finding are test cases now. A line of only a day or a date still goes: it says nothing the headline above it does not.

## Finding 3 — P3 — writer_reader_drift (model's own headline kept)
- **file:line:** supabase/functions/weekly-report/own_lines.ts:46-52, own_lines_test.ts "a first line that says anything more stays whole"
- **claim:** A model headline that shares its line with more text is kept whole: "Sunday brief — Saturday, 26 December. Stand to. Sessions: 3 of 4." gets the code's headline above it, so the report holds two headlines, the model's with a date the model chose (the exact harm (b) the change is for). Deliberate (the test pins it, the plan trades it for never losing words), and unlikely once the prompt says "No header line". Listed so the trade is on record, not as a defect.
- **verification:** k2.ts text 6: output starts with the code's headline and still holds the model's "Sunday brief — Saturday, 26 December" line.
- **suggested-fix:** none required; if wanted, strip a leading "Sunday brief — <date>. Stand to." prefix only when it is followed by more text (the exact shape the old prompt asked for).
- **status:** accepted: words of the model are never thrown away for a tidier look; the plan now says so.

## Finding 4 — P3 — prompt_contradiction
- **file:line:** supabase/functions/weekly-report/index.ts:437, :448; supabase/functions/weekly-report/plateau_tone.ts:13
- **claim:** (a) "No header line: the app puts the date above your text." is not what happens: the app draws the ISO period (`2026-12-20 to 2026-12-26`, reports_screen.dart:~795) and the CODE puts the headline into the text. The model is told something untrue about who writes what (harmless today). (b) The CLOSING list still offers "Stand to." and the code's headline ends in "Stand to.": a report can say it twice, top and bottom. (c) TONE_CEREMONIAL now says "Acknowledge it in the closing" while CLOSING is one of three fixed phrases; with "header" gone the promotion has no line the format provides for it (before: header or closing). Unchanged in kind for MIRROR ("ask one pointed question at the close"), but the change made CEREMONIAL's case sharper.
- **verification:** read index.ts:430-460 and plateau_tone.ts:12-16; k2.ts shows the code's headline always present; no test reads the model's closing.
- **suggested-fix:** say "The headline is added for you" instead of naming the app; take "Stand to." out of the closing list or accept the repeat; let CEREMONIAL say "acknowledge it in a line before the closing".
- **status:** fixed, all three: "a headline with the date is added above your text", "Stand to." is no closing any more, a promotion is asked for "in one line before the closing".

## Finding 5 — P3 — alert_noise / dead condition
- **file:line:** supabase/functions/weekly-report/index.ts:545, :610-613
- **claim:** (a) `!aiContent?.trim()` cannot differ from the old `!aiContent`: `geminiChat` already trims and turns an empty text into `content: null` (_shared/gemini.ts:602-618, "Trimmed text content"). So no harmless answer can newly reach `reportGeminiExhaustion`; answered K4 with no. But the pinned string `if (!aiContent?.trim())` in index_test.ts/week_before_test.ts makes a no-op part of the contract. (b) The new no-report path (headline-only, `{"summary":""}`) returns the 502 with one `console.error` and no counter, alert or cron-style telemetry: if a later prompt or model change makes the model answer headline-only often, users see "try again" and each try costs a thinking-on call, with no signal to the founder (the exhaustion alert fires only on null content).
- **verification:** read _shared/gemini.ts:300-320 and 596-640; index.ts:545-562, 607-613.
- **suggested-fix:** keep (a) as is or drop the `?.trim()`; for (b) at least a distinct log key the daily digest or a log query can count; an alert is not wanted (would be noisy).
- **status:** (a) fixed: the needless `?.trim()` is gone. (b) accepted: the function writes its own line in the log, which a log query can count; no alert.

## Finding 6 — P3 — doc_drift
- **file:line:** docs/audit/open_issues.md:8064-8073 (OI-754), docs/plans/weekly-report-line-by-code.md:51
- **claim:** OI-754's title and "What happens" name only the judged week; the headline's wrong weekday/date (half of this change, in the plan section 1 and the diagnosis symptom) is not in the OI, so a reader of the board does not learn the headline moved too. The plan cites OI-752 and branch `delete-account-with-meals` as a condition of the live check; OI-752 is not in this tree's board (grep `^## OI-75` finds 750, 751, 754) and `memory/tools/weekly_report_check.py` is outside the repo: neither can be checked from the branch.
- **verification:** `grep -n "^## OI-75" docs/audit/open_issues.md`; read OI-754 lines. All other statements of the plan, record, diagnosis, ai.md, naming_conventions.md, flip-coach-server.md, ship_dark_pending_review.yaml, CLAUDE.md row and the changed sot_registry rows were checked against the code and hold (see Seat notes K8).
- **suggested-fix:** one clause in OI-754 "What happens": the headline's date was another day or month in the live reports.
- **status:** fixed: OI-754 names the headline too. OI-752 stands on the board with pull request 673.

## Finding 7 — P3 — test_observability
- **file:line:** supabase/functions/weekly-report/own_lines.ts:18, own_lines_test.ts
- **claim:** Break 6 (`at.getUTCDay()` to `at.getDay()` in `named`) stays green in UTC and in TZ=Asia/Kolkata (CI's zone, test.yml:28) because 00:00Z is the same calendar day there; it reddens only in a negative-offset zone (TZ=America/New_York: 2 tests red). Supabase's runtime is UTC, so it is no live risk; but the plan's "zone named" claim is protected by nothing CI runs. The same holds for `getUTCDate`/`getUTCMonth` on the same line.
- **verification:** break 6 run with TZ unset, then with TZ=America/New_York.
- **suggested-fix:** a Deno test cannot set the zone; either accept (note in the test) or add a source pin that `own_lines.ts` has no `.getDay(`, `.getDate(`, `.getMonth(`, `.getFullYear(`.
- **status:** fixed: a source test says that no part of a date is read in the machine's own zone.

## Seat notes

K1 Read the diff line by line. Every changed line has the intended effect in the shapes I tried; the shapes it was not written for are F1 (non-string summary) and F3 (same-line headline). Path checked: model text -> `report.summary` (JSON object or plain-text fallback, index.ts:586-602) -> `withOwnLines` (:608) -> `ai_response: JSON.stringify(report)` (:649) and the answer (:727-748) -> `report['summary'] as String?` (reports_screen.dart:743) drawn as is (:803-818); no other app or server reader of the weekly_report summary text (grep). The 502 comes before the insert and before `consume_quota` (the only `.insert(` and `.rpc(` in the file, after the guard); `deno check` clean.
K2 Thirty-seven texts of my own (k2.ts in the seat folder): the result is never without the headline for a string; "" (so the 502) for "", spaces, newlines, "Stand to.", repeated "Stand to." lines, a headline alone, a fence alone. Words lost only through F2 (day/month word plus digits and of/to/the/for as a first line) and the stripped headline lines themselves; no word lost to line ends (\u0085, \u2028, \u2029, \r, \u000b kept in the line, BOM, ZWSP, NBSP handled as separators of words), none to `$&`-style text. Not headline-less except non-string summary (F1).
K3 Headline and line use the one `now` of index.ts:195, the same source as `weekDates` (`istDatesEnding(7, now)`); `named()` reads UTC parts of `<date>T00:00:00Z`, so no zone enters. Checked 2026-12-31T18:29:59Z / 18:30:00Z, 2028-02-28T18:30:00Z (29 February), 2027-03-01 and the test's month/year ends, under UTC and TZ=America/New_York: identical output; suite 80/80 under both. The line's dates are dates[0..6] of the 14, the days both numbers are counted over (new test, and my breaks 1, 10 reddened it). One reading across a model call of up to ~60 s can put the headline on the day before when the answer arrives after midnight: consistent with the window and `generated_at`, so not a defect.
K4 A harmless answer cannot raise the critical alert: `geminiChat` already trims and returns `content: null` (alerting, as before) for an empty text, so `?.trim()` is dead (F5a). Headline-only and `{"summary":""}` go through `emptyAnswer()` with no `reportGeminiExhaustion`, no insert, no consume_quota; the free quota and stored row are untouched (source-pinned, not run). No telemetry for it (F5b).
K5 `week_before.ts`: callers are only index.ts:346 and :393 (grep); the changed strings are the two returns (`"3 of 4 planned sessions completed"`, `"96g protein a day on average over 5 full days"`) and the docs/tests that quote them; no Dart test or other function quotes the old strings; `weeklyNutritionBlock`'s fourth parameter has no other caller (grep, 18 call sites in tests use three). "Full days" = the app's complete day: a day with at least 25 % of the calorie target and 300 kcal, today left out (on_target.ts PARTIAL_DAY_SHARE, the app's "full days" labels in history_sections.dart:69, 293): counted, but "full" is generous for a day at a quarter of the target. Accepted by plan review round 2 (F10), so not a finding. Subtraction logic untouched and covered by the 400-fortnight test.
K6 Prompt as the model gets it: no mention of the 7 days before or of the date remains (the test regex and my grep agree); no leftover of the header item; numbering 1-3 intact; contradictions are in F4. The Volume line's "no earlier week of sets" stays true for the model's data.
K7 Unbroken: 80 passed, 0 failed (UTC and America/New_York). Breaks (each alone, put back; the tree is clean, `git status` empty):
 1. own_lines.ts:35 `dates[6]` -> `dates[7]` in weekBeforeLine: applied; red, 3 tests.
 2. own_lines.ts:36 month name always dropped (`from = first.day`): applied; red, 1 test (the month/year-end test).
 3. own_lines.ts:60-62 `return ""` -> `return headline` on no lines: applied; red, 1 test.
 4. own_lines.ts:61 `while` -> `if`: applied; red, 3 tests.
 5. own_lines.ts:44 digits dropped from HEADLINE_FILLER: applied; red, 3 tests.
 6. own_lines.ts:18 `getUTCDay()` -> `getDay()`: applied; GREEN with TZ unset (UTC); red (2 tests) with TZ=America/New_York; CI's TZ=Asia/Kolkata is green too (F7).
 7. own_lines.ts:51 `|| word.length < 3` added to the every-word test: applied; red, 1 test.
 8. index.ts:610-613 the `return emptyAnswer();` of the no-report guard removed: applied; red, 1 test, a source-grep test only (no test runs the handler).
 9. index.ts:608 arguments of `weekBeforeLine` swapped: applied; red, 1 test, source-grep only.
 10. week_before.ts `completed < 1` -> `< 0`: applied; red, 3 tests.
 11. week_before.ts protein `before.days < PROTEIN_MIN_DAYS` -> `- 1`: applied; red, 1 test.
 12. own_lines.ts:60 `.trim()` removed before the split: applied; red, 1 test.
 Eleven red, one green (6). 8 and 9 are protected by presence only; behaviour of the handler's order (guard before insert/rpc) is read from the text.
K8 Documents against the code: plan (all 6 sections: the 12+12 headline cases and five line-end kinds count as stated, the example line equals `weekBeforeLine`'s output for NOW, review counts match the record), record (round tables match), diagnosis (writer line 608 and reader 743 are right; related bug ids exist), flip-coach-server.md (old strings are marked "Since OI-754"), ai.md row, naming_conventions row, ship_dark yaml note, supabase/functions/CLAUDE.md row, OI-754 text: no false statement found beyond F6. sot_registry changed rows: index.ts 490-503 (Diet preference line starts at 490, block ends 503), 230-249, 251-267, 264-267 (the `weekLine` call at 267), 380-394 (adherence fold to `adherencePct`), 348-363 (`prs` at 356), nutrition_block.ts 39-208 (file ends at 208): all land on what they name. Unchanged rows that cite old lines (sot_registry.yaml:18882 `index.ts:107-116`, old plans) were stale before this diff.

Not done
- No handler run (no Deno test drives index.ts; checked from the source and from pure functions only).
- The 48 breaks the plan reports were not repeated; only my 12.
- Live state not read (no network): v66 being live, the four reports, and the way back are taken from the documents.
- Dart tests: four files only; no gate script (`check_*`, sot-registry line-range gate) was run, as the brief allows no scripts.
- `scripts/validate_diagnose_doc.dart` on the diagnosis not run.

## Tuning entry
- **2026-12-26** - blast-radius platform - 7 findings; 0 false_alarm; tuning: none (a word-loss oracle over 30+ own texts and one break per guard, run in a zone other than IST, found the most; keep both for prompt-to-code moves of this kind).
