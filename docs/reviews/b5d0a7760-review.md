---
reviewed_at: 2026-12-28T07:33:41+05:30
staged_against: b5d0a7760b0b71aaa2d4fa68ac42a4e44b4d859e
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, harm_ordering, mutation_proof, doc_truth, cost]
findings_count: 5
verdict: accepted
verdict_note: accepted by the author under the founder's delegation of 2026-12-16; every finding is terminal
---

# B-pass: OI-780 (a log and a sore joint, the second try)

Base 2279ebb274d7fdc7c4d79c3f62e4d32d28589cb0, head b5d0a7760b0b71aaa2d4fa68ac42a4e44b4d859e. MAX_ROUNDS is 3 (tool-loop.ts:91), so `claims` can hold in round 0 and round 1 only.

## Finding 1 — P2 — harm_b_log_lost
- **file:line:** supabase/functions/_shared/plan_change_claim.ts:110-130 (`NAMED[""]`, `takesBack`), reached through tool-loop.ts:923
- **claim:** The kept water is dropped when the second answer talks of the joint in the words of a taken-back log. A sentence counts as about the water when it names water, or names nothing of the lists; `NAMED[""]` knows only plan, schedule, injury, pain. So "Rest the knee. There is nothing to log for the knee." (`nothing ... to log`), "I cannot log your knee problem.", "Nothing was logged for your shoulder.", "I can't log injuries, but see a doctor." (plural, `\binjury\b` misses it) all take the water back. The new retry sentence asks the model to answer the pain message again, so this is the likely shape of that answer. Before the change such an answer was never the second one.
- **verification:** probe on a copy, `withLogsOf([water500], text) === text` for the four sentences above (log lost); "I haven't logged anything about the pain." and "Your knee is not logged as an injury in the app." keep it. Not covered by any test (the test list at plan_change_claim_test.ts:339-363 names plan/injury/pain/schedule only).
- **suggested-fix:** add the body words (knee, shoulder, back, joint, ankle, hip, elbow, wrist, neck) and `injur\w*` to `NAMED[""]`, or do not let `takesBack` act on tags that came from an answer the app sent back with `YOUR_LOG_STANDS`; add the four sentences as cases.
- **status:** fixed: no word of the next answer takes back the log of one that was sent back; both kinds of sentence are tested

## Finding 2 — P3 — harm_b_log_against_users_word
- **file:line:** supabase/functions/_shared/plan_change_claim.ts:135-137 (`has` is made from the last reply), tool-loop.ts:530-535
- **claim:** If the second answer writes the log again with another amount, the newer tag wins and the first one (the user's 500 ml) is dropped. `YOUR_LOG_STANDS` only asks; nothing holds it. Before the change the first answer's 500 ml was the only one. Probe: first 500, second `{"ml":250}` gives a text with 250 only. The plan says "a newer tag of the same kind wins" on purpose, but for an answer that was sent back it turns the user's number into the model's second guess.
- **verification:** probe P3 in a copy of the test harness: result text `Rest.\n<ICBF_LOG>{"action":"log_water","data":{"ml":250}}</ICBF_LOG>`.
- **suggested-fix:** for the tags of the sent-back answer let the first value stand over a later one of the same kind, or at least say in the plan that this is accepted.
- **status:** accepted, in the plan: the newer one counts, as beside a tool's call

## Finding 3 — P3 — cost_and_doc_truth
- **file:line:** docs/plans/coach-log-and-pain.md:18 and :20; tool-loop.ts:523-538
- **claim:** "one second try, never a third" and "Cost: one more request" are false in requests. A log answer that also writes a plan call (the `both` case of the test) took 1 request before and takes 3 now: ask, then the answer that names the call, then the forced call (probe P5: 3 requests; with the forced call failing, 5 fetches with fallbacks). Also every log-only answer that the claim reader misreads is now asked again; "I've saved 75 kg to your profile." and "Weight recorded. I've updated your weight trend for the week." both read as claims beside a weight tag, and the retry text invites a tool call for a message that was only a weight.
- **verification:** probe P5/P6 call counts; `claimsPlanChange` on the sentences above is true.
- **suggested-fix:** correct the two sentences (up to two more requests); decide whether the log-only false positives are worth the second try, or keep the old skip when the user message has no word of pain (the loop has no such signal, so state it as accepted).
- **status:** fixed in the plan

## Finding 4 — P3 — line_choice
- **file:line:** supabase/functions/_shared/tool-loop.ts:879
- **claim:** `[finalText, ...saidBeside].some(hasLogTag)` also counts tags of rounds that called read tools and tags that the last answer takes back; then the line without an offer (`NOTHING_CHANGED`) stands though no log card will be shown, and the user is not told how to ask for the change. Small.
- **verification:** by reading: saidBeside.push at 550 for every tool round; withLogsOf may drop the tag later (takesBack, cards).
- **suggested-fix:** decide on `withLogsOf(saidBeside, finalText, []) !== finalText || hasLogTag(finalText)`, or accept and say so.
- **status:** fixed: the choice of the line is as it was before the change

## Finding 5 — P3 — mutation_proof_gap
- **file:line:** supabase/functions/_shared/plan_change_claim_test.ts:251 (the retry request) and the new test as a whole
- **claim:** The plan says five breaks, each red. I broke the code 14 times (list in the seat notes); 13 turned the suite red. The one that stays green: the wording of `YOUR_LOG_STANDS` flipped to "is lost: log it again" (the test compares with the constant, not the words). Not tested at all: a second answer that names 112 beside an earlier log (probe P4 is right: the water is put under it, but nothing pins it), a last answer that takes the log back after a retry (finding 1).
- **verification:** `mut.py` runs on a copy, M5 green with 26 passed.
- **suggested-fix:** pin the sentence by its words (assertStringIncludes "do not log it again"), add the 112 case and the taken-back case.
- **status:** fixed: the wording is pinned, and a second answer that names 112 is tested

## Seat notes
- D1 result: table below; no path sends a 112 answer back, none loops, at most 3 requests plus the forced call's own fallback.
  | path | result |
  |---|---|
  | claims false (pack off, round 2, intents, tile, 112, no claim) | text is final, `withLogsOf(saidBeside=[tool rounds])` |
  | claims, no log, `unbacked` null | as before: ask once, `saidBeside` not changed |
  | claims, log, `unbacked` null | ask once, tag into `saidBeside`, request has `YOUR_LOG_STANDS` |
  | claims again, `named` unset | final; `NOTHING_*` line; first tags put under it |
  | claims again, `named` set, `namedAsked` false | forced call (3rd request), `namedAsked` true, never again; FC2 text keeps the round-1 answer with its tag (dedup by kind) |
  | second call fails | `finalText = unbacked`, tag in it, line `NOTHING_CHANGED`, no double (kind in reply) |
  | maxRounds 2 | only round 0 asks; round 1 is final, line, tags kept (probe P7) |
  | free user | `named` never set (tool not visible); asked once (P9) |
- D2 result: two kinds: both kept (P10, kind-by-kind, newest turn wins). Same kind another amount: newer wins (finding 2). Last answer takes the log back in words: dropped, also when it is about the knee (finding 1). Last answer "Nothing is changed. Nothing was logged for your knee." drops the water (P12, finding 1). A last answer that says "Nothing in your plan is changed": kept. A card of the same kind: tag dropped (`cards`, M10 red). Doubled: no case found.
- D3 result: 112 in the first answer: not sent back, tag stays in the text, `NOTHING_CHANGED_LINE_HELP` (P8). 112 only in the second: water tag is put under it, no claim line if it does not claim (P4). No defect.
- D4 result: `extractLogActions` strips every closed tag and returns the actions; `withLogsOf` puts tags last and one per kind, so one action per kind; the stored row has the stripped text; crisis/doctor/emergency lines are added to the stripped text after it (index.ts:1608-1613), so tags do not disturb them. `withoutTools` (emergency) turns the check off. No defect.
- D5 result: 14 breaks on a copy (M1 112 sent back, M2 log not kept, M3 no YOUR_LOG_STANDS, M4 line from final only, M5 wording flipped, M8 last round asked, M10 cards ignored, M12 always YOUR_LOG_STANDS, M13 named without namedAsked, M17 oldest wins, M24 free user skipped, M26 no dedup against reply, M27 no unbacked after failure): all red but M5 (finding 5). All 139 tests of the named files pass at head. Tree put back and clean.
- D6 result: false or stale: plan "never a third" and "one more request" (finding 3). Rule file coach-prompt.md row `coach_plan_change_claim`: true. Diagnosis writer line 532 is the push into saidBeside (the branch begins at 527), reader 923 and index.ts 1608 are right. Plan 3 "Five breaks": see finding 5. OI-780 text is right. Backups: ai-proxy v165_6a0259b, ai-media-proxy v57_6a0259b, names fit; only docs/reviews/ab9e00b9c-review.md still names the old v162_6d917f1 and v54_45b7691 files (a historic review).

Not done: the saved payloads were not read; no live call; test/ and integration_test not run; the other callers of `runToolLoop` (ai-media-proxy has no tools) not traced past ai-proxy.

## Founder triage notes
<filled in by founder during triage>

## Tuning entry
- **2026-12-28** - blast-radius platform - 5 findings; 0 false_alarm; tuning: none (a lens for sentences that take a log back with no word of the log is worth adding).
