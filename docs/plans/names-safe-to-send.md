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

1. `WorkoutWriteService`: `logExercise` (name, notes), `markCompleted` (workout name), `upsertScheduled` (the whole entry), `editLog` (what is changed), `regenerateWeek` (every planned day), `upsertTemplate`, `upsertCustomExercise` (the whole row).
2. `WorkoutRepository`: `createCustomExercise`, `createTemplate` (name, days), before the name rule and the id. A name of which nothing is left is an empty name, as today.
3. `NutritionWriteService`: `saveMealPreset`, `saveMealAsTemplate`, `upsertCustomFood`: the stored name is the one the key is made of; the foods of a saved meal and the serving's words with it.
4. The profile: every put of a new text passes `ProfileWriteService._stamped` (two other puts write back what is stored: `auth_session_bootstrapper.dart`, `body_fat_default_healer.dart`); the sign-up's own send passes `UserRepository.sanitizeForCloud`.
5. The coach's chat: the message is cleaned before it is kept and sent (`ai_coach_provider.dart`, both ways to send). A turn that an older app kept with such a character is looked up and sent clean, and recognised when the clean one comes back (`sync_coach.dart`, `coachTurnText`): no key is made of its text.

**Whoever asks with the text as it was typed finds the clean one.** The two questions of F8, and the keys themselves, clean the text they are given: `exerciseNameKey`, `exerciseDuplicateKey`, `exlogKey`, `libraryLoggingTypeOf` (so also `knownLoggingTypeOf`), `customFoodNameKey`, `savedMealKey`. For a clean name each gives what it gave before.

A clean text is the same object after the cleaning, at every depth: `pgSafeJson` returns what it was given when there is nothing to take out. So a row with nothing to take out keeps its types, and a clean name keeps its key. In a row where something is taken out, the lists and maps around that text are new ones without a type of their own; no reader asks for one.

**A cut never halves a character:** `cutText` for the coach's notes in the snapshot (`ai_service.dart`); on the server the same cut for the text of a food entry, in a small port (`_shared/pg_text.ts`) with a fixture that both sides read (CLAUDE.md rule 25).

**On the server** both coach functions clean the whole request once, as they read it (`pgSafeJson(await req.json())`): the message, the food text, the caption, the snapshot. The accepted-name rule of the coach's two create tools has the same cleaning as the app's (`custom_name_rules.ts`, fixture `custom_name_fixture.json`, three new cases).

**Weighed and not taken**

| Instead | Why not |
|---|---|
| One place that cleans every request on its way out | It must stand outside the gate, keep the gate's zone, its abort and its retries, decode and encode bodies, and still misses the coach's second way and filters in the address. And it would make the cloud's name differ from the phone's: the row comes back under another key and the exercise stands there twice |
| One place that cleans every put into a box | There is none (F7); it would have to be built around every box, for all kinds of rows |
| Moving rows that already hold such a name | None is known: such a row would have reported itself at every sync, and 30 days of reports hold none. Were there one on a tester's phone, it would stay where it is, refused as before, and a log of the clean name would stand beside it |
| Refusing the name with a message | A user cannot see the character and could not act on it |
| Cleaning the inbox of notices | Its texts are our own, not typed ones |

**What this does not do**

- The names of the foods in a logged meal are stored as they come, and cleaned where they are sent (OI-741): no key of a sent row holds them.
- The app's own event log cuts its line at 500 characters as before: its names and values are ours.
- The model's reply is stored by the server as it comes. A model has not sent such a character yet; the request that asks it is clean.
- A request nested thousands of levels deep makes the cleaning fail, and the sender gets an error answer. Only a signed-in person who builds such a request by hand gets there, and nothing else is touched.
- A name of 60 letters in Hindi can still be refused as too long: the field and the rule count differently. Older than this, OI-756.
- A chat message over 500 characters is not found again by its text. That is older than this change and has its own issue, OI-755.

## 4. Tests

- `test/contracts/names_safe_to_send_behavioral_test.dart` (20): for every door of section 3 a text with a zero character and half an emoji is stored clean, under the key of the clean name; a second save with the broken form lands on the same row or is told "taken"; each key rule gives the broken form the clean form's key; a clean name in Hindi with a five-unit emoji is stored unit for unit.
- `test/core/pg_text_test.dart` (6) and `_shared/pg_text_test.ts` (3): the fixture both sides read (14 texts, 8 cuts), the same object for a clean value, a request body with a key called `__proto__`.
- The chat: `coach_chat_refresh_during_send_test.dart`, `coach_client_key_push_test.dart` (a turn an older app kept), `compact_context_sanitized_length_test.dart` (across the 1000). The name rule: `custom_name_fixture.json`, read by both sides (three new cases).
- The two server doors are pinned by their source line: no test runs a request through them.
- Two source pins follow the changed lines (`ai_request_replay_wiring_test.dart`, `coach_client_key_ef_insert_test.dart`).
- 58 breaks, each taking one cleaning or one cut away or trimming before the cleaning, 12 of them on GitHub: all make a test fail, some only after a test was added for them (the "taken" question of the screens, the days of a coach's template, the order of cleaning and trimming, the server's import).

## 5. Order

App and server in one branch; the app is live with the merge, the server part with the next deploy of `ai-proxy` and `ai-media-proxy`, each with its own go. Until then the names, the profile and the chat are right through the app alone. The text of a food entry and the estimate of an own food go up as they are typed: with such a character in it the request fails as today, until that deploy. The server's part also serves an app older than this one.
