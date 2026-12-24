# Switch on: the Captain's Log (flip of `enable_captains_log`)

Programme: Captain's Log, wave 1, third of its switch-ons (OI-299). Built dark by the plans `athlete-state-as2b-captains-log-screen.md`, `-as2b2-weight-direction.md`, `-as2c-home-news.md`, `-as2d4-bonus-entries.md`, `-as4a1-daily-burn.md`, `-as4a2-whats-coming.md`, `-as5a2-lift-progress.md`. The ledger's note (`docs/ship_dark_pending_review.yaml`, `enable_captains_log`) holds the deletion list. Status: v5 (both reviews taken in, section 7; the founder's yes of 2026-12-25 added). Tier: platform by the documents it edits; the code is account. App only: no server change, no migration. Execution: inline, one worktree.

**In one sentence.** Everybody gets the Captain's Log, a fourth row in REPORTS on Profile, and Home's notice when an entry becomes known; the switch goes, and one line is added for a lift that went down.

**Goes in only after** all of: `docs/plans/flip-goal-change-stamp.md` and `docs/plans/flip-one-forecast.md` are merged (without the first, "going down" can span a change of goal; without the second, Home makes the forecast anew); the founder has said yes to the words, the bars and the mark (page "Captain's Log Switch-On", decisions 1, 3, 5 and 6), quoted in the review record; that record says `review_rounds: 2`, `verdict: converged` and `bpass: accepted`, with GitHub's checks green. A merge to `main` puts it live in the web app within minutes.

## 1. What a user sees
For somebody who logs most days, as on the founder's page:

| When | What |
|---|---|
| Day 1, everybody | Profile, REPORTS: a row "Captain's Log". It opens a page that says what is coming and, where an entry counts days, how far it is. Home says once that the log is there: again after a sign-out or on a new phone while the log is still empty, and not at all when something is known at the first look |
| Week 1 | after 3 full days of food: which meal is short of protein |
| Weeks 2 to 3 | usual training days (from 6 training days over at least 3 weeks), weight direction, a first range of the calories that keep the weight level |
| Weeks 4 to 8 | lift progress |
| Somebody who only trains, or only logs food | the entries of what they log; the others keep saying what they count |

All of it is free, for good. PRO is not named in it.

## 2. Facts (`main` at 6bddf9dd7 with the two switch-ons before this one)
- H1 The switch is read in: the route's redirect, `profile_content.dart` (the row, and the border of the Photos row), `home_screen.dart` (the notice), `captains_log_news_provider.dart`, `captains_log_screen.dart`, and in the switches of the suggestions, the Progress Review and the coach, which need it. `dev_panel_screen.dart` sets it.
- H2 With it off, `captainsLogProvider` is never created (`goalForecastProvider` is there anyway since the goal sentence was switched on). With it on, Home computes the log on its first look of a day, and stops only once every entry has been announced. Sleep and steps never are without a health app, nor is the burn for somebody it is not shown to, so for most users that is once a day for good. The page computes it when opened.
- H3 The log stores one thing: which entries have been announced (`captains_log_announced`), on the phone, per user. Nothing is sent.
- H4 Home does not look before the restore has settled, signed out, or for another account.
- H5 Two Home notices can be up on one day: the one of a reached goal and this one. The third, that a Progress Review can be written, stays behind its own switch.

## 3. What is changed
**L1** `captains_log_flag.dart` goes, with its panel row, button and method; the route loses its redirect; the row, the border and the notice lose their condition.
**L2** The switches of the suggestions, the Progress Review and the coach are their own stored value; their second reading (`stored`), which existed only beside this switch, goes, and the panel reads `enabled`.
**L3** One line more, promised on the founder's page: while a lift says "down", the small print of LIFT PROGRESS ends with "An easy week, a break or eating less can do this."
**L4** Two gaps the review found, closed here:
- A weight that goes down gets no mark of quality (`GOOD READING`) beside it for somebody no card may ask to eat less: under 18, underweight, on the way to an underweight target, or without a date of birth or a height (`lessCaloriesFromKg`, the rule that is there already). The line itself stays. A goal to gain or to hold keeps the mark: it says how sure the reading is, and for a healthy weight that is no praise. This is the answer to the open question of the ledger's note that is put to the founder.
- While the account's rows may not be on this phone yet (`ownLogsAreBack`), a page with nothing known says so instead of "Your log opens here": "Each entry fills in as you log. If you logged on another phone, that may not be here yet." And, on that page and on one that knows something, an entry with nothing counted then says only what it will tell, never "0 of 14" or "Starts with your next session"; a count that is there stays. The page hears the end of the restore on its tick; after a restore in which the plan, the workouts or the profile failed, or without internet, the line stays for that run, and is still true. (A restore in which only the food, the water, the weigh-ins or the exercise logs failed counts as settled: OI-744, found by the code review.)

**L5** Nothing else: no other word, no bar, no rule of an entry. The suggestions, the Progress Review and the coach's reading of the log stay switched off, each behind its own switch, and are off for everyone.

## 4. Tests
The cases of the state without the switch go; every other case in the 29 files that named it keeps its assertions and loses the line that turned the switch on. `captains_log_profile_row_test.dart` proves the row on the real Profile (last of its card, computes nothing, opens the page) and the Progress Review's own switch above it, and that no file under `lib/` names the retired switch. New: the line of L3 with one lift down, with none, and with the one that went down in the first and in the last place; the mark beside "down" for an adult, a 17-year-old, a thin body, a thin target and a profile without a date of birth, at the thin weight itself and just under it, and for a goal to gain; the page while the rows may be on their way, card by card; and the real guard behind it (`ownLogsBackProvider`): the restore marker and its tick, another account, signed out. Home's place for the notice is pinned in its source (no test builds the whole Home); the introduction of an empty log is proven with the real providers (`captains_log_announced_behavioral_test.dart`), the card with a stand-in (`captains_log_news_slot_test.dart`), and a phone check looks at the real Home.
Mutants on a copy: the row gone, the border gone, the redirect back, the notice behind a condition, each of the three switches without its stored value, L3 always, never and for the first lift only, the mark for everybody, the waiting line never; and after review 2: the thin weight itself, the guard always true, the guard deaf to the tick, a count hidden, no card held back, the screen not passing it on, a goal to gain without the mark. 25 in all, all red.

## 5. Documents
Ledger entry to `resolved:` with its review record, and the ORDER lines that name this switch; `athlete-state.md`, `functionality-flow.md`, `naming_conventions.md` (the name is retired), `sot_registry.yaml`, `blast_radius.yaml`, `sync.md`, the CLAUDE.md files of home, profile and coach; the design's three flag lines; OI-299 and the board entry of the daily burn. The phone checks for the next app version on the board: the row, the page at the largest text size, Home's notice and that it stays away after a tap.

## 6. Risks and the way back
- Work on Home's first look of the day: H2. Measured 2026-12-24 on the VPS (debug build, median of 15; every entry but the steps known): a year of logs (1,460 meals, 183 workouts of six lifts) 48 ms, of which 14 ms are the log and the rest the food history it reads; two years 84 ms and 22 ms. The very first read in a cold process took 289 ms, warm-up of the debug build included; a phone's release build was not measured.
- The way back is a revert of the one commit, but only until the next switch-on is merged on top: those change the same files (`proposals_flag.dart`, `progress_review_flag.dart`, `coach_athlete_state_flag.dart`, `profile_content.dart`, the panel). After that, they are reverted first, newest first. The stored list of announced entries stays and does no harm.
- A debug build on which the panel had stored one of the three later switches now turns that part on. No release or web user can have stored one: the panel is in debug builds only.

## 7. The ledger's conditions, and review 1
| Condition of the ledger's note | Answered |
|---|---|
| the words and the bars, the two lines for a weight that moves too fast, WHAT'S COMING, Home's introduction, who does not get the burn | yes to the whole page, 2026-12-25: "Number 1, OK to the page on captain's log switch. Yeah, OK to the page." |
| the mark beside "Going down" for an underweight or under-18 profile | L4, put to the founder with decision 3; yes, 2026-12-25 |
| whether "down" needs a line of context | L3 |
| whether a line may name what PRO does with an entry | none does; nothing is added |

| Review 1 (14 points: 0 P0, 1 P1, 4 P2, 9 P3) | Answer |
|---|---|
| F1 the open question about the mark | L4 |
| F2 how often Home computes the log | H2 corrected; section 6 has the numbers |
| F3 the page before the rows are back | L4 |
| F4 a test that a wrong place for L3 passes | section 4 |
| F5 the way back | section 6 |
| `coach-one-rule.md`, the count of files, a test's title, the base | corrected |
| "once" and "how far" | section 1 says when |
| Home's card stays over midnight while the app is open; L3 stands under all lifts; day 1 has no entry for lifts | left as built: the card names no day; the line is about what "down" can mean, not about one lift; an entry for lifts comes with the first loaded lift |

| Review 2 (10 points: 0 P0, 0 P1, 3 P2, 7 P3) | Answer |
|---|---|
| F1 the mark and the new sentence were not on the founder's page | both are on it since 2026-12-24 (decision 3; part 1), and the answer is there (2026-12-25) |
| F2 the cards under the waiting line still counted from zero | L4: they say only what they will tell |
| F3 the real guard untested | section 4 |
| F4 the line after a failed restore | reworded, true then too |
| F5, F6 a goal to gain; the thin weight itself | decided in L4, both in the tests |
| F7 the merge conditions | at the top |
| F8 what is missing if one of the two goes later | at the top |
| F9 "another phone", "how far it is" | the first reworded; the second stays: six of the nine entries count days |
| F10 each later switch alone | nothing new is shown or sent, as section 6 says |
