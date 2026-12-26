# Meal sync: a lost answer, and a name the database refuses (OI-740, OI-741)

Status: v3, 2026-12-25, with a finished draft on this branch (review 1 is answered in section 8, review 2 in section 9). Tier L (sync engine). App only: no server file, no migration. Execution: inline, one worktree.

**In one sentence.** Before a phone sends a meal slot it writes down what it sends; when the answer never comes, a meal the user deleted since then stays deleted and a meal they took back stays, on every phone. And a food name with a broken character or over 200 characters no longer keeps its meal from being backed up.

## 1. What a user sees today
| What happens | Today | With this |
|---|---|---|
| Log a meal, the connection drops just as it is saved in the cloud, delete the meal | it is back at the next sync, on every phone | it stays deleted |
| Delete a meal, the connection drops, tap UNDO | the meal goes again at the next sync, on every phone | it stays |
| Delete one of two meals of a slot, the same, UNDO | the same loss | it stays |
| A food whose name holds half an emoji (a cut text) or U+0000 | that meal slot never reaches the cloud; the user is not told (the error reports are) | it does, without that character |
| A food name over 200 characters (nothing in the app limits it) | the same | the first 200 characters reach the cloud (fewer when they are emoji, which count as two); the phone keeps the whole name |

Not seen live: nothing reports it. It needs the server to store a write whose answer is lost (10 s, or the connection). The food history feeds the calorie cards, the daily burn, the Progress Review and the coach.

## 2. Facts
- F1 `NslotEngine._pushSlot` writes the ledger (`nslot_ledger_<date>`: revision and entry signatures, the base of the three-way merge) only from an answer.
- F2 `nslotMergeSlot` with a cloud state the base does not know: an entry that is in the cloud and not on the phone and not in the base is "new from another device" (rule 2: take it). An entry that is on the phone as in the base and gone from the cloud was "deleted by another device" (rule 2: remove it).
- F3 The server accepts a write only at the revision the phone names, and every accepted write moves the revision by one, over a delete too (migration 181). A delete of a slot that is not there answers "ok" and moves nothing.
- F4 A slot whose rows equal the ledger is not sent, and the skip index skips a slot whose revision and rows it has seen confirmed.
- F5 The signature and the payload both read an item's name as `(name ?? food_name).trim()`; the payload gives up on the whole slot (`nslot_slot_too_large`) when a name is over 200 characters. The server refuses `length(food_name) > 200`, and Postgres refuses U+0000 and unpaired surrogates in `text` and `jsonb`.

## 3. OI-740: the note of what was sent
**D1** A ledger slot gets an optional `o`: entry id to the list of states this phone gave that entry in writes ON TOP OF the slot's revision that it has no answer to; an empty text where it left the entry out. A state is the signature AND the time it was logged (`NslotEntryView.sentState`, the same text for the note and for what the cloud holds): every edit moves the time and it travels with the entry, so the same content typed on another phone is that phone's edit and not this one's. Written to the disk BEFORE the request goes out (`_noteSent`), one box write a request; none when the same is noted already. Present only when there is something: an answered slot is byte for byte the one of today.
**D2** `nslotBaseAfterSent(base, sent, cloud)` (pure, `nutrition_slot_merge.dart`): where the cloud holds an entry in exactly a state this phone sent, that state becomes the base. The five rules of the merge stay as they are; rule 3 ("the cloud is unchanged since the base") then keeps what the user did since. It is asked at the one place that merges (`applyLocked`), so the pull, the restore and a push conflict all have it. A conflict counts the note of the very request it refused too: a browser or a gateway may send a request twice, and then the refusal answers the second arrival of a write that is stored.
**D3** The note goes with the first answer that moves the revision, whoever wrote it: a request of ours that is still on its way names an older revision, so the server refuses it (F3). A delete of nothing moves no revision: there the note stays, and the skip index sends nothing more until the slot changes (one request more when the note was made in the same pass as the delete).
**D4** While a slot has a note it counts as not sent: it goes to the push even when its rows equal the ledger or are all gone, and its fingerprint for the skip index says so (a failed push makes the index forget the slot, but not when the app is closed before that reaches the disk). The delete or the slot as it is goes out. When the lost write is stored, the server answers with a conflict that shows what it holds and the next round settles it; when it never arrived, the server takes this one.
**D5** A kill switch, `configBox['disable_nutrition_sent_note']` (a stored `true`): no note is written and none is read, and the next write of that day's ledger drops the notes in it. Default: the note is on. Its removal is OI-750.

### What it does not settle
- **Another phone deletes the meal before this one hears that its own write arrived.** The cloud lacks the entry; that looks the same as "our write never arrived". The phone keeps the meal and sends it again, as today: a meal too many can be deleted, a lost one cannot be brought back.
- **The mirror:** this phone deletes a meal and takes it back, its requests get no answer, and then another phone deletes the same meal for good. The cloud lacks the entry, as after this phone's own delete, and the phone keeps the meal and sends it again: it is back on every phone. The code of `main` removes it. The two cannot be told apart without help from the server, and the note leans to the side on which nothing the user typed is lost. The same when both happen within one request; there the UNDO is mostly the last thing anybody did.
- **A request that never left the phone** is noted as well: the phone cannot know. It costs nothing but what the point before this one says.
- **A re-baseline in between** (an older app wrote to the slot, or the kill switch of the slot sync was used) rebuilds from the cloud and forgets deletes that were not sent yet, with or without an answer. As today (`nutrition-slot-sync.md` 4.11).
- **The same meal edited on another phone** in between: the edit wins over the delete, as today (S9), also when it is the very edit this phone had tried to send.

## 4. OI-741: a name the database takes
**D6** `lib/core/utils/pg_text.dart`: `pgSafeText` (without U+0000 and unpaired surrogates), `cutText` (never half a pair), `pgSafeJson` (every text in a list or map). The error reports had the first two of their own; they use these now.
**D7** `nslotFoodName(item)` is the one reading of an item's name, for the signature and for the payload: cleaned, trimmed, at most 200 characters. For every name that can be sent today it gives the text of today, so no signature moves and no phone sends anything again (but a slot that a much older app wrote with a longer name is sent once more). The phone keeps the name as it was typed, until another phone changes that meal: then the row of the cloud is taken whole, with the shortened name. The issue proposed to clean the name where it is written, and old rows once; cleaning both readings needs neither.
**D8** The two other pushes that carry a food's name: a saved meal (name and items; `savedMealKey` cleans too, so that a reload finds the meal under the key it has; one saved with a broken name before this version stands there twice after a reload, and one of the two can only be ignored: every account is a test account still) and a custom food (name and serving text). The old meal sync behind its kill switch (`disable_nutrition_slot_sync`) is left as it is, name and all: it is the way back and stays word for word (CLAUDE.md 4.6).

## 5. OI-735 is not in this
No screen can delete a saved meal: `NutritionWriteService.deleteSavedMeal` and the notifier's method over it have no caller. The entry says so now; the queue for the cloud belongs to the change that adds a button.

## 6. Tests
- `test/sync/nutrition_slot_lost_answer_test.dart` (22): the cases of section 1, a second phone that adds or edits in between, one that makes the very same edit, a move, a closed app (also between a write and its answer), a reload, a request that never arrived, one that arrives after the delete that overtook it, one that arrives twice, a sign-out while the note goes to the disk, a delete on both phones and an UNDO, many tries without a network, the kill switch, an answered push; and 250 random schedules with one writing phone and answers and requests that are lost or late: no push and no pull ever changes what that phone shows, and the other phone ends with the same. Sixteen fail with the engine of `main` (2026-12-25).
- `nutrition_slot_merge_test.dart`: a table for `nslotBaseAfterSent` alone (ours, our delete, the same content at another time, other content, gone or there against what we sent).
- `nutrition_slot_convergence_random_test.dart`: the 500 schedules with two or three phones lose answers and requests too now, from a random stream of their own.
- `nutrition_slot_names_test.dart` (6), `test/core/pg_text_test.dart` (4), one case in `custom_food_created_at_push_shape_test.dart`. The fake server refuses a broken character in the items too, as the real one does.
- A note that is no map, no lists or holds a number is read as far as it can be, and never throws (in `nutrition_slot_lost_answer_test.dart`).
- `nutrition_slot_sync_behavioral_test.dart`: "over the bounds" is shown with a food of 10,001 kcal instead of a long name.
- Breaks: 36 on GitHub, on the first draft; 30 caught. Of the six others five were orders of events no test walked and have one now, and one was a clause that changed nothing and is gone. Eight again on the code after review 1 and ten on the code after review 2, all caught.

## 7. Risks and the way back
- One more small write to the phone's store for each slot that is sent. A push sends at most 50 slots. A note grows by about 65 bytes for each different state of a meal the phone tried to send without an answer: a day with 300 such edits holds 20,000 characters, until the first answer. There is no upper limit: a slot of 100 meals of which each was sent in 300 states would hold close to a million, but no screen changes many meals at once, and a state is only noted when a push really goes out.
- A note after a delete of nothing has no end when the write it waits for never arrives. That is not a rare case: log a meal without a connection, delete it, go online. It is some 150 characters for such a slot, for as long as the app is installed or until the slot is used again. The skip index keeps the phone quiet; when that index is cleared, the slot costs one request, and with the index switched off (`disable_nslot_hash_skip`) one at every push.
- An older version of the app reads a ledger with a note as one without, and drops it with its next write: the behaviour of today.
- No switch for the names (OI-741; CLAUDE.md 4.6 asks for one or a reason): every name that can be sent today is read as before, letter for letter, and signed the same (pinned in `nutrition_slot_names_test.dart`). What changes are slots that no version could send at all.
- The way back: a revert and a new version. The switch of D5 can be set in debug builds only, like every one of them: it is there to compare, not to rescue.

## 8. Review 1 (one seat without context, with the draft at 7ed470870): needs-changes, 0 P0, 0 P1, 2 P2, 5 P3
It built a line on which requests arrive late and ran 250 schedules with one writing phone and 1,800 with two or three: all end equal, without doubles; `main` fails the same bench.
| Point | Answer |
|---|---|
| P2-1 a conflict counts the note of the request it refused; with a delete on both phones and an UNDO in between, the meal stays, where `main` removes it | kept, with the reason in D2 and beside the code. In that order the UNDO is the last thing anybody did, so the meal should stay. Without the note a write that arrives twice brings a deleted meal back, which is this very fault. A test for each of the two orders |
| P2-2 the mirror of the first point that is not settled was not named | section 3, with what `main` does |
| P3-1 a clause that changes nothing | gone |
| P3-2 a note without an end | section 7; no clock in the note: it would cost more than the one request it saves |
| P3-3 no limit, and no test that a state is noted once | noted once and written only when it is new, tested; no limit: section 7 has the size |
| P3-4 requests that never left | section 3 |
| P3-5 names in three other readers | D7, D8 |
| T1 to T4 orders no test walked | all there: late, closed app, sign-out, a name of nothing; the random schedules have late requests too |
| The error reports need not use the shared helper | they keep it: one reading instead of three copies, and the reviewer found no difference on 200,000 random texts |
| Numbers, the way back | sections 6 and 7 |

## 9. Review 2 (another seat without context, with the draft at f6c64db7e): needs-changes, 0 P0, 0 P1, 1 P2, 6 P3
It checked the answers to review 1 in the code, walked every moment between the tap and the next start of the app and found none that ends worse than `main`, ran three phones with an old one among them, ten strange names, and 5,000 random schedules: all end equal. Eight breaks of its own, all caught.
| Point | Answer |
|---|---|
| P2-1 a note knows its own write by the content alone: when another phone makes the same edit, a delete here takes that edit away on both phones, where `main` keeps it | right, and a loss the note must not bring: the note holds the time as well (D1). The seat had tried it; a test with two phones and a table for the function |
| P3-1 no switch for the names, and no reason | section 7 |
| P3-2 `nslotBaseAfterSent` had no test of its own | the table |
| P3-3 three sentences that say too much | the rule file, the closed entry of OI-741, section 1 |
| P3-4 line numbers in `c741e3` | read again |
| P3-5 one request more in D3; D4 and F2 loose | said |
| P3-6 the same fault with names and notes in the pushes of workouts, exercises, templates, weigh-ins and sleep | OI-751, with the list read again (one line of the seat's list reads from the cloud, five pushes were missing). No other domain has the lost answer: the profile reads its version again, the histories are plain upserts |
