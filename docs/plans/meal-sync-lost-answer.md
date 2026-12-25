# Meal sync: a lost answer, and a name the database refuses (OI-740, OI-741)

Status: v1, 2026-12-25, with a finished draft on this branch. Tier L (sync engine). App only: no server file, no migration. Execution: inline, one worktree.

**In one sentence.** Before a phone sends a meal slot it writes down what it sends; when the answer never comes, a meal the user deleted since then stays deleted and a meal they took back stays, on every phone. And a food name with a broken character or over 200 characters no longer keeps its meal from being backed up.

## 1. What a user sees today
| What happens | Today | With this |
|---|---|---|
| Log a meal, the connection drops just as it is saved in the cloud, delete the meal | it is back at the next sync, on every phone | it stays deleted |
| Delete a meal, the connection drops, tap UNDO | the meal goes again at the next sync, on every phone | it stays |
| Delete one of two meals of a slot, the same, UNDO | the same loss | it stays |
| A food whose name holds half an emoji (a cut text) or U+0000 | that meal slot never reaches the cloud; nothing says so | it does, without that character |
| A food name over 200 characters (nothing in the app limits it) | the same | the first 200 characters reach the cloud; the phone keeps the whole name |

Not seen live: nothing reports it. It needs the server to store a write whose answer is lost (10 s, or the connection). The food history feeds the calorie cards, the daily burn, the Progress Review and the coach.

## 2. Facts
- F1 `NslotEngine._pushSlot` writes the ledger (`nslot_ledger_<date>`: revision and entry signatures, the base of the three-way merge) only from an answer.
- F2 `nslotMergeSlot` with a cloud state the base does not know: an entry that is in the cloud and not on the phone and not in the base is "new from another device" (rule 5 or 2: take it). An entry that is on the phone as in the base and gone from the cloud was "deleted by another device" (rule 2: remove it).
- F3 The server accepts a write only at the revision the phone names, and every accepted write moves the revision by one, over a delete too (migration 181). A delete of a slot that is not there answers "ok" and moves nothing.
- F4 A slot whose rows equal the ledger is not sent, and the skip index skips a slot whose revision and rows it has seen confirmed.
- F5 The signature and the payload both read an item's name as `(name ?? food_name).trim()`; the payload gives up on the whole slot (`nslot_slot_too_large`) when a name is over 200 characters. The server refuses `length(food_name) > 200`, and Postgres refuses U+0000 and unpaired surrogates in `text` and `jsonb`.

## 3. OI-740: the note of what was sent
**D1** A ledger slot gets an optional `o`: entry id to the list of signatures this phone gave that entry in writes ON TOP OF the slot's revision that it has no answer to; an empty text where it left the entry out. Written to the disk BEFORE the request goes out (`_noteSent`), one box write a request. Present only when there is something: an answered slot is byte for byte the one of today.
**D2** `nslotBaseAfterSent(base, sent, cloud)` (pure, `nutrition_slot_merge.dart`): where the cloud holds an entry in exactly a state this phone sent, that state becomes the base. The five rules of the merge stay as they are; rule 3 ("the cloud is unchanged since the base") then keeps what the user did since. It is asked at the one place that merges (`applyLocked`), so the pull, the restore and a push conflict all have it.
**D3** The note goes with the first answer that moves the revision, whoever wrote it: a request of ours that is still on its way names an older revision, so the server refuses it (F3). A delete of nothing moves no revision: there the note stays, and the skip index sends nothing more until the slot changes.
**D4** While a slot has a note it counts as not sent: it goes to the push even when its rows equal the ledger or are all gone, and its fingerprint for the skip index says so. The delete or the slot as it is goes out, the server answers with a conflict that shows what it holds, and the next round settles it.
**D5** A kill switch, `configBox['disable_nutrition_sent_note']` (a stored `true`): no note is written and none is read. Default: the note is on. Its removal is OI-750.

### What it does not settle
- **Another phone deletes the meal before this one hears that its own write arrived.** The cloud lacks the entry; that looks the same as "our write never arrived". The phone keeps the meal and sends it again, as today: a meal too many can be deleted, a lost one cannot be brought back.
- **A re-baseline in between** (an older app wrote to the slot, or the kill switch of the slot sync was used) rebuilds from the cloud and forgets deletes that were not sent yet, with or without an answer. As today (`nutrition-slot-sync.md` 4.11).
- **The same meal edited on another phone** in between: the edit wins over the delete, as today (S9).

## 4. OI-741: a name the database takes
**D6** `lib/core/utils/pg_text.dart`: `pgSafeText` (without U+0000 and unpaired surrogates), `cutText` (never half a pair), `pgSafeJson` (every text in a list or map). The error reports had the first two of their own; they use these now.
**D7** `nslotFoodName(item)` is the one reading of an item's name, for the signature and for the payload: cleaned, trimmed, at most 200 characters. For every name that can be sent today it gives the text of today, so no signature moves and no phone sends anything again. The phone keeps the name as it was typed. The issue proposed to clean the name where it is written, and old rows once; cleaning both readings needs neither.
**D8** The two other pushes that carry a food's name: a saved meal (name and items; `savedMealKey` cleans too, so that a reload finds the meal under the key it has) and a custom food (name and serving text).

## 5. OI-735 is not in this
No screen can delete a saved meal: `NutritionWriteService.deleteSavedMeal` and the notifier's method over it have no caller. The entry says so now; the queue for the cloud belongs to the change that adds a button.

## 6. Tests
- `test/sync/nutrition_slot_lost_answer_test.dart` (13): the cases of section 1, a second phone that adds or edits in between, a move, a closed app, a reload, a request that never arrived; and 250 random schedules with one writing phone and lost answers and requests: no push and no pull ever changes what that phone shows, and the other phone ends with the same. Nine of the thirteen fail on the code of `main` (2026-12-25).
- `nutrition_slot_convergence_random_test.dart`: the 500 schedules with two or three phones lose answers and requests too now, from a random stream of their own.
- `nutrition_slot_names_test.dart` (6), `test/core/pg_text_test.dart` (4), one case in `custom_food_created_at_push_shape_test.dart`. The fake server refuses a broken character in the items too, as the real one does.
- `nutrition_slot_sync_behavioral_test.dart`: "over the bounds" is shown with a food of 10,001 kcal instead of a long name.

## 7. Risks and the way back
- One more small write to the phone's store for each slot that is sent. A push sends at most 50 slots.
- An older version of the app reads a ledger with a note as one without, and drops it with its next write: the behaviour of today.
- The way back: the switch of D5 for the note (debug builds only, like every one of them), a revert of the merge for the rest.
