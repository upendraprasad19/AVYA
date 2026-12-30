---
paths:
  - "providers/captains_log_news_provider.dart"
  - "providers/captains_log_provider.dart"
  - "providers/daily_burn_provider.dart"
  - "providers/low_food_days_provider.dart"
  - "screens/captains_log_screen.dart"
  - "services/calorie_safety.dart"
  - "services/captains_log.dart"
  - "services/captains_log_announced.dart"
  - "services/captains_log_text.dart"
  - "services/coach_block.dart"
  - "services/daily_burn.dart"
  - "services/health_habits.dart"
  - "services/low_food_days.dart"
  - "services/progress_review_text.dart"
  - "widgets/captains_log/captains_log_entry_card.dart"
  - "widgets/captains_log/low_food_day_card.dart"
---

# The Captain's Log and its news

## What lives here

- `captains_log_screen.dart` (`/profile/captains-log`, the first REPORTS row) + `providers/captains_log_provider.dart` + `services/captains_log.dart`, `captains_log_text.dart` (AS2b1, OI-299, plan `docs/plans/athlete-state-as2b-captains-log-screen.md`): the learned facts with how much data stands behind each. FREE, no gate, no switch (`docs/plans/flip-captains-log.md`): the first row of REPORTS, for everyone. Opened from Home, a Progress Review lies on top of the log: a log that is built but covered does not count as read (`ModalRoute.isCurrentOf`). The row reads nothing; the log is worked out when the page opens, and by Home's look. Its WEIGHT DIRECTION entry (AS2b2, plan `docs/plans/athlete-state-as2b2-weight-direction.md`) takes `.trend` of `goalForecastProvider` and nothing else of the view, names the rate with `weightMovementOf`, follows the units setting, and never states a target, a date or a verdict. USUAL SLEEP and USUAL STEPS (AS2d4, plan `docs/plans/athlete-state-as2d4-bonus-entries.md`, rule `services/health_habits.dart`) are LEFT OUT without any data in their window (`captainsLogOf`'s builder answers null); steps count only up to the marker `steps_reread_on`. LIFT PROGRESS (AS5a-2, rule `plan_engine/lift_progress.dart`): two logged sets and a word a lift, never a percentage; while one says "down" the small print adds why that can be (`CaptainsLogCopy.liftsDownDetail`); same leaving out. DAILY BURN (AS4a-1, plan `docs/plans/athlete-state-as4a1-daily-burn.md`; rule `services/daily_burn.dart`, `providers/daily_burn_provider.dart`): a range in LOGGED calories, one reading a week, never a number under `BmrCalculator.calorieFloorOf`, never compared with `tdee` here (which a coming card names on its own); `burnShownFromKg` (`services/calorie_safety.dart`) leaves it out for the young and the thin. WHAT'S COMING (AS4a-2, plan `docs/plans/athlete-state-as4a2-whats-coming.md`): `needsMore` entries stand below the rest, with `progress` where the entry's own rule is a count of days. A count never stands alone where the rule asks for more (say the rest), and never promise what it will say. It computes NO fact (each comes from its one function, `docs/architecture/athlete-state.md`) and stores nothing. The provider follows `calendarWeekProvider`, not `streakProvider` (an equal number notifies nobody). A coming burn, sleep or steps entry names the number known so far (`CaptainsLogEntry.soFar`, plan `docs/plans/captains-log-early-numbers.md`): for its card alone, never in `reading`, which the coach and the Progress Review repeat. The coming daily burn card names the calorie target Nutrition shows (through the resolver), and says "lower so that you lose weight" or "higher so that you gain" only when the stored goal says so AND the target lies that side of both the stored and the shown burn. Its bar has the heading "Getting your own number from your logs" (2026-12-30). LOW FOOD DAYS (web check O3, `services/low_food_days.dart`, `providers/low_food_days_provider.dart`, `widgets/captains_log/low_food_day_card.dart`): a food day under half of the resting burn counts only after "That was all"; the question stands under the burn entry, never as a push or on Home. Over one unanswered low day in ten a window gives no number. While `veryLowIntake` holds nobody is asked and no number is shown: the app must not have somebody confirm that they eat too little. The answers are local (`low_food_day_answers`), each for the calories it was given for.
- `providers/captains_log_news_provider.dart` + `services/captains_log_announced.dart` (AS2c, plan `docs/plans/athlete-state-as2c-home-news.md`): what Home's news card names. `userBox['captains_log_announced']` maps an entry's name to the IST day it was announced, or `read`. `check()`, `markRead()` and `opened()` share ONE guard (token, owner, `ownLogsBackForCurrentUser`); the first look is a silent baseline, or with nothing known the introduction (`intro`, AS4a-2: one card, once a sign-in, never beside news); the log is read once a day at most. The notifier does NOT watch the log: Home is always alive and the log is rebuilt on every write. A new `CaptainsLogKind` needs a title here only (the log's own switches ask for the rest); renaming one announces it again.
