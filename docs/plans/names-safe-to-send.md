# A broken character in a name no longer keeps a workout from being backed up (OI-751)

Branch `names-safe-to-send` · tier L (write services, sync, two Edge Functions) · execution mode: inline · diagnose `docs/diagnoses/2026-12-26-a-broken-character-keeps-a-workout-from-the-cloud-e7a4d1.md`

## 1. What is wrong, for a person

A text can hold a character that a database refuses: half an emoji, or an invisible zero character. The phone keeps it, the server refuses the row, and the row is sent again at every sync, for ever. Whoever names an exercise, a workout or a template like that never gets it backed up, and hears nothing. For meals and own foods this is closed (OI-741). Nobody has met it for a workout yet: 0 of 10,021 error reports in 30 days.

Where such a character comes from: a pasted text; and our own code, where it cuts a text at a fixed length through the middle of an emoji.

## 2. Facts (read 2026-12-26, `main` at 97b7b1752; the map of all writers and keys is in the record)

| # | Fact | Where |
|---|---|---|
| F1 | A name becomes part of a key at five places: the exercise log (`exlogKey`), the own exercise and the own food (v5 of the name), the saved meal, the old meal key. For a clean name, the cleaned name is the same text, so its key is the same | `workout_write_service.dart` 2200, `workout_repository.dart` 1372, `custom_food_rules.dart` 47, `nutrition_write_service.dart` 1939 |
| F2 | The cloud knows an exercise by its name itself (`exercise_id` is the name), not by the hash | `sync_workout.dart` 354 |
| F3 | A refused row is reported once per pass and sent again with the next one; the others go on. A template goes as one: one broken exercise name in it keeps the whole template back; the week plan and the profile row are one row each | `sync_skip_index.dart` 251, `sync_workout.dart` 1874, `sync_profile.dart` 160 |
| F4 | Nobody writes a note to a weigh-in, a night or a measurement: the issue names them, there is nothing to clean | `health_write_service.dart` |
| F5 | The gate that all requests pass can be switched off, and the coach's second way (Dio) does not pass it | `supabase_service.dart` 115, `ai_service.dart` 530 |
| F6 | `ai-proxy` cuts the text of a food entry at 500 characters and stores that: an emoji across the cut is refused, and the user's request fails | `ai-proxy/index.ts` 449 |
| F7 | There is no one place where the phone stores: `HiveService` hands out the box itself, and some 40 lines of the three classes named here put into one | `hive_service.dart` 284 to 288 |
| F8 | "Is this name taken?" and "is this a name?" are asked with a key and a rule of their own, by the services and by two screens. Asked of the uncleaned text, they let a second "Sled Push" pass | `exercise_name_identity.dart` `exerciseDuplicateKey`, `custom_exercise_rules.dart` `customNameError` |
| F9 | The sign-up sends the typed name from memory, not from the profile on the phone; the retry of the next start reads the profile | `onboarding_provider.dart` 755, `user_repository.dart` `_sanitize` |

## 3. The change

**What is stored on the phone is text the database takes.** The doors through which a name comes in clean it first (`pgSafeText`, `pgSafeJson` of `lib/core/utils/pg_text.dart`, the rule of OI-741), before a key, an id, a lock or a duplicate check sees it:

1. `WorkoutWriteService`: `logExercise` (name, notes), `markCompleted` (workout name), `upsertScheduled` and `editLog` (the whole entry), `regenerateWeek` (every planned day), `upsertTemplate`, `upsertCustomExercise` (the whole row).
2. `WorkoutRepository`: `createCustomExercise`, `createTemplate` (name, days), before the name rule and the id. A name of which nothing is left is an empty name, as today.
3. `NutritionWriteService`: `saveMealPreset`, `saveMealAsTemplate`, `upsertCustomFood`: the stored name is the one the key is made of; the foods of a saved meal and the serving's words with it.
4. The profile: every put passes `ProfileWriteService._stamped`; the sign-up's own send passes `UserRepository._sanitize`. The inbox: `NotificationInboxService.record`.
5. The coach's chat: the message is cleaned before it is kept, sent and looked up again (`ai_coach_provider.dart`, both ways to send).

**The two questions of F8 are asked of the clean text**, in the rule itself, so every screen that asks has it.

A clean text is the same object after the cleaning, at every depth: `pgSafeJson` returns what it was given when there is nothing to take out. So no row changes its types, and a clean name keeps its key.

**A cut never halves a character:** `cutText` for the coach's notes in the snapshot and for the two comparisons with the stored question (`ai_service.dart`, `sync_coach.dart`); on the server the same cut for the text of a food entry, in a small port (`_shared/pg_text.ts`) with a fixture that both sides read (CLAUDE.md rule 25). The comparison and the stored text must cut alike, or the phone does not find its question again.

**On the server** both coach functions clean the whole request once, as they read it (`pgSafeJson(await req.json())`): the message, the food text, the caption, the snapshot. The accepted-name rule of the coach's two create tools has the same cleaning as the app's (`custom_name_rules.ts`, fixture `custom_name_fixture.json`, two new cases).

**Weighed and not taken**

| Instead | Why not |
|---|---|
| One place that cleans every request on its way out | It must stand outside the gate, keep the gate's zone, its abort and its retries, decode and encode bodies, and still misses the coach's second way and filters in the address. And it would make the cloud's name differ from the phone's: the row comes back under another key and the exercise stands there twice |
| One place that cleans every put into a box | There is none (F7); it would have to be built around every box, for all kinds of rows |
| Moving rows that already hold such a name | There is none: such a row would have reported itself at every sync |
| Refusing the name with a message | A user cannot see the character and could not act on it |

## 4. Tests

- `test/contracts/names_safe_to_send_behavioral_test.dart` (18): for every door of section 3 a text with a zero character and half an emoji is stored clean, under the key of the clean name; a second save with the broken form lands on the same row or is told "taken"; a clean name in Hindi with a five-unit emoji is stored unit for unit.
- `test/core/pg_text_test.dart` (6) and `_shared/pg_text_test.ts` (3): the fixture both sides read (14 texts, 6 cuts), the same object for a clean value, a request body with a key called `__proto__`.
- The chat: `coach_chat_refresh_during_send_test.dart`, `coach_client_key_push_test.dart` (an emoji across the 500), `compact_context_sanitized_length_test.dart` (across the 1000). The name rule: `custom_name_fixture.json`, read by both sides.
- Two source pins follow the changed lines (`ai_request_replay_wiring_test.dart`, `coach_client_key_ef_insert_test.dart`).
- 37 breaks in a copy, each taking one cleaning or one cut away or trimming before the cleaning: all make a test fail (two only after a test was added: the "taken" question of the screens, the days of a coach's template).

## 5. Order

App and server in one branch; the app is live with the merge, the server part with the next deploy of `ai-proxy` and `ai-media-proxy`, each with its own go. Until then the app is right alone: it sends clean text. The server's part matters for an app older than this one and for the 500 cut of a food text.
