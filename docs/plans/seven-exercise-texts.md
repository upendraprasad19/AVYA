# Seven exercises say their amount in what they are counted in (OI-766)

Execution mode: inline. Blast radius: platform (a seed migration, 226, section 5; else library data). No Edge Function.

## 1. What is wrong

`default_reps` of seven rows of `assets/data/exercise_library.json` does not fit the row's `logging_type`. A hold's text is read as seconds by its digits (`SessionBudget.timedItemSeconds`, `parseTimedDurationSecs`), so "8-10 each" is a hold of 9 seconds and "20 meters" one of 20.

| Row | Counted in | Text at v32 | Read as | Text at v33 | Read as |
|---|---|---|---|---|---|
| E055 Dead Bug | seconds | 8-10 each | 9 s | 30-60 sec | 45 s |
| E083 World's Greatest Stretch | seconds | 5-8 reps each side | 6 s | 30-60 sec each | 45 s |
| E085 Cat-Cow Stretch | seconds | 10-15 reps | 12 s | 30-60 sec | 45 s |
| E135 Bear Crawl | seconds | 20 meters | 20 s | 30-60 sec | 45 s |
| E136 Crab Walk | seconds | 20 meters | 20 s | 30-60 sec | 45 s |
| G1368 Ankle Circles | seconds | 10 each direction each foot | 10 s | 20-30 sec each | 25 s |
| E067 Mountain Climber | reps | 30 sec | 30 reps | 20-30 | 20 to 30 reps |

A check over all 872 rows (what the text counts against what the type counts) finds exactly these seven.

## 2. Why the text and not the type

- A type is copied into every log, and a record is kept per unit (OI-761). Another type would cut the history of these exercises in two. The text is only the amount asked for.
- The row's own `rep_range` already says the amount: 30-60 for the first five holds, 20-30 for Mountain Climber. Only Ankle Circles has a range that counts circles (10-20); its text is a short hold for each foot ("20-30 sec each", as Copenhagen Plank says it).

## 3. Who reads the text

| Reader | What changes |
|---|---|
| The plan: `exercise_selector.dart` copies it into a planned hold; `periodization_engine.dart` leaves a hold's text alone | A new plan asks for 30-60 sec of Dead Bug instead of 9 seconds. A planned Mountain Climber already takes its reps from `rep_range`: unchanged |
| The set budget prices a planned hold as archetype `B`, not by its text | Which exercises are picked, and the number of sets: unchanged. By the code nothing in the plan engine but the search for "min" reads the text; the second review ran the 1,010 personas of the golden test with the switches as they ship: unchanged, none of the seven is in a plan there. With a kill switch set, two of those personas (a bodyweight plan with a shoulder injury) hold one of the seven, and so do some plans of the sweeps on GitHub (two injuries). Every such plan was compared with its recording after the seven old texts had been put back into it: all equal, so exercises, sets, order and rest are what they were and only the text moved |
| A swap (`SwapService.ownPrescription`), a template, Home's day sheet | The new text |
| The picker of a running workout (`swap_sheets.dart`) put the raw text of any hold on the card: "30-60 secs", "30-60 sec eachs", and no target | A picked hold comes in seconds by the same rule as a planned one (`parseTimedDurationSecs`); found by the first review, all 102 holds had it |
| A saved template | Keeps the text it was saved with, for good |
| A plan already stored on a phone | Keeps its text until the next phase is built, so a Dead Bug of 9 seconds and one of 45 can stand in one week. No repair of stored days: nobody's log is wrong, and every account is a test account |

## 4. How the change is made

The library file is the importer's output, byte for byte, and the cloud table is the generator's.

1. One record, `scripts/data/library_v33_default_reps.json` (id, before, after), read by both.
2. The importer (`scripts/add_library_batch_c_v15.js`) gets a stage for it: a kept row at `before` takes `after`, one at `after` stays, anything else stops the run. G1368 is built from the source file, which holds the new text; the stage refuses a source that does not.
3. `_exerciseLibraryVersion` 32 to 33, so that an installed app takes the rows.
4. The generator (`scripts/seed_exercise_library.js`) writes the next seed migration from the same record: all 872 rows as they are, seven with a new `default_reps`, no row added or removed; its inline rollback restores the seven old texts, and it refuses a `before` that migration 191 did not seed.

## 5. The live step

The branch also carries the live copies of `ai-proxy` v158 and `weekly-report` v68 and closes OI-761; both were deployed on 2026-12-26 with the founder's go and are no part of this change.

The seed migration (generated with `--split`: two statements, as 191) is applied, under a number reserved by `mint_migration.sh` and with its row in `backups/applied_migrations.json`, with the founder's go, before the pull request can be green: `exercise_library_cloud_tuples_match_test.dart` holds the app's file and the newest seed migration equal. No server function reads `default_reps` of a library row (`promote-community-item` copies an own exercise's), so nobody notices the minutes between the apply and the merge.

The file writes every column of all 872 rows, so "seven texts" is true only while the live table equals 191. Read on 2026-12-26, read-only: the 872 active rows are equal to a local table filled by 191 in all 19 columns the file writes (three checksums), with no trigger on the table. The same three checksums are read again right before the apply, and after it they must equal the local table filled by the new file. Rehearsed on that local table: exactly the seven rows change, `created_at` stays, 0.1 seconds, and the seven rollback lines bring the checksums of 191 back.

**Done** on 2026-12-26, 18:51 IST, as migration 226: the checksums before were those of 191, after it those of the local table filled by 226, and everything but the seven texts has the checksum it had.

## 6. Tests

- `library_seed_v33_upgrade_behavioral_test.dart`: the text and the type agree on every row; the same check over the library as it was finds the seven; the seconds each hold is read as; the bundle is v32 plus seven texts (digest); a v32 box ends at v33; a v33 box is not rewritten.
- `library_media_importer_test.dart`, group "the default_reps stage": before to after gives the shipped bytes; a foreign value and a source not at `after` are refused; without the record nothing changes.
- `exercise_library_cloud_seeded_test.dart`: the v33 rollback, its breaks, and the generator's refusals. The checks of library v30 now run against the applied file 191.
- The recordings of the plans in the switched-off worlds (`day_floor_off_hashes.json`, 39 values; three `generator_golden_hashes_*_off.json`, two values each) are recorded again.
- Breaks to run: one text put back; the version put back to 32; the importer's stage taken out; the generator's record taken out.
