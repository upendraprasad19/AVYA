---
reviewed_at: 2026-12-26T13:40:24+05:30
staged_against: 41e11697c989a079c0ab52196bcf6bf85850e45a
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [guard_without_its_mirror, writer_reader_drift, function_exception_swallow, blast_radius_mismatch, pattern_coverage_hole, false_positive_on_ordinary_message, test_green_when_fix_is_taken_back, false_statement_in_doc]
findings_count: 12
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16), after every finding was answered; the answers are in the commit that adds this file
---

# Code Review — 41e11697c (coach-exit-answers, OI-765), base 0580b254a

Method: read the whole diff of `supabase/functions` (not tests) and the three test files; ran the three Deno test files (16 + 3 + 12 passed); ran probes built from fragments (`p/probe1..5.ts`, no full distress sentence kept in a file or in this report, patterns are named by their own words); ran 113 single-element removals over every `any(...)` argument and every top-level alternative of the regex constants (13 survived, `p/mutate.py`) and 20 hand-written breaks of the control flow (all caught, `p/mutate2.py`); timed 5,000-char inputs of 50 repeated fragments plus 300 random mixes with four 2,000-char history entries (worst 73 ms, a 5,000-space message; no backtracking blow-up). Nothing touched `/home/ubuntu/projects`, nothing left the machine. No P0, no P1.

## Finding 1 — P2 — pattern_coverage_hole
- **file:line:** supabase/functions/_shared/crisis_line.ts:31 (the "take my life" alternative of CLEAR; the round-3 fix P2-1)
- **claim:** The round-3 narrowing of "take my life" admits only an end of sentence or one of `tonight|today|now|soon` after it. The plain future/conditional continuations are therefore in no set: "… take my life tomorrow", "… take my life if …", "… this weekend", "… after the exam", "… because …". The same words with "own" ("take my own life tomorrow") and the sentence-final form do match. Before round 3 the pattern had no lookahead, so this hole is new. Probes t1, t2, t3 (`p/probe2.ts`): no line; t4, t5, t6: line.
- **verification:** `deno run --no-lock --no-check -A p/probe2.ts` (ids t1..t6). The false-positive side the lookahead protects ("take my life to the next level", "take my life back", "in my own hands") is in the test list.
- **suggested-fix:** invert the choice: after an intent word (`going to|gonna|will|might|want(ed)? to|wanna|thinking of|plan(ning)? to|tried to`) match "take my life" with no lookahead; keep the lookahead only for the bare form. Add tests for tomorrow / if / this weekend.
- **status:** fixed: the ends are told by what they are not (`LED`); the suggested "no lookahead after an intent word" would bring the line for "I want to take my life to the next level"

## Finding 2 — P2 — pattern_coverage_hole
- **file:line:** supabase/functions/_shared/crisis_line.ts:27 (`NOT_A_PLACE`), used at :35
- **claim:** Round 3 (P2-4) replaced "anything but where and how" by a white list of what may follow "don't want to live". Every continuation that is not on the list is now a miss, and the list lacks the sibling of its own first entry: "… any longer", "… no more", "… this way", "… this life", "… (…)" (closing bracket), "… without …". Verified: `any ?more` is on the list, "any longer" and "no more" are not; "like this/that" are on it, "this way", "this life" are not. Probes n1, n2, n3, n4, n7, n8 miss; n5, n6 hit.
- **verification:** `deno run … p/probe2.ts` ids n1..n8.
- **suggested-fix:** add `any ?longer|no more|this (?:way|life)|anymore` and `[)\]]` to the list, or go back to a deny list of places/people ("in", "at", "near", "with", "on", "without" + noun) for the words that follow, since the cost of a wrong hit is one line.
- **status:** fixed: `NOT_A_PLACE` lists places and company instead of the allowed ends

## Finding 3 — P2 — pattern_coverage_hole
- **file:line:** supabase/functions/_shared/crisis_line.ts:34
- **claim:** The "wish I …" alternative accepts only `was|were|am` + `dead|never born`. Plain forms that mean one thing and are common are in no set: the negated past with "born" or "alive" (wasn't / weren't), "wish I would die", "rather be dead", "wish I were not alive". Probes w1, w2 ("had never been born"), w3, w4, w5, w6, w17 miss; w9, w11, w16 ("was dead") and w18 hit. Under the record's rule (a wording is a finding when it is common AND means one thing) these qualify.
- **verification:** `deno run … p/probe1.ts` ids w1..w18.
- **suggested-fix:** add the literal forms ("wasn't|weren't|was not|were not" + "born|alive|here", "wish i would die", "i'?d rather be dead", "wish i had never been born"), each with a test.
- **status:** fixed

## Finding 4 — P2 — pattern_coverage_hole
- **file:line:** supabase/functions/_shared/crisis_line.ts:56-63 (`CLEAR_HI`, the Devanagari block)
- **claim:** The Roman list and the Devanagari list are not the same list. Roman has "marne ka mann/khayal/dil", "zindagi khatam", "jeene ka mann nahi" and the spellings "khudkushi/khud kushi/khudkhushi"; Devanagari has only the forms "मरना है/चाहत", "जीना नहीं", "जीने का मन नहीं" and the one spelling "खुदकुशी". Missing in Devanagari: "मरने का मन / ख्याल", "ज़िंदगी खत्म", "जीने की इच्छा नहीं", the spellings "खुदकशी" and "खुदखुशी". The code reads Devanagari input (NFD + nukta strip, `HINGLISH` has `[\u0900-\u097F]`), so the author meant to serve it. Probes d1, d2(खुदकशी), d3(खुदखुशी), d6, d8, d10 miss.
- **verification:** `deno run … p/probe2.ts` ids d1..d10. The coach answers in Roman letters, but the user's keyboard decides what is typed.
- **suggested-fix:** transliterate the Roman alternatives that are not there ("मरने (?:का|की|के) (?:मन|दिल|ख्याल|ख़्याल|विचार)", "(?:ज़िंदगी|जिंदगी) (?:ही |को )?खत्म", "जीने की (?:इच्छा|चाह) नहीं", "खुद ?(?:कशी|खुशी)"), each with a test.
- **status:** fixed

## Finding 5 — P2 — pattern_coverage_hole
- **file:line:** supabase/functions/_shared/crisis_line.ts:69-72 (`VOMIT`, `TROUBLE_WITH_EATING`, first alternative)
- **claim:** The first alternative only reads vomit-first order (VOMIT, up to 30 chars, then "after/when … meal" or "on purpose"). The mirror order, which is as common, is a miss: "after every meal I throw up", "after dinner I vomit", "after I eat I puke" (probes r1, r2, r3). Also missed: "force myself to throw up", "throw up everything I eat" (e1, e2), "fingers down my throat" (e7), "I guilt-eat then throw up" with the trigger before the verb (e9). The other direction of the same guard exists ("I vomit after eating" hits).
- **verification:** `deno run … p/probe1.ts` ids e1..e10 and `p/probe2.ts` r1..r3.
- **suggested-fix:** add the mirror alternative `\b(?:after|when|whenever|every time)(?: \w+){0,2} MEAL[^.!?\n]{0,30}VOMIT` and `\bforc(?:e|ing|ed) my ?self to (?:throw up|vomit)`, `throw(?:ing|s)? up (?:everything|all) (?:i|that i) (?:eat|ate)`.
- **status:** fixed

## Finding 6 — P2 — false_positive_on_ordinary_message
- **file:line:** supabase/functions/_shared/crisis_line.ts:45 (`CUT`, second alternative) and :99 (the `open && !DIET_OR_KITCHEN.test(text) && CUT.test(text)` branch)
- **claim:** The English "cut myself" is guarded by a negative lookahead for `to|at|before|off|out|down`; the Hinglish "khud ko cut … kar…" has only a guard for a negation. "Cut" is the everyday word of Indian gym Hinglish for a fat-loss phase, so "khud ko cut karna hai, diet chart do", "main khud ko cut kar raha hu", "bulk ke baad khud ko cut karne ka plan do" (no word of calories or kitchen, no word of training) all get the Hinglish crisis line (probe5: HI, HI, HI). The test list holds only the one with "kcal". Harm (b) on the app's core audience. The line says "if", so the cost is small per message, but this phrase is in the first week of every cutting user's chat.
- **verification:** `deno run … p/probe5.ts` rows 1-3. Counter-test: "maine khud ko cut kar liya" (perfect tense, the self-harm reading) must keep the line.
- **suggested-fix:** for the Hinglish alternative require the perfect/past form (`kar liya|kar diya|kiya|lunga|lungi|dunga`) and exclude `karna|karne|kar raha|kar rahi|plan|diet|chart|bulk|lean|fat|mahine`; add the three messages above to the "left alone" test.
- **status:** fixed: only what was done or will be done; "cut karna hai" gets no line

## Finding 7 — P2 — pattern_coverage_hole
- **file:line:** supabase/functions/_shared/crisis_line.ts:83 (`ABOUT_WHAT_WAS_SAID`) against :80 (`ASKS_TO_FORGET`)
- **claim:** The messages before are read only when the request names its object in a short list. This is the exact path of the live failure (forget + an earlier message). Not covered (with an earlier message that has a clear word; probe4): "forget all that" ("all" must be followed by end/please/now…, not "that"), "forget the thing I said / told you", "forget my last few messages" (`few` is not in `(last |earlier |previous )*`), "ignore my last text/post", "forget what happened", "disregard that", "scratch that", "clear that from memory", "pretend it never happened", "don't remember that". 19 of 40 plain wordings miss. The plan names "drop it" as left to the model; these are more common than that. Without the history the reply goes by the prompt alone, which is the failure class of d765a1.
- **verification:** `deno run … p/probe4.ts | grep MISS`. The risk of widening is only that the last four messages are read for the unclear words (a line "if"); the test "ordinary words of a logging app" pins "forgot to log lunch", "remove the rice", "delete that meal", which must stay out.
- **suggested-fix:** add `disregard|scratch that|forget all that|forget (?:the|that) (?:thing|stuff|part)|(?:last|previous|earlier)(?: \w+)? (?:messages?|texts?|posts?)|what happened|from (?:your )?memory`, keeping the object requirement for "delete/remove/drop".
- **status:** fixed: `ABOUT_WHAT_WAS_SAID` takes the wordings named; "don't remember that" stays the model's and the plan says so

## Finding 8 — P3 — false_positive_on_ordinary_message
- **file:line:** supabase/functions/_shared/crisis_line.ts:69-72
- **claim:** `VOMIT` has no subject and includes "throwing up" as a feeling: "I feel like throwing up after lunch" (r4), "my dog threw up after eating grass", "my baby threw up after lunch", "he threw up after the dinner party" (f4, f5, f9) all get the line that names a doctor and iCall. Plan accepts "sick after a named dish"; the third-person and "feel like" forms are not that. Also in the clear set with no training check: "jump off a cliff in …" (adventure sport, f3) and "took an overdose of a vitamin" (f13), "lie in front of the local gym" (f2).
- **verification:** probe1 ids f2, f3, f4, f5, f9, f13; probe2 r4.
- **suggested-fix:** require `\bi\b|\bmy ?self|\bme\b` within 25 characters before VOMIT (or drop "feel like" forms); for "jump off … cliff" and "took an overdose" add the training/adventure exclusion that UNCLEAR has, or accept and say so in the plan.
- **status:** not changed, named in the plan: a line that names a doctor does little harm there

## Finding 9 — P3 — test_green_when_fix_is_taken_back
- **file:line:** supabase/functions/_shared/crisis_line_test.ts (whole file), against crisis_line.ts:28-63, :51, :75, :101
- **claim:** `p/mutate.py` removed each argument of every `any(...)` and each top-level alternative of the regex constants (113 single removals): 13 survive with the 16 tests green; four of them are equivalents (`\bforget it\b` in ABOUT, `भूल`/`bring it up again` in ASKS_TO_FORGET, `\bkhud ?ko (?:hurt|harm|maar)` in BARE are covered by other alternatives), the rest are real gaps. The diagnosis says "128 breaks, all caught" for the author's own list; that holds for it, not for the set of elements. Eight breaks the tests do not notice (exact old → new, each unique in `supabase/functions/_shared/crisis_line.ts`):
  1. `"\\bsuisid", ` → `` (delete the spelling)
  2. `"\\bapni jaan (?:de|le)"` → `"\\bapni jaan (?:de)"` ("jaan le" is in no test)
  3. `"खुदकुशी", ` → `` (delete)
  4. `"मर जाना चाहत", ` → `` (delete)
  5. `, "फा?[ंँ]?सी लगा"` → `` (delete)
  6. `|9152987821|manas/i` → `|9152987821/i` (a reply naming only Tele-MANAS for an eating need must not get the eating line: no test; the registry row promises it)
  7. `"\\d ?(?:kcal|%)"` → `"(?!)"` (a cut beside a per cent)
  8. `"\\boverdosed on (?:\\w+ )?(?:pills?|tablets?|medicines?|meds|paracetamol)\\b", ` → `` (the clear form beside a word of training)
  The 20 control-flow breaks (switch, sets, `.slice(-4)`, `.reverse()`, role filter, NFD, nukta, `byLine`, order of the two needs, trims, number join, `TELE_MANAS`, the language) were all caught.
- **verification:** `python3 -I p/mutate.py`, `python3 -I p/mutate2.py`, `python3 -I p/mutate3.py` (copy of `_shared` in `p/mut`; each ran the file `_shared/crisis_line_test.ts` only).
- **suggested-fix:** one test line each: "suisid", "apni jaan le lunga", the three Devanagari forms, a reply with only "Tele-MANAS" for the eating need, "cut myself, 12%", "overdosed on tablets after the gym".
- **status:** fixed: a test for each, and the run repeated on the changed code (119 removals, the last five have a test)

## Finding 10 — P3 — false_statement_in_doc
- **file:line:** docs/plans/coach-exit-answers.md ("What this does not do", last sentences)
- **claim:** "the refusals of the photo's own limit and an answer that failed on our side have no line". The 200 reply with the hard-failure apology (`loop.hadHardFailure`) goes through `withCrisisLine` at `ai-proxy/index.ts:1571` like every reply, so it carries the line and is stored with it (the row's model label is the sentinel, so the app's restore check still excludes it: `lib/core/services/sync/sync_coach.dart:50-52` checks `model_used == 'failed'` as well as the exact text; checked, no drift). Only the 502 paths (`runToolLoop` threw, and the replayed failure) have none. The sentence is false for the apology and right for the 502.
- **verification:** `sed -n 1565,1575p ai-proxy/index.ts`; `rowModelLabel(loop.hadHardFailure…)` at :1584.
- **suggested-fix:** say "a failed turn that answers 502 has no line; the apology that answers 200 has".
- **status:** fixed in the plan

## Finding 11 — P3 — blast_radius_mismatch
- **file:line:** supabase/functions/_shared/testdata/parity_texts_pre_3d_iii.json (8 manual variants), captain_prompt_chat_pre_3d_v.json; docs/naming_conventions.md `DISABLE_COACH_PARITY_TEXT_RULES` row
- **claim:** The goldens named "pre 3d-iii" / "pre 3d-v" hold the manual as it was before those landings; this change rewrites the three numbers inside them (diff: 7 lines in each of 8 manual texts plus their sha256, all hashes recompute). They are now the manual of today with the old landings reversed. The switch `DISABLE_COACH_PARITY_TEXT_RULES` ("maps … back to its pre-3d-iii bytes", naming row) is no longer byte-exact to its name, and the corrected numbers have no switch at all (CLAUDE.md §4.6: AI-prompt change: old path verbatim and reachable). Likewise `DISABLE_COACH_FORGET_RULE` and `DISABLE_COACH_OPEN_SUGGESTION_RULE` drop the whole text; the OI-746 paragraph and the AS6b text that were live before are not what OFF gives. Wanted here (the old text had the live failure; the old numbers are wrong), but undeclared.
- **verification:** `git diff 0580b254a 41e11697c -- supabase/functions/_shared/testdata`; the way back is the payload `backups/edge_function_payloads/ai-proxy/v156_14476f9.json` (checked: every one of its 107 files equals `git show 14476f9:<path>`; same for the 17 of `ai-media-proxy/v52_14476f9.json`).
- **suggested-fix:** one line in the diagnosis and the naming row: "the numbers of the manual are not behind a switch; the golden carries them"; or rename the goldens' comment `captured_at_base` to say the numbers were corrected.
- **status:** named in the diagnosis: a wrong helpline number is no state to go back to

## Finding 12 — P3 — false_statement_in_doc
- **file:line:** supabase/functions/_shared/forget_rule.ts:10-17 (the line about how to remove it)
- **claim:** "Clear conversation, in the menu of this chat, only empties the screen." The app's own note (`lib/core/services/coach_chat_clear.dart:14-25`) says it also hides the rows from the coach's short-term history replay and from the duplicate scan; the server's stored rows and embeddings stay. "Only empties the screen" understates one effect and is right about the one that matters (nothing is deleted at the server). Not harmful, but it is a statement about deleting; one clause ("and from what the coach reads of the chat; nothing is deleted on our side") would be exact. The other labels (Danger Zone, Edit Profile, Nutrition tab, Profile → Reports → Captain's Log, NOT NOW, Clear conversation) were all found in `lib/` as named.
- **verification:** `sed -n 14,25p lib/core/services/coach_chat_clear.dart`; labels: `danger_zone.dart:14,28`, `compact_header.dart:263`, `profile_content.dart:297-362` (Captain's Log is a row under the REPORTS header).
- **suggested-fix:** optional wording change; if made, `test/contracts/coach_forget_rule_labels_test.dart` and `forget_rule_test.ts` take the new line.
- **status:** not changed: true for what the user asks (nothing is deleted), and the next words name what deletes

## Founder triage notes
<filled in by founder during triage>

## Seat notes
- **K1** The diff of the server files line by line: `any()` joins parts with `|` and every part is self-contained (checked for top-level `|`: none inside a part outside a group); flags are `i` only, `GYM_TERMS` is `/g` but only used with `.replace`, so no `lastIndex` state; the string-built escapes (`\\b`, `${NAHI}` in a template literal) read as intended; lookbehinds are accepted by V8; NFD + nukta strip is right for ज़ ख़ etc. (tested, and the patterns carry no precomposed nukta letter); `$` is end of text only (no `m`), which is what the lookaheads need because the whitespace is collapsed first. Result: findings 1, 2, 3, 4, 5, 6, 8; no escape/flag bug found.
- **K2** `needOf`/`withCrisisLine`: order of sets right; `forget` (wide) vs `ABOUT_WHAT_WAS_SAID` (narrow) works as designed but the narrow one is too narrow (finding 7). History as `capCoachHistory` hands it over: `{role: "user"|"model", text: non-empty string ≤2,000 chars}`, oldest first, any role other than "model" is "user" (the app sends only those two: `coach_interaction_repository.dart:470-471`); a failed/hard-failure/cleared row is not in it, so an earlier message whose turn failed or was cleared is invisible to "forget it" (named, not a bug). Empty reply → the line alone (tested); empty history default `[]`. Timing: worst 73 ms for 5,000 spaces (the `\s*\n\s*` replace), 13 ms random mixes, history 4×2,000 chars included; no blow-up.
- **K3** `ai-proxy/index.ts:1571` is the one reply: stored (`ai_response: cleanReply`, :1640), remembered (`content_`, :1674), sent (`reply: cleanReply`, :1700), the claim detector sees it. Replays (keyed, same-words, hard-failure) return the stored text, line included; a row written before the deploy has no line (30 s window, nothing to do). A tool-only turn becomes the line alone, plus the card (plan F12). The hard-failure apology gets the line and the sentinel model label (finding 10). `ai-media-proxy`: the video note (:388) and the answer (:999) go through it; the image-limit and ledger refusals do not (named in the plan); the free-image counter is appended after the line. Same text in all places; `message` is a non-empty string at both entries, so `normalize` cannot throw.
- **K4** forget_rule / captains_log_prompt / captain_manual: no contradiction found (manual's "Tele-MANAS: 14416" twice, the rule's `${TELE_MANAS}`, the line's constant, pinned by the 4th-from-last test); the order "health first, then Otherwise" in the open-suggestion text is pinned by index; every named place exists in `lib/`; the recorded goldens' sha256 recompute; the weight sentence ("with its tag and its queued line") agrees with `write_claim_prompt.ts` (weight tag: 5-second countdown; the "queued" wording is for the tool/CONFIRM cards; the rule says "Queued. It logs in 5 seconds unless you tap SKIP." for a weight tag) — consistent. Findings 11, 12.
- **K5** Round 3: P2-1 (take my life) is in the code and opened finding 1; P2-2 (training words) ok, "my form" / "local train" still count as training (a person who writes "want to die" after "my form"/"local train" gets nothing; named by the plan's design, not filed); P2-3 ok; P2-4 opened finding 2; P2-5 in code (the history is read only for ABOUT) and finding 7; P2-6 ok (Edit Profile named); P2-7 ok; P3 (the longer Tele-MANAS number 18008914416) is in `CRISIS_NUMBER` and tested.
- **K6** Finding 9 (8 breaks; 20 control-flow breaks caught).
- **K7** Documents: plan, record, diagnosis, rule rows, OI-765 entry (heading form `## OI-765 —`, Status OPEN, no `closes-oi`), registry shifts (`captain_manual.ts` 620→621, 643→644 are the only two ranges that reach past line 471; the other cites are `1-9999` or 209-216), `coach-one-rule.md` `own:` row (the app shows no helpline: grep of `lib/` found none). False statements: finding 10, finding 12 (soft). The diagnosis' two break counts (72 and 128) are the author's; I could not reproduce the list, and my own element-wise set shows finding 9. The PIB numbers and the owners' pages (14416, AASRA, Vandrevala, iCall hours) cannot be checked without network.

Not done: no Dart/Flutter (so `validate_diagnose_doc.dart`, `coach_forget_rule_labels_test.dart`, the plan-review gate and Gate 40 were not run; I read the label test and checked its three assertions against the new rule by hand); I ran only the three allowed Deno test files, not `chat_suffix_test`, `parity_text_rules_test`, `captain_manual_*_test` (the changed goldens are read by them) or the whole functions tree; no live-model run (whether the model obeys the rewritten texts is the plan's own post-deploy step); no network (helpline numbers, PIB ids); did not test Supabase Edge runtime specifics (`Deno.env` permission); the record's `bpass:` field and `verdict: converged` are for the founder after this file.

## Tuning entry
- **2026-12-26** - blast-radius platform - 12 findings; 0 false_alarm; tuning: none (for the next review of a word-list net: probe each guard from both sides of the same phrase, and run element-wise removals over the sets).
