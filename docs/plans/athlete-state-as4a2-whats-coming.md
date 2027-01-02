# AS4a-2: "What's coming" in the Captain's Log, and where Home points to it (plan v4, converged)

Founder, 2026-12-23: "we should also think from the angle that we are trying to sell the app. Will a user wait for 8 weeks? What can we do about it so that user can see what is going to come? And if it is 8 weeks, a free user will never see it, right?", then "ok" to a "What's coming" list, free for everyone. Built on AS4a-1 (`daily_burn.dart`, the entry `DAILY BURN`). Execution mode: inline, own worktree and branch `as4a2-whats-coming`, its own pull request after 4a-1. Dark behind the existing `enable_captains_log`: no new switch, no migration, no deploy, nothing sent. Home's stored note gains one key.

**One sentence.** An entry the log cannot show yet says what it will tell and how far it is; and while the log is still empty, Home says once that it is there.

## What is there today (verified at `39fd79156` plus 4a-1; built after AS4b-3, whose `recentDays` the protein entry reads)

- `CaptainsLogEntry` (`lib/features/profile/services/captains_log.dart`) has a state; `needsMore` prints one fixed sentence a kind (`captains_log_text.dart`), the same on day 1 and one day before the bar, under the chip `NOT ENOUGH DATA YET`. Only `DAILY BURN` counts.
- The screen (`captains_log_screen.dart`) draws every entry in the order of the enum: on day 1 up to six grey cards that say what is missing.
- Home (`captains_log_news_slot.dart`, `captainsLogNewsProvider`, `captains_log_announced.dart`): one card for the entries that became known today. A user with nothing known sees nothing on Home.

## D1. How far an entry is

`CaptainsLogEntry.progress`: `({int have, int need, String? slot})?`, for `needsMore` only, set by the entry's own function from the fact it holds and the bar's own constant. ONE count an entry. Null, and the sentence of today stands: when the count is full and the entry is still shut (nothing lately), and for the entries that wait for time or compare one stretch with another.

| Entry | Count | Words | Null when |
|---|---|---|---|
| trainingDays | the smaller share of `sessions` of `kPatternUsableSessions` (6) and `spanDays` of `kPatternUsableSpanDays` (21) | both: `5 of 6 training days, covering 9 of 21 days` | both full |
| liftProgress | none | | always |
| weightDirection | none: it compares two halves of the window | | always |
| dailyBurn | the smaller share of `foodDays` of 14 and `weighInDays` of 8 (equal: food days) | both, as in 4a-1: `9 of 14 food days and 5 of 8 weigh-ins` | both full |
| loggingDays | none: it waits for two weeks of history, not for logging | | always |
| proteinMeal | `proteinFullDays` of `kSlotMinDays` (3) | `1 of 3 full days of food` | no protein target; (3 or more is known) |
| favouriteFoods | `itemisedDays` of the meal with the most (a tie: the earlier meal of `kMealSlots`), of `kFavouriteMediumDays` (7) | `5 of 7 days with lunch foods logged` (`snack foods` for the slot `snacks`) | (7 or more is known or no pattern) |
| usualSleep, usualSteps | `UsualFact.count` of 14, of 10 | `9 of 14 nights`, `6 of 10 days with steps`, and under it the sentence of today: they ask for a recent night, and for steps checked against the phone | full |

- **Weight has no count.** Three seats looked at one and none holds: a plain count reads `7 of 8` for a user who stopped after a week, whom one more weigh-in brings nothing; one of the two halves stands at 4 of 8 for ten days for who weighs in daily and for ever for who does it weekly; and either would stand beside the burn's own `of 8 weigh-ins`, which counts another window. Its sentence of today says what it needs.
- `proteinFullDays(List<JudgedDay>)`, beside `proteinShortFact` in `nutrition_history_views.dart` and called by it, so the full days and the test for a target stay one rule: null without a protein target. The provider asks it for the same list it gives the fact (`recentDays`), and `proteinMealEntry` gets the answer as an argument; the fact's record keeps its shape.
- At 0 the words are where it starts, without a bar: `Starts with your next session.` `Starts with your next full day of food.` `Starts the day after you log the foods of a meal.` (today's meals count from tomorrow; "next", for the counts look at the last weeks: who trained a year ago stands at 0 too.) The burn shows its two counts at 0 as well.
- The burn's needs lose their opening `Learning what you burn:`, which the line of D2 now says better: `9 of 14 food days and 5 of 8 weigh-ins.` `Needs a weigh-in from the last 7 days.` `Needs food from two weekend days.` `Enough days, but they need to be spread over more weeks.` And `Your weight is moving too fast to read what you burn.` becomes `Your weight is moving too fast to read a number from your logs.`
- `progress` is null in `.failed` and in every state but `needsMore`. Tests compare its fields.

## D2. The screen

1. The intro, the suggestions, then the entries that say something (`known`, `noPattern`, `failed`), drawn as today, and right after them the button TRY AGAIN when one failed.
2. The heading `WHAT'S COMING` (a header for a screen reader), then the `needsMore` entries. Not there when nothing is coming. Both parts in the order of the enum: an order by nearness would move the cards about from day to day, and on day 1 everything is equally far.
3. A coming card: the title; what it will tell; a `WardBar` at `have / need` when `have` is above 0 (the card divides; nothing is rounded; for the burn that is the smaller share, so 13 food days without a weigh-in have no bar, and the words name both); under it the count's words, or the sentence of today, or where it starts. For `DAILY BURN` also its line on what a food day is.

`CaptainsLogText` gains `tells` (null but for `needsMore`); the bar comes from the entry's `progress`. All words, those of the counts too, are in `captains_log_copy.dart`, with the needs handed in. `chip` is null for `needsMore`, and `chipNeedsMore` is deleted: the part of the screen it stands in says it. The card stays one semantics node with its key `captains_log_<kind>`.

What it will tell (each true whatever the entry ends up saying; on the founder's list):

| Entry | Line |
|---|---|
| trainingDays | `Which days you usually train.` |
| liftProgress | `How your main lifts are moving.` |
| weightDirection | `Which way your weight is moving, over weeks instead of days.` |
| dailyBurn | `About how many calories keep your weight level, by your own logs.` |
| loggingDays | `How many days you log your food.` |
| proteinMeal | `How your protein spreads over your meals.` |
| favouriteFoods | `What you eat most often at each meal.` |
| usualSleep, usualSteps | `How long you usually sleep.` `How much you usually walk.` |

## D3. Home, once

The same slot, card, X, tap and stored map. When the look of the day finds nothing known, and the map holds neither `intro` nor any entry, the card says: eyebrow `YOUR CAPTAIN'S LOG`, line `It learns from what you log. Open it to see what is coming and how far it is.` That is the first look too: a new user meets it the day they start. Stored as `intro`: the day, or `read` after the X, a tap or an opened log.

- `captainsLogAfterLook` gives `intro` in the two cases (no map yet; a map without a kind and without `intro`: today's test accounts).
- **News wins.** An entry can become known on the day the intro stands. Whenever `captainsLogAfterLook` returns news and the map's `intro` is that day's, the same answer sets `intro` to `read`. So the two are never both today's, the slot draws one card, and no reader has to choose.
- `captainsLogAnnouncedOn` stays the list of kinds; `captainsLogIntroOn(map, day)` says whether the intro is today's. The notifier's state becomes `({List<CaptainsLogKind> kinds, bool intro})`, compared by its fields (`listEquals` and the bool), because two such records with equal lists are not equal.
- `markRead` and `opened(known)` also mark an `intro` that is there and not read, and `opened` writes `intro: read` where there is none: who has seen the log needs no introduction. After an opening before the first look, what becomes known from then on is news; it is new.
- The screen's `_told` starts as null (Home not told in this opening) in place of an empty set, so the first draw tells Home even with nothing known. `opened` false (the restore has not settled): `_told` stays, and the next rebuild of the log tries again; the log rebuilds on the restore's tick, so there is one.
- Once a sign-in, not once for ever: the note is local and is wiped with the box, as the news is.

Left out after the reviews: a card the day before an entry fills. Only protein by meal is sure to speak the next day; training days and usual foods can end as `no fixed days` and `your meals vary`, and the promise would be false.

## D4. For whom

Everyone, free. The paywall and its words are not touched; a suggestion that needs PRO says so when it comes. Whether a coming line may name what PRO does with the entry is a question for the founder with the words.

A user whom `burnShownFromKg` refuses (under 18, underweight without a goal to gain, height, weight or date of birth missing) has no burn entry (4a-1), so no weigh-ins are counted for them anywhere.

**What they see.** Day 1: Home says once that the log is there; the log shows up to six coming cards, each with what it will tell and where it starts. Day 3: `2 of 3 full days of food`. Week 1: protein by meal opens, Home announces it. Week 3: training days, weight direction, the first burn range. A user who logs two days a week sees the counts move and protein by meal open in week 2. One who never weighs in reads today's weight sentence and `0 of 8 weigh-ins` on the burn card.

## Limits, stated

- A count can go back: the windows move on, and the meal with the most days can change. Nothing is said on Home about it.
- A user who stopped sees counts that stand still or fall, and nothing else.
- `full day of food` (protein), `food day` (burn) and `good day` (food logging) are three rules with three names, as before; the last two are explained on their cards, the first is not.

## Tests (each red before the code)

- `test/features/profile/captains_log_test.dart`: the count of every kind at 0, one under the bar, at the bar and still shut, and over it; each `need` equal to its constant; no count for weight, lifts and food logging at any input; `proteinFullDays` with and without a target, and that `proteinShortFact` turns usable at the same day; the tie between two meals and `snacks`; the words of every count and of every start; `tells` for every kind and only for `needsMore`; the copy ban over every new string; the removed chip (lines 194, 342, 603, and 681 in the copy ban's list).
- `test/features/profile/captains_log_announced_test.dart`: `intro` with no map, with an empty map, not with an entry, not with something known, once, not the day after; an entry known on the intro's day (news, and `intro` read, in one answer); the baseline pin `{}` becomes `{intro: day}`.
- `test/profile/captains_log_screen_test.dart`: both parts, the heading and its semantics, none when nothing is coming; a card of each kind; 320 to 430 wide at text scale 1.0 and 2.0; the retry button between the parts; opening with nothing known marks the intro read, a refused `opened` is tried again at the next rebuild, a second rebuild says nothing; line 230, which reads the last line of a card as the chip.
- `test/home/captains_log_news_slot_test.dart`, `test/contracts/captains_log_announced_behavioral_test.dart`: the intro's words and its spoken label, tap, X, the day after, a restart on the same day, a restart after an entry became known that day (one card, the news), a restore, an account switch, the switch off; the state's new shape in their fakes (`_News.build()`, the calls of `opened`, the comparisons of the state).
- `test/contracts/captains_log_provider_behavioral_test.dart`: real rows to the counts on the screen for day 1, day 3 and day 10; no weigh-in count anywhere for a 17-year-old.
- To adapt: `captains_log_profile_row_test.dart`, `captains_log_lift_progress_behavioral_test.dart` (the chip), `athlete_state_registry_test.dart` (`itemisedDays` gains a reader), `signed_out_provider_rebuild_behavioral_test.dart` if a count moves.

## Docs in the same commit

`docs/architecture/athlete-state.md` (`proteinFullDays` in the row of the protein-short meal), `docs/sot_registry.yaml` (`captains_log_announced`: its formula names `intro`), `docs/naming_conventions.md` (coming, progress), `lib/features/profile/CLAUDE.md`, `lib/features/home/CLAUDE.md`, functionality flow, the design's AS4a, the ship-dark entry, the plan-review record.

## Review log

**Seat A (code), v1: changes needed**, 0 P0, 2 P1, 8 P2, 4 P3. **Seat B (the user and the words), v1: changes needed**, 0 P0, 2 P1, 7 P2, 4 P3. Both found the same two: the weight count was not the entry's rule, and the card of the day before could promise what does not come. v2 takes B's smaller version: one count a card, the order of the enum, no card of the day before, the intro without a `nearest`; lines that are true whatever the entry says; no count for the entry that waits for time; no weigh-in count for a user the burn is not shown to; `opened` for a log with nothing known (A6); `fullDays` as an argument (A3); the tests that go red (A7).

**Seat C (fresh, round 2, v2): changes needed**, 0 P0, 1 P1, 6 P2, 7 P3, all checked against the code and taken. v3: the news wins over the intro in the same write (P1); the weight count is gone, with its words, its exception for the young and the thin, and its clash with the burn's count (four findings); Home speaks at the first look, and D4 says so too; the words of the foods count say foods; the screen's flag and the retry button's place are stated; one function for the full days and the target; `next` in place of `first`; the burn's needs without `what you burn`; the tests that go red.

**Seat C, confirming pass on v3: converged**, 0 P0, 0 P1, 0 P2, 5 P3, folded here (v4): the same list of days for the count and the fact; the foods count starts the day after; the fast-weight line without "what you burn"; which count the burn's bar follows; the registry row.

**Code review (2026-12-24): 4 findings**, 0 P0, 0 P1, 1 P2, 3 P3, all taken. The count of the sessions alone hid the three weeks from who trains daily (`5 of 6`, and then fifteen more days): both counts now, the bar on the one further behind. Usual sleep and steps keep their sentence under the count. The burn's counts say that they start over when the goal was changed. The heading is the shared `WardEyebrow`.
