# A Hindi text is as long as it is: names (OI-756) and a message sent twice (OI-757)

Branch `names-counted-as-seen` · tier L (own exercises, templates, the coach's server) · execution mode: inline · sections 1 to 6: part A, names; part B below · diagnose `docs/diagnoses/2026-12-26-hindi-name-refused-as-too-long-5ad756.md`

## 1. What is wrong, for a person

An own exercise or a template may have a name of 60 characters. The field in the app counts them as a person does and lets 60 in. The rule behind the field counts something else: the units a computer stores. A Hindi letter with its sign is two units, a joined letter three to six, a hand with a skin tone four. So whoever writes a name of 40 Hindi letters is told that it must be 60 characters or less. The coach gives the same answer.

## 2. Facts (read 2026-12-26, `main` at c8f5f34fc)

| # | Fact | Where |
|---|---|---|
| F1 | One rule, `customNameError`, is asked by the sheet of an own exercise, the template builder, both writers and, through its port, two tools of the coach | `custom_exercise_rules.dart` 43, `_shared/custom_name_rules.ts` 15 (before this change; 57 and 30 with it) |
| F2 | `maxLength` of a Flutter text field counts with the package `characters`: characters as a person sees them | Flutter, `LengthLimitingTextInputFormatter` |
| F3 | `Intl.Segmenter` on the server counts the same. Compared on 33 texts: Hindi with signs, joined letters and the two joiners, Bengali, Tamil, Telugu, Kannada, Malayalam, Gujarati, Odia, Punjabi, Thai, Urdu, Korean, accents typed apart, families, flags, keycaps: no difference | measured 2026-12-26 with Dart 3.11 and Deno 2.9.7 |
| F4 | The server's own runtime has it too: the finished port gives the fixture's answer for every case in the public image `supabase/edge-runtime` 1.79.1 and 1.84.1, run here | measured 2026-12-26 |
| F5 | The columns are `text`. The names stand in unique indexes with the user's id; an entry there may have about 2,700 bytes. A unit takes at most three bytes, so 600 units are at most 1,800 | migrations 057, 064, 145 |
| F6 | No tool of the coach has a limit of its own for an exercise's name | `_shared/tools` |

## 3. The change

- `shownLength`: the characters a person sees, on the phone with `characters` (the field's own count, through Flutter's export: no new package), on the server with `Intl.Segmenter`.
- `customNameError`: at most 60 of them, and at most 600 units. The second bound is needed because one visible character can carry any number of marks. The message stays.
- `templateBuilderNameMaxLength` asks with the same count whether the stored name fits the field.
- The shared fixture gets the bound, the 33 measured texts with their length, and fifteen cases in place of two.

**Weighed and not taken**

| Instead | Why not |
|---|---|
| Let the field count units | Then the field stops a Hindi writer in the middle of a word, at 20 to 30 letters |
| Count code points | A Hindi letter with its sign is still two |
| A list of our own of signs that do not count | A second count beside the field's, to be kept up by hand |
| A message of its own for the bound of 600 | Only 60 characters of more than ten units each, or a heap of marks on one letter, meet it |

**What this does not do**

- A Latin name is counted as before: an English letter is one unit and one character.
- The name of a template's day in the coach's tool keeps its 40 units: the coach writes it, no field of the app stands beside it.
- The sign-up refuses a name in Hindi letters altogether: OI-758.
- Three limits still count units: a message to the coach (5,000), a meal told to it (500), and the coach's sentence that quotes an unknown exercise (cut at 60 code points). They are limits of size, far above what a person writes, or a quotation; the sentence at 5,000 says "chars" and means units.

## 4. Tests

Both sides read `_shared/testdata/custom_name_fixture.json`: `test/contracts/custom_name_parity_test.dart`, `supabase/functions/_shared/custom_name_rules_test.ts`. In the sheet: 61 Hindi letters with their sign typed, 60 stand in the field, and SAVE stores them (`test/features/train/custom_exercise_sheet_bounds_test.dart`).

## 5. For whom, from when

The app at the merge (web) and with the next build (phone). The coach with the next deploy of `ai-proxy`, which needs the founder's go; until then the coach refuses such a name as today, and the app takes it. Before that, an own exercise with a long Hindi name reaches the coach like any other: it reads names, it does not judge them. A phone with an older build and the new server: the coach offers the name, the phone refuses it, as it does today for one typed there.

F4 was tried on the public images of the server's runtime. After the deploy one own exercise with 60 joined Hindi letters is made through the coach in its exit test: were the hosted runtime older than the images, it would count two or three for each and refuse it, as today.

## 6. Way back

Revert the merge. A name saved meanwhile stays and is shown; the rule is only asked when a name is new.

# Part B. A very long Hindi message sent twice is answered once (OI-757)

Diagnose `docs/diagnoses/2026-12-26-long-hindi-message-answered-twice-c757d4.md` · tier L (the coach's server function `ai-proxy`). It stands here because it is the same kind of mistake, how long a Hindi text is, and because both need the same deploy.

## B1. What is wrong, for a person

Before the coach answers, the server looks whether the same words came in a moment ago: a second tap, or the phone's own second try. If so, it does not answer and count twice. For this it asks the database for a row with these words, and the words travel in the address of that request. A Hindi letter takes nine characters there. From somewhere between 1,900 and 3,700 letters up the address is too long: the database's interface refuses it, nobody looks at the error, and the message counts as new.

## B2. Facts

| # | Fact | Where |
|---|---|---|
| F1 | The look-up asks with `.eq("user_message", message)`, newest first, one row, 75 seconds back (30 with the switch off), and its error is not read | `ai-proxy/index.ts` 1119 (1120 with this change) |
| F2 | The interface took addresses of 17,000 characters and refused 33,000 with 400 | measured on the live interface, read only, 2026-12-26 |
| F3 | A day has 7 messages, 20 with PRO, three refunds at most, and with PRO ten photos and five videos, which stand on the same channel | `_shared/ai_limits.ts` |
| F4 | The other look-up by text in `ai-proxy`, for a food entry, asks with at most 500 characters | `ai-proxy/index.ts` 488 (489 with it) |

## B3. The change

`recentRowOfMessage` in `_shared/chat_dedup.ts` reads the user's chat rows of the window, 50 at most, newest first, and compares the words itself. What is done with a hit or a miss stays as it is, and so does the switch `DISABLE_CHAT_PENDING_GUARD`. A refused read is still "no such row", now with one line in the log (the error's code, not its text).

| Instead | Why not |
|---|---|
| The beginning of the words as a `like` pattern, as on the phone (OI-755) | The phone looks back over a quarter of an hour and among all kinds of rows; here it is 75 seconds of one person's chat, so there is nothing to narrow down |
| Read only the ids and the words, then fetch the answer of the one row that matches | A second request for every message sent twice. In 75 seconds there are one to three rows, so little is saved |
| A stored hash of the message | A new column for a handful of rows |

## B4. Tests

`_shared/chat_dedup_test.ts`: 5,000 Hindi letters are found and the request stays short; the newest row with exactly these words; another user, another channel, a row from before the window; a whole day's messages fit into the read; a refused read.

## B5. From when, and the way back

With the next deploy of `ai-proxy` (the founder's go). No switch of its own (CLAUDE.md §4.6): the look-up only reads, a failure means what it meant before, and the deploy's way back is the version before it.
