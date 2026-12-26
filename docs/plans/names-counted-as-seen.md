# A name is as long as a person sees it (OI-756)

Branch `names-counted-as-seen` · tier M (own exercises, templates; one shared file of the coach's server) · execution mode: inline · diagnose `docs/diagnoses/2026-12-26-hindi-name-refused-as-too-long-5ad756.md`

## 1. What is wrong, for a person

An own exercise or a template may have a name of 60 characters. The field in the app counts them as a person does and lets 60 in. The rule behind the field counts something else: the units a computer stores. A Hindi letter with its sign is two units, a joined letter three to six, a hand with a skin tone four. So whoever writes a name of 40 Hindi letters is told that it must be 60 characters or less. The coach gives the same answer.

## 2. Facts (read 2026-12-26, `main` at c8f5f34fc)

| # | Fact | Where |
|---|---|---|
| F1 | One rule, `customNameError`, is asked by the sheet of an own exercise, the template builder, both writers and, through its port, two tools of the coach | `custom_exercise_rules.dart` 43, `_shared/custom_name_rules.ts` 15 |
| F2 | `maxLength` of a Flutter text field counts with the package `characters`: characters as a person sees them | Flutter, `LengthLimitingTextInputFormatter` |
| F3 | `Intl.Segmenter` on the server counts the same. Compared on 33 texts: Hindi with signs, joined letters and the two joiners, Bengali, Tamil, Telugu, Kannada, Malayalam, Gujarati, Odia, Punjabi, Thai, Urdu, Korean, accents typed apart, families, flags, keycaps: no difference | measured 2026-12-26 with Dart 3.11 and Deno 2.9.7 |
| F4 | The server's own runtime has it too: the finished port gives the fixture's answer for every case in the public image `supabase/edge-runtime` 1.79.1 and 1.84.1, run here | measured 2026-12-26 |
| F5 | The columns are `text`. The names stand in unique indexes with the user's id; an entry there may have about 2,700 bytes. A unit takes at most three bytes, so 600 units are at most 1,800 | migrations 057, 064, 145 |
| F6 | No tool of the coach has a limit of its own for an exercise's name | `_shared/tools` |

## 3. The change

- `shownLength`: the characters a person sees, on the phone with `characters` (the field's own count, through Flutter's export: no new package), on the server with `Intl.Segmenter`.
- `customNameError`: at most 60 of them, and at most 600 units. The second bound is needed because one visible character can carry any number of marks. The message stays.
- `templateBuilderNameMaxLength` asks with the same count whether the stored name fits the field.
- The shared fixture gets the bound, eleven texts with their length, and fourteen cases in place of two.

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

## 4. Tests

Both sides read `_shared/testdata/custom_name_fixture.json`: `test/contracts/custom_name_parity_test.dart`, `supabase/functions/_shared/custom_name_rules_test.ts`. In the sheet: 61 Hindi letters with their sign typed, 60 stand in the field, and SAVE stores them (`test/features/train/custom_exercise_sheet_bounds_test.dart`).

## 5. For whom, from when

The app at the merge (web) and with the next build (phone). The coach with the next deploy of `ai-proxy`, which needs the founder's go; until then the coach refuses such a name as today, and the app takes it. Before that, an own exercise with a long Hindi name reaches the coach like any other: it reads names, it does not judge them.

## 6. Way back

Revert the merge. A name saved meanwhile stays and is shown; the rule is only asked when a name is new.
