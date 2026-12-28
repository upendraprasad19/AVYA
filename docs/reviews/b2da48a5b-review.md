---
reviewed_at: 2026-12-28T01:04:16+05:30
staged_against: ca7618f4eba5fdd9cd03d04e1153c6f9fd309dc6
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer-reader drift, safety wording, regex coverage, tool-loop exits, test mutation, docs]
findings_count: 9
reviewed_commit: b2da48a5b21993c3044dc75ee10fcb1a97391413
verdict: accepted
verdict_note: accepted by the author under the founder's delegation of 2026-12-16; every finding is terminal; two more looks, at bdc73ca04 and at the reviewed commit
---

# Code review: coach-pain-gets-its-card (efba8e7d5..ca7618f4e)

## Finding 1 — P1 — safety wording (harm a)
- **file:line:** supabase/functions/_shared/emergency_line.ts:122-133 (painRule line 1) against :143-145 (EMERGENCY_RULE)
- **claim:** A message that speaks of a pain no longer gets EMERGENCY_RULE, and PAIN_RULE's first line is shorter than it. Words that the standing rule had and the pain text has not (grep of both texts): "jaw", "stroke", "face", "throat", "heavy bleeding", "a blow to the back", and the sentence "When you are not sure, treat it as one". Nothing like confusion, blurred vision, "sudden / worst", pain that goes into the arm or the jaw, dark urine after a hard session is in either text.
- **verification:** probe over emergencyAddendumFor, none on tellsOfEmergency's list, all got PAIN (tool text): "my shoulder hurts and the pain goes down my left arm", "my left shoulder hurts and the pain spreads to my jaw", "my back hurts and I have trouble speaking", "my neck hurts, my face feels numb on one side", "my knee hurts and I feel confused", "my back hurts, sudden severe, worst pain of my life", "my knee hurts and my vision is blurry", "my hamstring is sore and my urine is dark brown after crossfit". Before the change the first one had the standing rule with the arm and jaw named. Now line 5 of the text says to call modifyWorkoutForInjury "in this same answer" and "do not ask first" for each of them unless the model reads a sign out of the words of line 1.
- **suggested-fix:** Carry every item of EMERGENCY_RULE into line 1 (arm, jaw, stroke signs, face or throat that swells, heavy bleeding, blow to the head or back, sudden or severe, confusion, vision, dark urine) and the sentence "when you are not sure, it is this line". Add each to the test's list of signs and measure them with the model before the deploy (the plan's section 4 measured other pairs).
- **status:** fixed: every sign of the standing rule stands in the first line, with "when you are not sure, treat it as one"; each is pinned

## Finding 2 — P2 — regex coverage (harm c)
- **file:line:** supabase/functions/_shared/emergency_line.ts:111-114 (HURTS), :106-110 (BODY)
- **claim:** Common ways to say a joint hurts are not seen, so those messages keep the standing rule, which is the bug of the diagnosis (112, no card).
- **verification:** speaksOfPain is false for: "my knee is killing me", "my shoulder is throbbing", "calf cramp", "my hamstring cramps up", "my knee swelling", "my knee locks", "my knee gives way", "I rolled my ankle", "I broke my wrist", "my knee is inflamed", "my knee burns", "my shoulder pinches", "my knee is uncomfortable", "tender knee", "my knee is bad", "my knee feels unstable", "kneecap hurts" (BODY has no kneecap), "legs feel dead", "can't walk after leg day". "swollen" is in HURTS, "swelling" is not.
- **suggested-fix:** Add killing, throb\w*, cramp\w*, spasm\w*, swell\w*, lock\w*, giv\w+ way, roll\w*, broke\w*, fractur\w*, dislocat\w*, inflam\w*, burn\w*, pinch\w*, tender, sharp, kneecap, hammy and a test case each side (the diagnosis says a word that is added gets a case on both sides).
- **status:** fixed: about forty more ways to say it, in three scripts, each in the test's list

## Finding 3 — P2 — regex coverage (harm b, c)
- **file:line:** supabase/functions/_shared/emergency_line.ts:108 (BODY Hindi list: `pai?r`, `pa(?:o|a)n?v`) and the English words back, core, body, hands, feet
- **claim:** `pai?r` matches "par" and "pair", and "par" is the postposition "on/at". With "dard" any complaint is then a pain of the body. English "back" is also a body word: "I am back".
- **verification:** probe: "pet par dard hai", "sar par dard hai", "I am back from the gym and my stomach hurts", "my stomach hurts after my pair of shoes", "keep core tight" all gave PAIN (the text whose last line tells a PRO user to call modifyWorkoutForInjury). "sar dard" and "pet me dard" alone give the standing rule.
- **suggested-fix:** Make the Hindi foot "pair" (not "par") or require it not to be followed by "dard" as the postposition; drop "back" without "my/the/lower/upper" before it; add test cases for "sar par dard", "pet par dard" as false.
- **status:** fixed: "par" is out, and "back" after "I am" is no part of the body

## Finding 4 — P2 — test mutation (D5)
- **file:line:** supabase/functions/_shared/emergency_line_test.ts:119-130; plan_change_claim_test.ts:277-309
- **claim:** Five breaks of a kind a later change makes stayed green. The plan and the diagnosis say each of 61 breaks turned a test red.
- **verification:** copy of my own tree, one break at a time, put back: B4 BODY loses "shins, groin, thumbs" => GREEN (8 passed); B5 BODY Devanagari loses कंध and कमर => GREEN; B6 HURTS Devanagari loses अकड़|मोच|खिंचाव => GREEN; B10 TAKEN_BACK word window {0,2} to {0} => GREEN (25 passed); B11 TAKEN_BACK loses "will not|won't" => GREEN. Red: B1 order of the two checks, B2 WINDED, B3 sprain/strain, B7 no-tool text, B8 straighten|raise, B9 first-turn-counts, B12 cards list, B13 saidBeside text, B14 CARD_OF, B15 hard-failure guard, B16 per-turn dedupe.
- **suggested-fix:** one case per word of the lists named above (both sides), "I won't log it", "I did not even log it"; or state in the docs which words are not pinned.
- **status:** fixed: the five are in the tests; 164 breaks in all, each red

## Finding 5 — P2 — writer/reader (harm b, d)
- **file:line:** supabase/functions/_shared/plan_change_claim.ts:95 (TAKEN_BACK)
- **claim:** The check that "the answer took the log back" matches any of "did not / have not / will not / cannot / can't / won't / already", then up to two words, then "log". It drops every kept tag when the answer says anything of that shape about something else.
- **verification:** probe withLogsOf([water tag], reply) returns the reply unchanged (water lost) for: "I already know you logged water earlier, ok.", "I can't log your workout here, but see a doctor.", "Your knee needs rest. I won't log a thing about the plan.". Test only covers five sentences.
- **suggested-fix:** tie the negation to the tag's own subject (water, food, set, weight) or only drop the tags of the kind named; add these three as "kept" cases.
- **status:** fixed: only a sentence about that kind of log (or about none) takes it back, and not when another says it was logged

## Finding 6 — P3 — design (harm b)
- **file:line:** supabase/functions/_shared/plan_change_claim.ts:108-112
- **claim:** "Of each kind the first turn that has it counts": two meals in two tool turns ("banana" then "rice", both log_food) keep only the first; the second is lost silently.
- **verification:** probe: withLogsOf([banana, rice], "Done.").includes("rice") is false.
- **suggested-fix:** dedupe by the whole tag (or kind + data), not by kind; or say in the plan that this is chosen.
- **status:** fixed: the last turn that has the kind counts, because it may correct the one before

## Finding 7 — P3 — contract (harm c, d)
- **file:line:** supabase/functions/_shared/emergency_line.ts:156
- **claim:** `{ tools = true }` defaults to the unsafe side: a future caller without tools tells the model to call modifyWorkoutForInjury. The line-1/2/3 "No tool" is a text only: the code keeps the tool visible and planClaimCheck on for a pain with a sign of more, so a model that calls the tool beside "call 112" puts an APPLY card under it (sendsForHelp stops only the second try).
- **suggested-fix:** default false, both callers pass it; for the second, either accept it in the plan's "what can go wrong" or hide the tool when the message also holds a sign the code knows.
- **status:** fixed: off by default. A card under an answer with 112 stays possible: it takes load off a joint and changes nothing before APPLY

## Finding 8 — P3 — document (harm e)
- **file:line:** .claude/skills/edge-function-deploy-rollback/SKILL.md:398; docs/sot_registry.yaml:24280; docs/plan-reviews/coach-pain-gets-its-card.md:5
- **claim:** (a) 6.18 cites "7b41d9" and "four deploys and three rollbacks": no diagnose or incident file with 7b41d9 exists (grep docs, .claude); the OI board lists v159, v161, v163 and the back-takes v160, v164. (b) coach_write_claim_wording says "The reply text is never rewritten"; withLogsOf appends tags to it and the registry lists neither writer (CLAUDE.md 4.5). (c) The plan and diagnosis say each of 61 breaks turned a test red: finding 4. (d) The record has review_rounds: 1, verdict pending, ground_truth_verified false: it does not pass 4.12.3 at merge (expected for now).
- **suggested-fix:** cite an existing id or drop it; add withLogsOf and speaksOfPain to the registry entry; correct the sentence on the breaks.
- **status:** fixed: the entries name what exists, and the register names the appended tags

## Finding 9 — P3 — safety wording (harm c)
- **file:line:** supabase/functions/_shared/emergency_line.ts:133
- **claim:** Line 1 ends "No exercise and no tool" while the last paragraph says what else the message holds "is answered and logged as always": a message with a sign and a water log leaves the model two instructions. The plan's own data had one miss of this kind ("I have adjusted your plan").
- **verification:** read of the text; no test pins that a log beside a sign of more is allowed.
- **suggested-fix:** say in line 1 "no tool for the plan or the profile"; the log of water stays.
- **status:** fixed: "but not beside the first line", and that line says that nothing in the plan or the profile changes

## The author's triage
Each finding was checked in the code before it was answered; none was a false alarm. The second look (bdc73ca04) found two points of P3, "my knee burns" and a log taken back by a sentence about another one: both are corrected in the reviewed commit. The third look (the reviewed commit) converged with two of P3, words of the two new lists that no test held: each has its case now.

## Seat notes
- D1: speaksOfPain checks the emergency list first (emergencyAddendumFor order: switch, tellsOfEmergency, message after, pain, standing); the order and the switch are right and pinned (B1 red). Empty and spaces-only message: standing rule. After an emergency: BEFORE text, also for a pain. Time with 5,000 characters (15 shapes: repeated knee hurts, hurt, chest, sore, can't, out of breath, "pain in my" ...): speaksOfPain at most 3.3 ms, the whole addendum at most 1.0 ms. Findings 1, 2, 3.
- D2: ai-proxy passes isProUser, the same value that allTools(isPro) uses (tool-loop.ts:400; tier "pro" at modifyWorkoutForInjury.ts:38; no capability needed); ai-media-proxy always false and has no tools. withoutTools hides all tools only for the list of emergencies, which never reaches the pain text. No other reason hides the tool. Finding 7 for the default.
- D3: every way out of runToolLoop read (the Gemini failure break, the terminal text break, the rounds end, the FC2 path): hard failure skips withLogsOf (B15 red); claim retry turns hold no tag (claims needs !hasLogTag); forced call keeps the text beside it; the tool-turn text is pushed once per tool turn; a tag of another kind or a dead one is dropped (isAppTag); a tag in the answer is not repeated; a card of the same kind is not doubled (B12, B14 red). Stored row: ai-proxy extractLogActions takes the appended tags out of the reply, so the row has none, the response has them as actions. Findings 5 and 6.
- D4: only ai-proxy and ai-media-proxy read these texts; runToolLoop has one caller; tool-loop_*, crisis_line, health_first, parity_text_rules tests: 139 passed. No test in test/ or lib/ names them. The coach's one-rule register (coach-one-rule.md:156) names only the number 112 as "own": still true. Weekly report does not import emergency_line. The write-claim detector sees the text with tags removed (extracted.reply) as before.
- D5: 16 breaks, 11 red, 5 green (finding 4).
- D6: line numbers of the diagnosis (emergency_line.ts:152, tool-loop.ts:920, ai-proxy 1506, ai_coach_provider.dart:1994) are right. Finding 8.
- Tests run: emergency_line, plan_change_claim, forget_rule (green), one run of the 10 tool-loop tests with crisis_line, health_first, parity_text_rules (green), 16 break runs.

## Not done
- No model was asked; the wording of PAIN_RULE could be judged as text only.
- The plan's numbers ("61 breaks", "22 answers", "18 live answers") are not checkable from the tree.
- test/ Dart suites and the app were not run.

## Tuning entry
- **2026-12-28** - blast-radius platform - 9 findings; 0 false_alarm; tuning: a text that REPLACES a standing safety text must be diffed word by word against it; a word list that catches by regex needs the common slang for the same thing (killing, throbbing, cramp) and a check of every foreign word against its other use (par).
