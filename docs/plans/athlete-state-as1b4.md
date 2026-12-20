# AS1b4 (OI-712): good logging days, favourite foods per meal, the protein-short meal, as pure rules

Landing AS1b4 of `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md` (§3 rows "Good logging days per week" and "Favourite foods per meal; protein-short meal"; §5 AS1b "plan must" item (7); founder decisions 18 and 25). Branch / worktree `as1b4-logging-days-slot-favourites` (base `main` `352a1fde2`). Execution mode: **inline**, one PR. Version: **v3.1** (after plan reviews #1 and #2, two seats each, and a confirmation round #3 that returned `converged`; all findings folded; review log at the end).

## Scope

Three learned facts get their one function each, with a `FactConfidence`. Nothing a user sees changes: no screen, no provider, no switch, no write, no stored key, no server code. The new functions have no caller in `lib/` outside their own two files until AS2 (a test pins that, T3).

In: `lib/features/nutrition/services/nutrition_history.dart`, `lib/features/nutrition/services/nutrition_history_views.dart`, their tests, the registry and docs. One unit (one landing; the three facts share one pass over the rows, one PR and one test file): no closure ledger, as AS1a and AS1b had none; the review log below is the record of every finding. Out: any screen or provider (AS2), the "3 good days a week for 4 weeks" bar of the burn fact and the N6 card (AS4a), the diet plan's use of favourites (AS4b), the coach (AS6a).

## Facts (read 2026-12-20 at `352a1fde2`)

`H` = `lib/features/nutrition/services/nutrition_history.dart`, `V` = `lib/features/nutrition/services/nutrition_history_views.dart`.

| # | Fact |
|---|---|
| F1 | `mealSlotOf` (`H:46`) maps `breakfast` / `lunch` / `dinner` (any case) to itself and **everything else, a missing value included, to `snacks`**. `kMealSlots` (`H:42`) is `breakfast, lunch, dinner, snacks`. |
| F2 | A **counted row** (`countedRow`, `H:87`) is a Map whose `date` is a real day key and that is not a saved meal. A **meal row** is a counted row whose `meal_type` is a String. That second test is typed three times in `H`: `firstMealDay` (`H:112`), `buildNutritionDays` (`H:144`, it sets the day's `logged`), `topFoods` (`H:724`, it skips the row); `H:145` reads the field a fourth time for the slot sums. `V` never reads it. Outside the two files the same test is typed once more, in `NutritionRepository.mealsForDay` (`lib/features/nutrition/repositories/nutrition_repository.dart:62`, the day sheet's list of one day's meals, with its own slot order at `:66-69`); `history_day_sheet.dart:127` calls `mealSlotOf` for a label. |
| F3 | `buildNutritionDays` (`H:120`) adds **every counted row's** calories and protein to the slot `mealSlotOf(row['meal_type'])` (`H:145-147`), meal row or not, because `caloriesBySlot` must sum to the day's calories. So the keys of `caloriesBySlot` are "slots some counted row fell into", **not** "slots the user logged a meal in". The existing test `test/contracts/nutrition_history_writer_to_reader_test.dart` ("non-meal rows never make a day logged", `:129-139`) feeds a legacy one-day target override row (`{'date': ..., 'delta_kcal': -200, ...}`, no `meal_type`, no totals) and asserts the day is `logged == false`. It does not assert the slots; read by hand from `H:145-146`, the same day's `caloriesBySlot` is `{'snacks': 0.0}` (both reviewers of round 1 traced it too; T2 asserts it). A day that is not logged would count one slot. |
| F4 | Therefore the design's wording for the good day, "a new function beside `dayStatusOf` counting `caloriesBySlot` keys (a missing meal type counts as the snack slot)", **cannot be built as written**: one lunch plus one legacy override row would be a 2-slot "good day". This plan settles item (7) the other way (D1). |
| F5 | Who writes a counted row with no `meal_type`: nobody today. `NutritionWriteService.logMeal` always writes `meal_type` (`lib/core/services/nutrition_write_service.dart:145`); the slot restore rebuilds entries from cloud rows whose `meal_type` is `NOT NULL`. The only known such row is the legacy `target_override_<date>` row, whose writer was removed on 2026-05-31 (`lib/features/ai_coach/services/tool_dispatcher.dart:2067` comment); an old install can still hold one. The slot-sync ledger rows (`nslot_ledger_<date>`) carry no `date` field, so they are not counted rows. Live (the author's own read-only queries on project `dedsavbjuwgarrhphgnl`, 2026-12-20; the reviewers have no database access and did not check them; the query texts go into the PR): `nutrition_logs.meal_type` is `NOT NULL`; 154 rows, 0 with a null meal type; the stored values are exactly `breakfast` (58), `lunch` (45), `snacks` (27), `dinner` (24). |
| F6 | `topFoods` (`H:709`) has no slot parameter, skips a row that is not a meal row (`H:724`), and counts `mealsWithoutItems` for meal rows with no `items`. One caller in `lib/`: `nutrition_history_provider.dart:168`. Tests: `nutrition_history_writer_to_reader_test.dart` ("top foods") and `test/features/nutrition/nutrition_history_v2_test.dart` ("kinds, share and concentration"). |
| F7 | `slotProteinAverages` (`V:179`) returns the four slot averages over complete days, empty under `kSlotMinDays` = 3 (`V:175`). `slotProteinLine` (`V:195-213`) computes the protein-short meal **inline** and returns only a sentence: null with no averages, with no target or a target of 0 or less, or when the average full day already reaches 90 % of the target; else the lowest of breakfast / lunch / dinner (first wins a tie, in that order), the gap rounded up to 5 g, capped at `kSlotGapCapG` = 30 for the amount named. Two readers of the two functions in `lib/`: `widgets/history/history_more.dart:61,64`. A reader that needs the slot and the grams (AS2, N3) would have to parse the sentence or copy the rule. |
| F8 | `NutritionDay` (`H:52`) is a plain class with a const constructor and defaulted fields; nothing compares it by equality or serialises it. The server twin `nutritionDays` (`supabase/functions/_shared/on_target.ts:225`) has **no** slot data at all, and no server code states good logging days, favourite foods or the lowest-protein meal (grep of `supabase/functions` for `mostLogged`, `topFoods`, `lowest-protein`, `favourite`, `good logging`: no hit; round 1 seat A re-ran it wider and read the hits). A **different** number sits next to these facts: "days logged" (`supabase/functions/_shared/tools/progress/getProgressSummary.ts:236`, `supabase/functions/weekly-report/nutrition_block.ts:144`) counts logged days, not good logging days. |
| F9 | `FactConfidence` is `lib/core/utils/fact_confidence.dart` (AS1b). `H` imports only `core/utils/day_key.dart`; `V` imports `dart:math`, `core/utils/weight_change.dart` and `H`. `test/contracts/athlete_state_registry_test.dart:56-60` allows `fact_confidence.dart` to be named by `weight_trend.dart` alone, and the test at `:385` fails for any other importer: importing it from `H` and `V` turns that test red unless the allowlist is widened (T3). |
| F10 | Live evidence for the bars (read-only, 2026-12-20; every account is a test account): 83 logged days over all time, 44 with one slot and 39 with two or more. A two-slot day averages 1,316 kcal, a one-slot day 471 kcal. **Of the 39 two-slot days, 2 are under 300 kcal, 4 under 600 and 15 under 1,000**: a good logging day is not a full day of eating. In the last 28 days 10 accounts logged; the best has 8 good days (2 a week), so no account meets the ask of 3 a week. Per account and slot in the last 28 days: 25 pairs, 12 with one day, 11 with 3 or more days, 1 with 7 or more. |
| F11 | Measured tier: the blast-radius script (the one named in root CLAUDE.md §4.9, given positional paths) over the full path list of this landing (the two product files, the registry, the design, both board files, `docs/sot_registry.yaml`, `lib/features/nutrition/CLAUDE.md`, `docs/naming_conventions.md`, the plan, the three test files) prints `Blast-radius: feature`; re-run on the real diff before the commit. No size gate covers `H` (922 lines) or `V` (485 lines); `check_god_screen_max_lines.dart` is for screens. |

## Design

### D1. Item (7): one rule for "which slot is this row in" (`mealRowSlot`, in `H`)

```dart
/// The slot of a counted row that is a MEAL ROW (its `meal_type` is a String),
/// else null: a row with no meal type is in no slot.
String? mealRowSlot(Map<dynamic, dynamic> countedRow) {
  final type = countedRow['meal_type'];
  return type is String ? mealSlotOf(type) : null;
}
```

After this landing it is the **only** place in `H` that reads the field. The four uses of F2 become:

| Site | Before | After |
|---|---|---|
| `firstMealDay` | `if (row['meal_type'] is! String) continue;` | `if (mealRowSlot(row) == null) continue;` |
| `buildNutritionDays` | `if (row['meal_type'] is String) a.meal = true;` then `final slot = mealSlotOf(row['meal_type']);` and the two sums | `final mealSlot = mealRowSlot(row); if (mealSlot != null) { a.meal = true; a.mealSlots.add(mealSlot); }` then `final slot = mealSlot ?? mealSlotOf(null);` and **the same two sums, run for every counted row as today** |
| `topFoods` | `if (row['meal_type'] is! String) continue;` | `final rowSlot = mealRowSlot(row); if (rowSlot == null) continue; if (slot != null && rowSlot != slot) continue;` (both before `dayProtein +=`) |

Behaviour is the same at all three for every value of the field: a String (any case, `''`, `'Breakfast '`, `'mid_morning'`) is a meal row in the slot `mealSlotOf` gives; null, a missing key, a number, a List are not a meal row, and `mealSlotOf(null)` is `snacks`, which is what `mealSlotOf` returned for them before.

**The decision.** The good-day rule and the per-slot favourites both take a row's slot from `mealRowSlot`. A row with no meal type is in no slot for either, exactly as it already makes no day `logged` and enters no top-foods list. They agree with each other and with the day builder's `logged`.

What stays different, on purpose: `caloriesBySlot` / `proteinBySlot` still put such a row's numbers under `snacks` (they must sum to the day's totals; the History chart reads them). That is a sum, not a claim that a snack was logged. So **"logged" does not imply "at least one meal slot"**: a day whose only row is typeless with calories is `logged` (calories above 0) with an empty `mealSlots`. By F5 no writer produces such a row today. The other direction always holds (D2).

Rejected: (a) counting `caloriesBySlot` keys (F3, F4); (b) "a slot is logged when it has a meal row or calories above 0", with the snack favourites taking the typeless rows: then `topFoods(slot: 'snacks')` could list a food the all-slots list leaves out.

Left alone, on purpose: `NutritionRepository.mealsForDay` (F2) types the same test and the same slot order for the day sheet's list of one day's meals. It states no fact, agrees with `mealRowSlot` today, and has no behavioural test of its own to prove a re-route identical (it reads the live box), so it is not edited here; T3 names it as the one other file under `lib/features/nutrition/` that may test the field's type, so a further copy fails.

### D2. `NutritionDay.mealSlots` (in `H`)

A new field `final Set<String> mealSlots` (default `const {}`): the slots of `kMealSlots` that hold at least one meal row that day. `buildNutritionDays` fills it in its one pass (D1's table) and hands out `Set.unmodifiable`. No existing field changes. For a day **built by `buildNutritionDays`**: `mealSlots` is a subset of `caloriesBySlot`'s keys, and a non-empty `mealSlots` means `logged`. The doc comment says the field is filled by the builder and that a hand-built day (tests build some with `caloriesBySlot` only) has none unless it passes it.

### D3. The good logging day (in `H`, beside `dayStatusOf`)

```dart
const int kGoodLoggingDaySlots = 2;

/// A good logging day: meals logged in 2 or more slots.
bool isGoodLoggingDay(NutritionDay day) =>
    day.mealSlots.length >= kGoodLoggingDaySlots;
```

It reads the day alone: no target, no status, no clock. Two rows in one slot are one slot; a 0-kcal meal row (black coffee at breakfast) is a logged slot. Stated limit (F10): a good logging day is **not** a complete day (`DayStatus.isComplete`); two slots can total a few hundred kcal. This landing does not merge the two rules (the design fixes "2 or more slots" as the ask the user is given). Whether the burn fact takes "good **and** complete" is an input rule of a different fact, AS4a's; this commit writes the numbers of F10 into OI-706 (the founder's 2026-11-12 rule: a measurement's finding becomes an OI entry of the step that owns it).

### D4. The fact: good logging days per week, and the ask (in `H`)

```dart
const int kLoggingWindowDays = 28;
const int kGoodLoggingDaysAskPerWeek = 3;

/// One 7-day block of the window. [days] = its days inside the user's history.
typedef LoggingWeek = ({String fromDay, int days, int goodDays, bool weekendGoodDay});

/// [fromDay] / [toDay]: the window's first and last day, null when it is empty.
typedef LoggingConsistency = ({
  String? fromDay,
  String? toDay,
  int goodDays,
  int windowDays,
  double? perWeek,
  List<LoggingWeek> weeks,
  FactConfidence confidence,
});

LoggingConsistency loggingConsistency(List<NutritionDay> days, String todayKey)

/// The ask: a whole week with 3 or more good logging days.
bool meetsLoggingAsk(LoggingWeek week)
```

**The window** is computed on day keys alone (`parseDayKey` / `dayKeyOf`, never a device-local date): `last` = the day before `todayKey`; `first` = the later of `todayKey` minus 28 days and the earliest valid key in `days`. Today is left out (it is still being logged, as `dayStatusOf` never judges today). For `todayKey` 2026-12-20 and a long history the window is 2026-11-22 to 2026-12-19, 28 days. `windowDays` = the calendar days from `first` to `last`, **both included** (`last - first + 1`), 0 when there is no valid key or `first` is after `last` (a history that starts today, or a list of future days only); the record's `fromDay` / `toDay` are `first` / `last`, null in that case. A reader that needs the days of the window (AS4a's mean intake on good days) takes the bounds from the record and never re-derives them. `goodDays` = the distinct keys inside the window whose entry passes `isGoodLoggingDay`.

**Any list is defined.** An entry whose `date` is not a day key, or lies after `last` or before `first`, is ignored; order does not matter; a key that occurs twice counts once and its last entry decides; a day missing from the list is a day with no meal (not good), so a gap never shortens the window. A `todayKey` that is not a day key gives the empty answer (`null, null, 0, 0, null, [], notEnoughData`).

**The caller's series.** `windowDays` depends on where the list starts, so two callers with two starts would get two rates. The one series is the History series (`buildNutritionDays` from the earlier of the onboarding day and the first meal day, `nutrition_history_provider.dart:148-154`); the doc comment and the registry row say a reader passes that series and no other (the provider's data holds it as `List<JudgedDay>`; a reader maps `.day`). Nothing in this landing calls the function.

**The numbers.** `perWeek = goodDays * 7 / windowDays`, **null under 7 window days**; it is a mean, never the ask. `weeks` = the four 7-day blocks of the full 28-day window, oldest first (block *i* starts at `todayKey` minus 28 plus 7*i* days), each with `fromDay` = the block's nominal start (that formula, also when the history starts inside the block), `days` = its days from `first` on (1 to 7), `goodDays` and `weekendGoodDay` (a good day on a Saturday or Sunday, by the existing `isWeekendDayKey`); a block wholly before `first` is left out, so no block has 0 days. Always: the blocks' `days` add up to `windowDays` and their `goodDays` to `goodDays` (each window day is in exactly one block). `meetsLoggingAsk(week)` = `week.days == 7 && week.goodDays >= kGoodLoggingDaysAskPerWeek`: **the ask is "3 a week" and nothing more** (design row 110, founder decision 18). `weekendGoodDay` is data on the block, not part of the ask: the weekend condition belongs to the burn fact's bar (design §3 row "Daily energy burn": "3 good days a week for 4 weeks, a weekend day included"), which AS4a states over these blocks (`weeks.length == 4`, every block meets the ask and has a weekend good day) without a second loop over days.

**Confidence**, by `windowDays` only (never by `goodDays`): under 7 `notEnoughData`; 7 to 13 `low`; 14 to 27 `medium`; 28 `high`. `high` means a full window of history: 0 good days in it is a confident "0 a week", which is the fact AS2 shows and N6 acts on. A weekly rate needs a whole week; two weeks hold two weekends; the full window is the trend's 28 days. These bars are proposals under the design's OQ-AS2 and go to the founder with AS2's screen.

**Against the weight trend.** `weightTrend`'s window is the 28 days ending **today** (2026-11-23 to 2026-12-20 in the example); this one ends **yesterday**. They differ by one day at each end, on purpose (a weigh-in is finished when taken; a day of eating is not). The burn fact reads both: the registry and OI-706 say so, so AS4a aligns them deliberately.

No rounding in the rule; a screen rounds.

### D5. Favourite foods per meal (`topFoods` in `H`)

`topFoods` gains `String? slot`. `null` (the default) gives today's output, value for value, in every field that exists today. A value of `kMealSlots` keeps only the meal rows with `mealRowSlot(row) == slot`, and **everything** in the answer is then about that slot alone (the filter sits before `dayProtein +=`, so `mostLogged`, `topProtein`, each `proteinShare`, `mealsWithoutItems`, `concentration` and the new fields all follow). **Any other value** (`'snack'`, `''`, `'Lunch'`, a typo) matches no row and gives the empty answer, which is exactly `const TopFoods()` (empty lists, `mealsWithoutItems` 0, `concentration` null, `itemisedDays` 0): the parameter is not normalised, so a wrong word cannot silently read as the snack list. The doc comment says to pass an element of `kMealSlots`.

New, additive fields:

- `FoodStat.days` (int, default 0): the distinct days, in range and in scope, on which the food was logged (a plural folded into its singular takes the **union** of the two day sets, never the sum of their sizes; a family row counts the days of all its kinds).
- `TopFoods.itemisedDays` (int, default 0): the distinct days, in range and in scope, on which at least one food was counted, i.e. the days added where the code does `items++`. A meal row whose `items` is a non-empty list of junk (not Maps, a name that is not a String, a blank name) is not in `mealsWithoutItems` today and adds no food; it adds no itemised day either. `mealsWithoutItems` is unchanged.
- `TopFoods.favourites` (`List<FoodStat>`, default `const []`): **the rule for "a favourite"**: a food logged on `kFavouriteMinDays` = 3 or more distinct days in the window, taken from the full list (not from the shown top 8), most days first, then count, then name (a total order: names are distinct within one answer), cut to `limit`. By days, because `count` counts items: two eggs entries in one meal are a count of 2 and one day.

```dart
const int kFavouriteMinDays = 3;
const int kFavouriteMediumDays = 7;
const int kFavouriteHighDays = 14;

/// How much food logging stands behind [foods] (all slots, or one slot).
FactConfidence favouriteFoodsConfidence(TopFoods foods)
```

By `itemisedDays`: under 3 `notEnoughData`; 3 to 6 `low`; 7 to 13 `medium`; 14 or more `high`. The confidence is about the sample; the favourites are the list. Fourteen itemised days with fourteen different foods is a `high`-confidence **empty** list ("no usual food at this meal"), which is a fact, not a gap. Under 3 itemised days the list is empty by construction. The window is the caller's (`fromDay` / `toDay`), as today. Evidence F10: 11 of 25 account-and-slot pairs reach 3 days in 28, one reaches 7. Proposals under OQ-AS2.

What adds up across the four slots, and is tested with `limit` raised above the number of foods: the sum of all `count`s and `mealsWithoutItems` (integers, equal to the default answer's) and the sum of all `protein` and of all `calories` (doubles added in another order, equal within 1e-9). What does **not** add up, and the plan does not claim: per-food counts by shown name (the plural fold and the shown spelling are decided inside each run: "eggs" at lunch and "egg" at dinner are two names per slot and one in the default list), `itemisedDays` and `days` (one day can hold two slots), shares.

### D6. The protein-short meal (in `V`)

```dart
const int kProteinShortHighDays = 14;

typedef ProteinShortMeal = ({String slot, int gapG, int addG, int targetG});

/// [confidence] is notEnoughData when there are under kSlotMinDays full days
/// OR no protein target above 0: then nothing can be said and [meal] is null.
/// With a usable confidence, a null [meal] means no meal is short.
typedef ProteinShortFact = ({FactConfidence confidence, ProteinShortMeal? meal});

ProteinShortFact proteinShortFact(List<JudgedDay> days)
```

`proteinShortFact` holds the body of `slotProteinLine` up to its sentence, moved, not rewritten: the two early returns (no averages; no target or a target of 0 or less) become `(notEnoughData, null)`; `total >= need` becomes `(confidence, null)`; otherwise `slot` = the lowest of breakfast / lunch / dinner (strict `<`, so the first wins a tie), `gapG = ((need - total) / 5).ceil() * 5` from the unrounded numbers, `addG = min(gapG, kSlotGapCapG)`, `targetG = target.protein.round()`. `slotProteinLine` becomes: `final m = proteinShortFact(days).meal; if (m == null) return null;` and the same sentence from `m.slot`, `m.addG`, `m.gapG > kSlotGapCapG` and `m.targetG`: the same text for every input (T1). `slotProteinAverages` and `kSlotMinDays` are not touched.

Confidence when there is a target: by full days (`j.isComplete`, the set `slotProteinAverages` uses): 3 to 13 `medium`, 14 or more `high` (`kProteinShortHighDays` = 14). The existing rule already shows the line at 3 full days (founder-accepted with Nutrition History), so 3 is the usable bar and there is no `low`. The `high` step at 14 is new, a proposal under OQ-AS2; the design's row 111 ("the existing rule") is amended to say so. One function carries both the answer and its confidence, so a reader cannot print "no meal is short" for a user who has no target.

### No flag (the OI's expectation, confirmed)

No surface reads the new functions or fields (T3), and the three edited functions are output-identical in every existing field: `topFoods` without `slot`, `buildNutritionDays`, `slotProteinLine` (T1, written and run green on the base commit before any product edit, and unchanged after). Design principle 6 covers user-visible or prompt-visible changes; there is none, and §4.6's protocol is for payment, sync, auth, AI prompt and plan generator paths.

### Rule 25

No server code states any of the three facts (F8), so there is no port and no row in `docs/architecture/coach-one-rule.md`. The registry says so, repeats the design's note (if the coach ever states "good logging days" from the server's own day builder, that needs a port), and names the neighbouring server number "days logged" as a different fact.

## Tests (written first)

| # | File | What |
|---|---|---|
| T1 | `test/contracts/nutrition_history_as1b4_characterisation_test.dart` | Green on the base commit, unchanged after. **(a) `topFoods` with no `slot`** against a reference copy of the base body kept in the test file, with copies of the three private names it uses (`_n`, `_FoodAcc`, `_kindKey`); the public helpers it calls (`countedRow`, `rowDay`, `foodNameKey`, `foodFamilyOf`, the `kConcentration*` constants) are imported, are not edited by this landing and have their own tests. The copy is verbatim but for ONE addition, said in its header: an optional `Set<String>? hits` it adds a label to inside each branch the test must prove reached (internal branches cannot be seen from the output). No condition of the body is changed: where one `||` or `&&` covers several cases (`items` not a List or empty; the concentration guard) the label is chosen inside the taken branch by re-testing the same values. Branches that live in an imported function (`countedRow` dropping a saved meal, `foodFamilyOf` rejecting a name) cannot be recorded in the copy; the test reads them off the input (the fixture holds a saved meal; `foodFamilyOf('egg free cake')` is asserted `(false, null)` and `foodFamilyOf('Coconut milk')` `(true, null)`). Compared with exact equality (same additions in the same order, so a reordered sum shows) on the 7 `FoodStat` fields of base (`name`, `count`, `protein`, `calories`, `kinds`, `isFamily`, `proteinShare`) in both lists, `mealsWithoutItems` and `concentration`; over two hand fixtures and 300 generated row lists (a seeded generator over a small vocabulary of names, slots, dates in and out of range, item shapes), each also at `limit: 3`. The test asserts `hits` holds every label: `items` not a List; `items` an empty List; an item that is not a Map; a name that is not a String; a name empty after `foodNameKey`; a family row; a family row with 2 or more kinds; a matched pattern with no family (`coconut milk`); a name the family rule rejects (`egg free cake`); a plural folded; a plural with no singular present; a key under 3 characters ending in `s`; a spelling tie; a row before and a row after the range; a saved meal; a typeless row with items and one without; more than 8 foods; a protein-0 food; `concentration` set; and each way it stays null (under 10 items; item protein 0; day protein 0; item protein under half the day protein; 60 % reached only past 5 foods). **(b) `buildNutritionDays` and `firstMealDay`**: all ten existing `NutritionDay` fields as literals over a fixture with meal rows in every slot, the type values `''`, `'Breakfast '`, `'mid_morning'`, `'Lunch'`, a present-null key, a number, a List, a day logged only by a typeless row with calories, a day logged only by a 0-kcal meal row, a day holding only a legacy override row, a water-only day (no row), a saved meal with a type, rows out of range; `firstMealDay` over lists whose earliest row carries each of those type values in turn. **(c) `slotProteinLine`** against a verbatim reference copy of the base body over a stated grid: slot proteins from {0, 7.5, 20, 22.5, 33} for each of the four slots, targets {none, -5, 0, 61.4, 100, 120.5, 180}, full days {2, 3, 5}: 5^4 x 7 x 3 = 13,125 cells; plus named rows with a non-complete day among the full days and with no target on the last day (`latestTarget` walks back). The test counts and asserts that the grid reaches: a sentence and a null; both tails; each of the three slots as the lowest; a two-way and a three-way tie that reach a sentence; `total == need` exactly (four slots of 22.5 against a target of 100: 90 = 90, checked in floating point); a gap of exactly 30 (target 180, total 132) and of exactly 35 (target 120.5, total 73.5). Plus literal sentences for both tails, the cap, a tie, a rounded target. Retirement: a later landing that changes the sentence on purpose deletes (c)'s reference in that same batch. |
| T2 | `test/features/nutrition/logging_facts_test.dart` | `mealRowSlot` table (String types incl. `''`, null, missing, a number). `mealSlots`: typeless row with calories (in `caloriesBySlot`, not in `mealSlots`, day logged); legacy override row (`caloriesBySlot == {'snacks': 0.0}`, `mealSlots` empty, not logged); two rows in one slot; `mealSlots.add` throws; a hand-built `NutritionDay` has an empty `mealSlots` and keeps one passed to it; the two statements of D2 over every fixture. `isGoodLoggingDay`: 0 to 4 slots; lunch + typeless row with calories is not good; lunch + override row is not good; lunch + 0-kcal breakfast row is good. `loggingConsistency`: the worked window (2026-11-22 in, 2026-11-21 out, 2026-12-19 in, today out, a future day out; `fromDay` / `toDay` literal); a history that starts on `todayKey` and a list of future days only (windowDays 0, `weeks` empty, bounds null); a history of 10 days (windowDays 10, `perWeek = goodDays * 7 / 10`, `low`); each confidence edge (6, 7, 13, 14, 27, 28) **with 0 good days and with every day good**; `perWeek` null under 7; an unsorted list, a duplicated key (last wins, both orders), a gap, a non-key date, an empty list, a bad `todayKey`; `weeks`: four blocks on a full window with literal `fromDay`s and a different `goodDays` in each, a good day on each block's first and last day (in exactly one block), a block cut by the history start as a literal (history from 2026-12-10, today 2026-12-20: the block with `fromDay` 2026-12-06 and `days` 3), a block before the start left out, the blocks' `days` and `goodDays` adding up to `windowDays` and `goodDays` over every fixture, `weekendGoodDay` on a Saturday / a Sunday / a Friday; `meetsLoggingAsk` at 2 and 3 good days, true with no weekend day, false on a 6-day block; `kGoodLoggingDaysAskPerWeek == 3`. `topFoods(slot:)`: each slot as literals; `'snack'`, `''`, `'Lunch'`, a typo give `const TopFoods()`'s values; a typeless row in no slot; the four sums of D5 over both T1 fixtures with `limit: 1000` (integers equal, doubles `closeTo` 1e-9); shares within a slot with protein above 0 sum to 1 (`closeTo`); a slot-scoped `concentration`: a lunch slot with 10 or more items and a concentration, plus dinner rows whose protein makes the all-slots day protein more than twice the lunch item protein, so `topFoods(slot: 'lunch').concentration` is set and the all-slots one is null; `itemisedDays` (two itemised meals on a day count once; an item-less row, a junk-only row and a day out of range do not count; an itemised dinner with an item-less lunch gives lunch 0); `FoodStat.days` (two entries in one meal: count 2, days 1; a plural and its singular logged on one shared day and one day each: 3 days, not 4; a family's days); `favourites` (2 days out, 3 days in; order by days then count then name, with a fixture tied on days and count; a favourite outside the top 8 by count is still listed; cut to `limit`). `favouriteFoodsConfidence` edges (2, 3, 6, 7, 13, 14), and the 14-days-14-foods case (`high`, empty list). `proteinShortFact`: the four fields against literals incl. targets 120.5 and 120.4999, gaps of 30 and 35, `total == need`; `(notEnoughData, null)` with no target, a target of 0, a negative target, 2 full days; `(medium, null)` when not short; confidence edges (2, 3, 13, 14 full days; a non-complete day does not count). |
| T3 | `test/contracts/athlete_state_registry_test.dart` (extended) | `_ruleFileImporters['fact_confidence.dart']` becomes `{weight_trend.dart, H, V}` (F9; without it the existing AS1b3 test fails). The registry rows name each function, its file and its tests (the `wants` map). **No reader yet:** in the sources of `lib/` read as code (`codeOnly`: comments out, strings kept for this scan; the first version used the file's per-line `_strip`), `\b<name>\b` for `isGoodLoggingDay`, `loggingConsistency`, `meetsLoggingAsk`, `LoggingWeek`, `favouriteFoodsConfidence`, `itemisedDays`, `proteinShortFact`, `ProteinShortMeal`, `kProteinShortHighDays`, `mealSlots`, `mealRowSlot` occurs only in `H` and `V` (the field names `favourites` and `days` are not in this name list: they have their own scan, `foodFieldReaders`) (word match, so a tear-off, an alias, a `show` clause and a re-export are seen); every `\btopFoods\b` outside `H` is followed by `(` (no tear-off) and its paren-balanced argument text holds no `slot`. AS2 changes these pins when it adds the reader. **One typed copy:** in stripped `H` (the file's `_strip` removes comments, so the two doc-comment mentions go) the quoted key `meal_type` (either quote) occurs exactly once in the whole file and exactly once in the slice of `mealRowSlot` (from its signature to the first `\n}\n`, the device `profileReads` uses); zero times in `V`; under `lib/features/nutrition/` the only file that types the key next to an `is String` / `is! String` test is `nutrition_repository.dart` (`mealsForDay`). This is a tripwire for a re-typed copy, not a proof of behaviour (T2 is). The new allowlist entries are the exact path strings of `H` and `V`. The paren scan reads `codeOnly` text with the string text blanked and the code of an interpolation kept (the first version blanked strings with a regex after `_strip`, which hid a call inside an interpolation and cut a line at a `//` inside a string). Each scan has liveness cases with planted text: a double-quoted key, a variable copy, `.containsKey('meal_type')`, `x['meal_type'] is String` in a third file, a multi-line `topFoods(` call with nested parens and `slot:`, a call whose string argument holds `)` and the word `slot` (not a hit), a tear-off, a name inside a comment (not a hit). **After the code review and its delta round (Review log):** `foodFieldReaders` flags any use of the word `favourites` in code outside `H`, and, in a file that holds a food list, a `.days` whose receiver is not the History data and a `days` field pattern. The typed-copy scan still uses `_strip`. |

Mutation proof (rule 21): one mutant at a time in a scratch worktree, each edit confirmed applied, a compile failure is no proof. At least: each of the three D1 sites reverted to count typeless rows; the slot sums skipped for a typeless row; `mealSlots` filled from `mealSlotOf` for every counted row; `mealSlots` handed out modifiable; `>=` to `>` and 2 to 1 / 3 in `isGoodLoggingDay`; the window's two edges moved by one, today included, a future day included, first-entry-wins for a duplicate, `windowDays` from the list length; each confidence edge of D4, D5, D6 moved by one; D4's confidence taken from `goodDays`; `perWeek` over 28 instead of `windowDays`; a block's start off by one, `weekendGoodDay` on any day, each clause of `meetsLoggingAsk` dropped, a weekend clause added to it; `windowDays` without the `+ 1`; a block's `goodDays` taken from the whole window; the bounds swapped or left null on a full window; the slot filter dropped, inverted, applied when `slot` is null, placed after `dayProtein +=`, compared through `mealSlotOf`; `itemisedDays` counted before the slot filter, counting rows, counting an item-less row; `FoodStat.days` counting items, not merged by the fold, merged as a sum of sizes; `favourites` from the shown list, at 2 days, ordered by count first, name order reversed; an unknown `slot` normalised through `mealSlotOf`; in D6 the tie order, `ceil` to `round`, the cap, the 90 % share, `round` to `truncate` on the target, a usable confidence with no target, with a target of 0, under 3 full days; `kProteinShortHighDays` at 13 / 15. The PR carries the log.

## Registry, docs

- `docs/architecture/athlete-state.md`: three "Rules" rows (good logging day and the ask: `isGoodLoggingDay` over `NutritionDay.mealSlots`, `meetsLoggingAsk`, slot rule `mealRowSlot`, the one series a reader passes; favourite foods per meal: `topFoods(slot:)` and its `favourites`; protein-short meal: `proteinShortFact`, called by `slotProteinLine`), every "Rules" row with "Readers: none until AS2" (and, for the protein-short meal, `slotProteinLine`), three "Learned facts" rows with the bars of D4 to D6 ("high = a full window of history; 0 good days is a confident 0"), the sentence "The good-logging-day function ... arrive with AS1b4" replaced, and a short section with D1's decision, the F10 numbers and their query date, the "good is not complete" limit, the one-day window offset against the weight trend, the rule-25 note and the neighbouring "days logged" number.
- The design: row 110 and G5 amended to D1's decision (the slots that hold a meal row; a row with no meal type is in no slot); row 111 amended (favourite = 3 or more distinct days; the protein-short `high` step at 14 full days is new), each citing this plan.
- `lib/features/nutrition/CLAUDE.md` (`nutrition_history` row): one sentence naming the functions and `mealSlots`. `docs/naming_conventions.md` §9 ("Athlete state"): the terms *meal row*, *good logging day*, *the logging ask*, *mealSlots*, *favourite food*, *protein-short meal*.
- `docs/sot_registry.yaml`: the `nutrition_history` concept gains the new method names, a note on `mealSlots`, and T2 under a sibling key `behavioral_test_path_facts:` (one `behavioral_test_path:` per concept; Gate 42 resolves both on disk); its reader entries cite `1-9999` and need no move; the prose cite at `:20905` ("buildNutritionDays 120, dayStatusOf 227") is re-read and corrected to the new lines; every other `line_range` / `line` cite of `H` and `V` is mapped through the diff's hunks, again after the last edit.
- `backups/context_artifact_sizes.json`: `dart run scripts/check_context_artifact_budget.dart` after the doc edits, `--record` if a tracked doc moved on purpose.
- Board: OI-712 moves to `closed_issues.md` with its outcome (the commit carries `closes-oi: OI-712`); OI-706 gains the F10 finding (a good logging day is not a complete day; AS4a decides whether the burn fact needs both), the window offset, the names `meetsLoggingAsk` / `kGoodLoggingDaysAskPerWeek`, and that the weekend condition of the burn bar is read from `LoggingWeek.weekendGoodDay` (the ask itself has none; the design's burn row says "3 good days a week for 4 weeks, a weekend day included (the same 3 days the app asks for)", which can also be read as a weekend day inside the ask: AS4a settles that reading with the founder).

## Tier, reviews, landing

Not a bug fix (`feat`): no diagnose doc. Tier **M** (two product files under `lib/features/nutrition/**`, but the whole diff is over 100 lines): plan review ×2 by context-blind reviewers (round 2 on the post-round-1 plan), the full local gate loop and whole-project analyze before each code review dispatch, the full suite from CI (`land_pr.sh --ci-only`). Blast radius `feature` (F11; round 1 seat A re-derived it from `docs/blast_radius.yaml` for every touched path): no B-pass and no plan-review record are required; one context-blind code review of the diff is still run, with its own mutants. Landing: `safe_commit.sh` (message with `closes-oi: OI-712`), PR, CI green, `land_pr.sh`, main CI watched, worktree retired.

## Rollback

Revert the one commit. Nothing is stored, sent or shown; no other landing depends on it yet.

## Review log

**Round 1 (2026-12-20, two context-blind seats, both `needs-changes`; reports kept with the PR).** Seat A (ground truth): F1 to F3, F5 to F8 and the tier confirmed against the code; all proposed names free. Seat B (design): D1 confirmed ("F3 and F4 are true in the code, and the chosen rule is right"); the OI-706 hand-off judged a scope line, not a deferral. Findings and what changed:

| Finding | Disposition |
|---|---|
| R1A-1 (P1) the registry test allows `fact_confidence.dart` for `weight_trend.dart` only | F9, T3: allowlist widened |
| R1A-2, R1B-2 (P1) "the four slot counts add up per food" is false (plural fold and shown name are per run; `limit` cuts) | D5: claim restated on totals, `limit` raised; what does not add up is listed |
| R1B-1, R1A-4 (P1) null from `proteinShortMeal` also meant "no target" | D6: one function `proteinShortFact`; no target is `notEnoughData` |
| R1B-3 (P1) no rule for which foods are favourites | D5: `FoodStat.days`, `TopFoods.favourites`, `kFavouriteMinDays` (by distinct days, not item count) |
| R1A-3 (P2) the D2 snippet could drop the slot sums for a typeless row | D1 table: the sums run for every counted row; T1(b), a mutant |
| R1A-5 (P2) the `high` step at 14 departs from "the existing rule" | D6: marked a proposal; design row 111 amended |
| R1A-6 (P2) the registry step covered line numbers only | "Registry, docs": method names, the `mealSlots` note, the prose cite at `:20905` |
| R1B-4 (P2) `itemisedDays` ambiguous | D5: defined at `items++`; junk-only rows named; T2 |
| R1B-5 (P2) `loggingConsistency` undefined on odd lists; two callers, two rates | D4: window on keys, every list defined, the one series named |
| R1B-6 (P2) one-day offset against `weightTrend` | D4, registry, OI-706 |
| R1B-7 (P2) AS4a needs per-week counts and a weekend flag | D4: `weeks`, `meetsLoggingAsk` |
| R1B-8, R1A-10 (P2 / P3) T3's pins weak | T3: key count inside `mealRowSlot`, word-match names, paren-balanced `topFoods` scan, liveness cases; called a tripwire |
| R1B-9 (P2) guarantees and mutants with no test | T2 and the mutant list extended (unmodifiable set, confidence from `goodDays`, future day, target rounding, gap 30 / 35, `total == need`, `itemisedDays` scope) |
| R1B-10 (P2) T1 misses branches | T1: reference copy for `topFoods`, stated grid, coverage counts asserted, (b) widened, retirement of (c) stated |
| R1A-7 (P3) `closes-oi` trailer | Landing line |
| R1A-8, R1B-12 (P3) a blank or mistyped `slot` read as `snacks` | D5: the parameter is not normalised; any other value gives the empty answer |
| R1A-9 (P3) a further typed copy in `mealsForDay` | F2; D1 "left alone, on purpose"; T3 names it |
| R1A-11 (P3) live figures not verifiable by a reviewer | F5 says whose queries they are; the query texts go into the PR |
| R1B-11 (P3) the existing test does not assert the slots | F3 reworded; T2 asserts it |
| R1B-13 (P3) a hand-built day has no `mealSlots` | D2 doc comment |
| R1B-14 (P3) closure ledger | Scope: one unit, no ledger |
| R1B-15 (P3) "days logged" on the server | F8, Rule 25, registry note |

**Round 2 (2026-12-20, two fresh context-blind seats, on v2).** Seat A: `converged` ("All 22 Review-log rows have their disposition in the plan body. All 26 round-1 findings have a row. The D1 before/after is output-identical for every field value I traced. The D4 arithmetic, the D5 sums and the D6 text all check out, and all new names are free"), 6 P2 and 8 P3. Seat B: `needs-changes` on one P1 in a described test, 6 P2 and one P3 group; checked clean: the allowlist widening keeps every existing registry test green, no new name occurs in `lib/`, tier, the `closes-oi` flow, test runtime, the design amendment. What changed:

| Finding | Disposition |
|---|---|
| R2B-1 (P1) T1(c)'s grid held no `total == need` cell (needs 55.26 / 90 / 108.45 / 162 cannot be summed from {0, 7.5, 20, 33}) | T1(c): 22.5 added (4 x 22.5 = 90 against target 100), the cell count stated (13,125), the gap-30 and gap-35 cells named |
| R2A-1 (P2) the record gave AS4a counts but not the window | D4: `fromDay` / `toDay` in the record |
| R2A-2 (P2) the weekend clause is the burn bar's, not the ask's | D4: `meetsLoggingAsk` is "3 a week" only; `weekendGoodDay` stays as data; OI-706 note |
| R2A-3 (P2) "from first to last" not said inclusive | D4: both included, `last - first + 1` |
| R2A-4, R2B-6 (P2) double sums need a tolerance | D5, T2: `closeTo` 1e-9 for protein, calories, shares |
| R2A-5 (P2) "the empty answer" undefined | D5: exactly `const TopFoods()` |
| R2A-6 (P2) two window cases missing | T2: history starting today; future days only |
| R2B-2 (P2) the "exactly H and nutrition_repository.dart" pin false after the edit | T3 reworded: only `nutrition_repository.dart`; key once in `H`, inside `mealRowSlot` |
| R2B-3, R2A-9 (P2 / P3) T1(a) could not see internal branches; branch list incomplete; `eggplant` is not the rejected branch | T1(a): `hits` recorder in the reference copy (its one deviation), private names listed, branch list completed, `egg free cake` / `coconut milk` named |
| R2B-4 (P2) T1(b) lacked a 0-kcal-only day, a water-only day, `firstMealDay` over type values | T1(b) |
| R2B-5 (P2) no slot-scoped `concentration` fixture | T2 |
| R2B-7 (P2) a second `behavioral_test_path:` would be a duplicate key | "Registry, docs": `behavioral_test_path_facts:` |
| R2A-7, R2B-8 (P3) block `days` is 1 to 7; sums of blocks | D4, T2 |
| R2A-8 (P3) `kProteinShortHighDays` only in prose | D6 code block, T3 names, mutants |
| R2A-10 (P3) shares do not sum to 1 for a protein-0 slot | T2 qualified |
| R2A-11 (P3) readers hold `List<JudgedDay>` | D4: a reader maps `.day` |
| R2A-12 (P3) ledger wording | Scope |
| R2A-13 (P3) tier measured on a short path list | F11: re-measured on the full list (`feature`) |
| R2A-14 (P3) the field name `weeks` is a common word (a record member, no clash) | T3's word scan leaves it out |
| R2B-8 (P3, a group) string literals in the paren scan; slice device; guarantees with no test (hand-built `mealSlots`, block sums, name tie-break, union of days, per-block counting); "Readers: none until AS2"; context budget | T3, T2, mutants, "Registry, docs" |

**Round 3 (2026-12-20, one fresh context-blind seat, on v3): `converged`**, no P0 or P1. Checked clean: all 20 round-2 rows are in the body and all 22 round-2 findings have a row; T1(c)'s arithmetic, every promised cell and the 13,125 count; D4 worked by hand for four histories (the blocks add up to `windowDays`); D5's `const TopFoods()` and the total order; the two example names; T3's three pins. Folded: R3-1 (P2) a cut block's `fromDay` is the nominal start, with a literal case in T2; R3-2 (P2) which T1(a) labels are recorded inside the copy and which are read off the input; R3-3 (P3) two label slips in the round-2 table; R3-4 (P3) the design's "(the same 3 days the app asks for)" quoted in the OI-706 note.

**Code review (2026-12-20, one context-blind seat on commit `8516a75bd`, CI green): `accepted`**, no P0 or P1; report kept with the PR. Checked clean by the seat: T1 passes on the base files and T2 does not compile there; both reference copies equal the base text; 17 probes of `loggingConsistency` match D4 and the blocks add up every time; `proteinShortFact`'s sentence equals the base for every traced input; the cites 140 and 254. The seat ran 19 numbered mutants (16 real, 3 no-ops); 5 survived, and each now has a test that reddens it (re-run by the author in a scratch worktree, log with the PR). Folded in the same landing:

| Finding | Where it is closed |
|---|---|
| CR-1 (P2) every fixture had a Sunday as today, so `weekendGoodDay` by place in the block survived | T2 "weekendGoodDay reads the calendar day, not the place in the block": a Wednesday today, and all seven weekdays as today (8 weekend days in every window) |
| CR-2 (P2) every window fixture was a continuous series, so `earliest` read from in-window keys only survived | T2 "a sparse list": `[2020-01-01, 2026-12-19]` is a 28-day `high` window; a single old key is a full window with no good day; an in-window earliest key cuts it |
| CR-3 (P2) the "then count" order of the favourites was unpinned | T2 "tied on days: the food with more entries leads, whatever its name" (two and three foods) |
| CR-4 (P2) no scan for a reader of `TopFoods.favourites`; a `topFoods(slot:)` call inside a string interpolation was invisible | T3 `foodFieldReaders` (`.favourites`, an object-pattern field, and a `.days` whose receiver is not the History data in a file that holds a food list: `FoodStat.days` had the same gap) with liveness cases; T3 `codeOnly` keeps interpolation code; the real tree's one plain call and the data's `.days` are asserted to be seen |
| CR-5 (P2) a comment said "weekend day logged but not good" over a good Thursday | T2: the Thursday is labelled, and the case is Monday good with the block's Sunday and Saturday logged in one slot |
| CR-6 (P3) `isGoodLoggingDay` also reading `logged` survived | T2 "it reads the slots alone, never the logged flag" |
| CR-7 (P3) `_strip` ran before the string blanking (`'a//b'` cut the line); a raw string ending in a backslash | T3 `codeOnly` is one pass that knows strings, raw strings and triple quotes; liveness cases for both; `loggingFactMentionsOutsideHomes` reads it too |
| CR-8 (P3) design G5 quoted the base line numbers | design G5: current numbers, the first-read ones kept as a note |

**Delta review (2026-12-20, one fresh context-blind seat on the fix commit `d0fb7769c`, CI green): `accepted`**, no P0 or P1; report kept with the PR. Checked clean by the seat: the commit touches no file under `lib/` or `supabase/`; all five surviving mutants of the first review now redden, each on the test written for it, and every literal of the new tests is right; `codeOnly` agrees with the analyzer's own scanner on every `.dart` file under `lib/` (813), `test/` (220) and `scripts/` (comment-stripped text, identifier sequence, brace balance) and on 37,396 random inputs that lex cleanly; the prefilters cannot skip a file a scan would hit. The seat ran 30 mutants; 7 survived, 6 of them towards a false alarm. Folded in the same landing:

| Finding | Where it is closed |
|---|---|
| D-1 (P2) four pattern forms of a `favourites` read, and every pattern form of a `FoodStat`'s `days`, passed the scan | T3 `foodFieldReaders`: any use of the WORD `favourites` in code outside `H` (no file uses it today, so the scan is closed on every side instead of listing shapes); for `days`, the short field pattern and the word inside the parentheses after `FoodStat`; nine liveness lines |
| D-2 (P3) a `FoodStat` in a local named `data` passes the receiver rule | a stated limit of the tripwire, written into the scan's own comment beside the other one (a file that names none of the four food words) |
| D-3 (P3) seven unpinned details of the scans | T3 liveness lines: an `r` that ends a word is not a raw prefix; a name in plain string text is a mention (the stricter reading, now stated); `data?.days` and `data!.days`; white space and a line break before the call paren; `slotted`, `timeslots`, `daysAgo`, `favouritesCount`, `myfavourites` are not the words |
| D-4 (P3) the T3 row above still described the first version of the scans | reworded in place |
| D-5 (P3) the seat could not see the mutant log "on the PR" (it had no network tool) | the 15-mutant log and the 94-mutant re-run are comments on the PR, posted before and during its round |

