# Remember the amount Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

Version 3 (2026-12-24): review 1 (0 P0, 1 P1, 5 P2) and review 2 (0 P0, 0 P1, 8 P2; "converged after these corrections"), one context-blind seat each, are folded in. Added after review 2 and so for the code review to check: the ml line in Task 2.

**Goal:** A food logged with the AI tab, the photo scan or the coach keeps the amount the AI named ("2 rotis"), and a past meal shows it.

**Architecture:** One optional text per logged item, `amount_text`, carried by `FoodItem` through every copier. The slot sync carries it as one optional key on the cloud entry, the way step 6d-ii carries the unknown markers (`docs/plans/custom-food-slot-carry.md`). It is a label: no total, key, hash or signature reads it.

**Tech Stack:** Flutter, Hive, the existing slot sync. No migration, no Edge Function deploy: `nutrition_slot_put` stores `p_entries` as sent (migration 181), `restore_bundle` returns whole rows.

**Spec:** `docs/superpowers/specs/2026-12-24-meal-history-by-day-design.md`, "Second part". Founder's go for the plan: 2026-12-24.

**Branch:** `food-amount-text`, after `meal-history-by-day` is merged (shared files: `nutrition_write_source.dart`, `past_meals.dart`). **Execution mode:** inline. **Tier:** L (sync), blast radius `platform` (`nutrition_slot_engine.dart`, `nutrition_slot_remote.dart`): two plan reviews, code review and record.

## What is lost today

| Source | The AI's amount | Where it is dropped |
|---|---|---|
| AI tab | `items[].quantity`, "1 scoop, 2 rotis, 100g"; shown on the breakdown card (`AiFoodItem.quantity`) | `AiBreakdownNotifier._saveMealOnce` (`nutrition_provider.dart`): `quantityG: item.quantityG ?? 100.0`, the text is not passed |
| Photo scan | `items[].quantity`, "1 bowl" | `_EditableItem.fromMap` (`scan_meal_section.dart`) never reads it; the save writes 100 |
| Coach tool | `items[].quantity`, "2 katori" (`food_parser.ts`) | `coachItemsFromParsedMeal` (`coach_meal_log.dart`) never reads it; writes 100 |

Search, barcode and the coach's `log_food` tag store real grams or name no amount. Live data, 2026-12-24: 511 of 534 stored foods are exactly 100 g, 510 of them with no number in the name.

## Global Constraints

- The key is present only when non-empty: a row without an amount stays byte-identical in Hive and in the push.
- `nslotCanonicalText` does NOT read it. Reason: an older build rewrites a slot from its fixed key set; signed, that loss would always travel back and delete the text on the phone that logged the meal. Unsigned, an entry nobody else changed keeps its text there (equal signature = `keepLocal`, `nutrition_slot_merge.dart:197`). The text never changes on its own, so nothing needs a push because of it. The cases where it is still lost are under Stated limits.
- No new switch (CLAUDE.md 4.6): a row without an amount stays byte-identical in Hive and in the push, and `disable_nutrition_slot_sync` stays the old path. A switch on the payload alone would only add a way to lose the text.
- `_stableItemsHash` and every total ignore it.
- One rule cleans every value, on write and on read; one constant per key (local `amount_text`, cloud `qi`).
- No reader of the coach or of an Edge Function gets the text (rule 25: nothing the coach states changes).

## Review Focus

1. The AI answers without a quantity, or with "1 serving", a number, a list, 300 characters or a broken character: the meal still shows and saves, nothing wrong is stored, and the slot still syncs.
2. The user corrects a scanned food (name, calories or a macro): the AI's old amount must not stay with it.
3. A meal with two entries whose items the server returns shuffled: each amount stays with its own food.
4. An older app version logs into the same slot, or edits the entry: no loop, no text on a wrong food; in the first case the phone that logged the meal keeps its text.
5. A saved meal, a recent food, a moved food and LOG AGAIN all keep the text.

---

### Task 1: The rule and the item

**Files:** Create `lib/core/services/logged_amount_rules.dart`. Modify `lib/core/services/nutrition_write_source.dart` (`FoodItem`), `docs/blast_radius.yaml` (the new file: `platform`), `test/contracts/blast_radius_sync_engine_platform_test.dart`. Tests: `test/contracts/logged_amount_rules_test.dart`.

**Interfaces (produces):**

```dart
const String kItemAmountKey = 'amount_text';
const String kEntryCloudItemAmountKey = 'qi'; // old rows hold it: never change
const int kAmountTextMaxRunes = 40;
String? cleanAmountText(Object? v);
class FoodItem { final String? amountText; } // fromMap / toMap through cleanAmountText
```

`cleanAmountText`, in this order: not a String gives null; whitespace runs become one space, then trim; a control character or an unpaired surrogate gives null (Postgres refuses such text in a jsonb value, and the whole slot would then never be backed up); no letter and no digit in it gives null (`[\p{L}\p{N}]`, unicode: a text of invisible characters would show an empty line and hide the real grams; other format characters stay, Indic scripts need the joiners); longer than 40 characters gives null; `1 serving` and `1 serving (estimated)` (any case) give null, because the first is the app's own fallback for a missing amount and neither says anything.

- [ ] Failing tests: every step above, among them 45 characters that clean to 38 (kept), a NUL, a lone surrogate, U+200B alone, "½ cup" and an amount in Hindi (kept); junk through `fromMap` alone and through `toMap` alone; `toMap()` of an item without it has exactly today's keys; `fromMap(toMap())` keeps it; `computeLogKey` is equal with and without it. Implement. Commit.

### Task 2: The three writers and every copier

**Files:** Modify `nutrition_provider.dart` (`_saveMealOnce`, and the parse at `item['quantity'] as String?`), `scan_meal_section.dart` (`_EditableItem`), `lib/features/ai_coach/services/coach_meal_log.dart` (`coachItemsFromParsedMeal`), `relogItem` (its 0 g branch builds the item by hand; `nutrition_write_service.dart` needs no edit, its copiers take whole maps or go through `FoodItem`). The AI tab and the coach change in ONE commit: `coach_vs_screen_meal_log_parity_test.dart` compares their items field for field with "2 katori" on both sides. Test: `test/contracts/logged_amount_writer_to_reader_test.dart`.

- **Scan:** `_EditableItem.fromMap` remembers the six texts it put into the fields (name, calories, protein, carbs, fat, fibre); the amount is kept only while all six are still equal at save. Never compare parsed values with the AI's map: the editor shows 0 and a missing value as an empty field and fills in blank calories from the macros, so an untouched food would lose its amount. The new argument goes after `quantityG` (`counter_increment_on_analyse_test.dart` looks for `quantityG: 100.0` within 1,600 characters of `_save()`; it is at 1,427). The scan screen has no amount field and does not show it, so a user who saw "1 roti" too little can only correct the calories; the amount must then go.
- **AI tab:** passes `item.quantity`, also after the user corrected the numbers. There the card shows the amount next to the numbers, it is usually the user's own words, and the name cannot be edited. The parse takes a String as it is and a finite number as its text ("2"); anything else becomes the card's `1 serving`. Today a number or a list there throws and the user reads "Could not analyse" (existing defect, closed here with a diagnose-doc that cites the registered concept `saved_food_resolution`, whose readers list `analyse`).
- **Search:** `logFood` stores `"<amount> ml"` when `customFoodServingUnit(food)` is `ml`. A logged item keeps no unit, so a drink would otherwise read "250 g". Every other searched food keeps its grams and gets no text.
- The coach passes `e['quantity']`. An item resolved against a saved food keeps both its real grams and the server's text ("250 ml").

- [ ] Failing tests, real Hive, through the real save functions: "2 rotis" from the AI tab; a scanned item untouched, also with fibre missing, with a macro of 0, and with 0 calories beside macros (all kept); each of the six fields changed in turn (dropped); one added by hand (none); an AI answer with `quantity: 2` shows "2", with a list `1 serving`, and both still show the breakdown; "2 rotis" with the calories corrected on the card (kept); the coach's "2 katori"; a searched ml food ("250 ml") and a gram food (none); then through `relogItem` (a stored item of 0 g WITH a text, the branch that builds the item by hand), `relogMeals`, `moveMealItem` (both rows), `appendItemsToMeal`, `editLog(items:)`, `saveMealAsTemplate` and `relogSavedMeal`. Implement. Commit.

### Task 3: The sync carries it

**Files:** Modify `lib/core/services/sync/nutrition_slot_engine.dart` (`buildPayload`), `nutrition_slot_remote.dart` (`toLocalEntries`), `test/sync/nutrition_slot_harness.dart`. Test: `test/sync/nutrition_slot_amount_test.dart`.

- `buildPayload`: in the same loop as `ownUnknown`, one cleaned text or null per item; `entry[kEntryCloudItemAmountKey]` is that list only when at least one is not null.
- Always through the two constants, never the literals: `check_hive_map_field_drift.dart` flags a new `['...']` in these files.
- `toLocalEntries`: beside the `ui` block, item i of the entry gets the text when the cloud list's member i cleans to one; a non-list is ignored, an excess member too.

- The harness: `Dev.log` gains `amounts:` (item index to text). `Dev.content()` compares signatures and unknown markers and cannot see a lost text, so every test below asserts `amount_text` on the rows. The fake server (`nutrition_slot_fake_server.dart`) refuses a NUL and a lone surrogate inside `entries`, as Postgres does; today it takes them, so "the slot still syncs" would prove nothing.
- [ ] Failing tests: an entry without amounts sends today's exact keys; two devices, a two-entry slot with shuffled items, two foods per entry, BOTH entries with a text on a different position (a list read by the slot-wide index must fail; working shape: P3b in `nutrition_slot_unknown_marker_test.dart`); a non-Map item before a food with a text; equal signature with and without the text, and no further put; an old build's push of the slot: the first phone keeps its text, no loop; an old build's edit of the entry: the text is gone on both, no loop; an updated phone that pulled the entry before the update logs into the slot: the first phone keeps its text, no loop; a new phone gets the texts; junk in the cloud list; a raw row with 300 characters, a NUL and a lone surrogate sends none of them and the slot is stored. Run every `nutrition_slot_*` test, `nutrition_rebaseline_test.dart`, `nlog_food_name_reader_guard_test.dart`, `check_hive_map_field_drift.dart`. Implement. Commit.

### Task 4: Show it

**Files:** Modify `lib/features/nutrition/services/past_meals.dart`. Test: `test/features/nutrition/past_meals_test.dart`.

- `PastFood.amount` = the item's text through `cleanAmountText`, else `foodAmountText(grams)`. It may take two lines.

- [ ] Failing test: "2 rotis" wins over the 100 placeholder; "250 ml" over 250 g; neither gives null; a 40-character amount in the 320 dp, text scale 1.3 case of `test/widgets/meals_by_day_section_test.dart`. Implement. Commit.

### Task 5: Records

- [ ] SoT concept `logged_item_amount_text`; rows in `lib/core/services/CLAUDE.md`, `lib/features/nutrition/CLAUDE.md`, `lib/features/ai_coach/CLAUDE.md`; `docs/naming_conventions.md` (`amount_text`, `qi`); `docs/architecture/sync.md`; the prose rows of `buildPayload` and `toLocalEntries` in the registry (`:1054-1063`). Analyze, gate loop, PR, CI, code review, record, merge wrapper. Log a meal in the web build with the AI and look at it the way a past day shows it.

## Stated limits

- Meals logged before this change have no amount and cannot get one.
- A phone that already held a meal before it was updated never gets that meal's text (equal content is not exchanged again). Meals logged on the web between the web update and the new Android build show no amount on that phone.
- Any change in a slot (logging, editing, moving, deleting) made on a phone whose copy has no text removes the texts of that slot from the server. The phone that logged the meal keeps them, and the server gets them back when that phone next pushes the slot; a new phone set up in between would not get them.
- When such a phone edits or moves that very entry, the text is gone on the phone that logged it too. The same after a full rebuild of the nutrition sync (only after the kill switch was used, or a legacy write was seen).
- A drink logged by barcode or through the coach's `log_food` tag still reads in grams: neither gives a unit.
- A text over 40 characters is dropped whole, although the AI card showed it.
- The legacy sync path (kill switch `disable_nutrition_slot_sync`) does not carry the text.

It is a label: in every one of these cases the food, its calories and its macros are untouched.
