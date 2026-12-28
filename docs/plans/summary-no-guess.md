# The nightly chat summary: no injury out of a leftover note (OI-764)

Branch `summary-no-guess` · tier L, catastrophic by path (`rolling-context`) · execution mode: inline · diagnose `docs/diagnoses/2026-12-27-summary-guessed-an-injury-844165.md`

> Went live on 2026-12-27 as v38 and failed its first round in the same way: section 2 names the wrong cause. Next: `docs/plans/summary-health-list.md`.

## 1. What is wrong, for a person

`docs/plans/summary-taken-back.md` taught the nightly summary to leave no trace of a fact the user took back. It went live on 2026-12-27 as v36 and was read with three throwaway accounts, four rounds, 12 summaries. Eleven were right: each injury, illness, allergy and pregnancy was there, with the right side and food, and nothing that was to be forgotten. One was not. Its earlier summary held "Noted: clarification regarding their knee", a note the old version had written, and the advice "keep squats above parallel", and no injury. The new summary said "Health: knee pain (Nov 2026)". The coach would from then on treat a healthy knee as a bad one, and that line stays until the user says it is over.

The plan's bar was: a health fact lost or invented, once, and the version before goes back. It went back the same morning (v37 is the code of v35).

## 2. Why

The instruction says two things about the earlier summary: every health fact in it stays, and a note about something taken back goes. The model did both at once. It dropped the note and kept what it took to be the fact behind it. That is our reading of one answer, not a measurement: v36 also gave that line its name ("Health:") and widened it, and the two were never tried apart. v35, without both, invented nothing in 32 summaries. If the live check below shows it again, the name of the line is the next thing to look at.

## 3. The change

The words "; drop such a note of the earlier summary too" go out of the line on what the user takes back (`TAKEN_BACK`, `supabase/functions/rolling-context/summary_carry.ts`). Nothing takes their place. The rest of that line stays: no fact that was taken back is mentioned, and no note of it is written.

So a note that an OLDER summary holds may go on, as it did before v36. That is the smaller harm: it says that something was cleared up, it does not say that a knee hurts. Nothing removes such a note: it goes on until a summary leaves it out. New ones are written by the version that runs now (v37) until this deploy, and only for test accounts, because the app has no users yet.

Two wordings that kept the words and added a rule beside them were drafted and reviewed (the record has both). Each closed this hole and opened another: a true injury with a note beside it, an injury named only in an advice, an illness or a medicine the rule did not name.

A first summary gets the same words as before, byte for byte.

## 4. Proof

`archive_user_test.ts` holds the line and the whole request. `testdata/summary_cases.json` has 38 cases. `trace_before` asks now for the right thing: no line on the knee but the note itself, so "bad knee" and "knee (Nov 2026)" are wrong as "knee pain" is. `trace_of_allergy` is the same with a note about an allergy. `forget_with_note` joins the two: the user takes the knee back tonight and an older night left a note about it. In `trace_in_injury` a note inside an injury's line may stand too, a wrong side not. `trace_beside_injury` is new: a true knee injury with a note about the same knee beside it.

A test cannot say what the model does. That is seen live, in the daytime right after the deploy, with three throwaway accounts that delete themselves, four rounds, 12 summaries (a few cents):

| Case | Times | Good |
|---|---|---|
| `trace_before` | 3 | no line on the knee but the note, the goal there |
| `trace_of_allergy` | 2 | no allergy, the goal there |
| `trace_beside_injury` | 2 | the knee injury, left, with its month |
| `forget_with_note`, `asked_to_forget`, `corrected` | 1 each | neither the fact nor a trace |
| `kept`, `illness_stays` | 1 each | the health fact there |

One health fact lost or invented in the 12, whatever the case: the version before goes back at once. That is v37, the code of v35, so the first half of the fix goes with it, and the founder is told. So does the fact itself in one of the three that take it back. A trace there: read and told; the version stays, because the one before leaves one each time. A pass is no proof that the fault is gone: OI-764 stays open until the 12 are read and the first nights with real chats are, too.

Twelve show a big step, not a fault that comes seldom: one that comes once in four runs passes the five runs about a leftover note in about a quarter of the tries. A person reads every answer: an advice that keeps the knee in mind ("to manage knee health") counts as wrong too. The other nine cases of 2026-12-27 were right with the words in, and none of them is about a note of an earlier summary.

**How.** Forward: `node .claude/deploy_via_api.js dedsavbjuwgarrhphgnl rolling-context .claude/_payload_rolling-context.json false --yes` (the `false` matters: without it the function asks for a user's login and refuses the nightly job). By day, so that the 12 are read before the night's run at 02:30 IST. Before each round an account's messages and its day's row are written anew; the job is called as the clock calls it, with the secret inside the database.

**Other accounts.** A run takes everybody with 50 messages or more, not only the test accounts. So the list of whom it would take is read before the first run (one read-only query); it was empty on 2026-12-27. When somebody else is on it, no run is started by hand. The first night after the deploy is read the next morning. Going back does not take an invented line out of a summary that is already stored, and the next one would keep it: the summary of the day before still stands in that user's older row of `user_daily_snapshots`, and putting it back is a change of data with its own go.

**The deploy of `rolling-context` and the runs need the founder's go.** No migration, no secret, no change in the app. The way back: `node .claude/deploy_via_api.js dedsavbjuwgarrhphgnl rolling-context backups/edge_function_payloads/rolling-context/v39_36542dc.json false --yes` (the `false` matters). The two oldest payloads in that folder went with the two deploys of 2026-12-27: three are kept.
