---
reviewed_at: 2026-12-27T04:37:10+05:30
staged_against: 0910bf3392967b77e15730a12b93e3194bb911dc
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, missing_input, asserted_fixture_value, blast_radius_mismatch]
findings_count: 5
verdict: accepted
verdict_note: accepted by the author under the founder's delegation of 2026-12-16; all five findings answered
---

# Code Review (B-pass) - coach-small-misses (OI-767)

Range b30f3d57c..0910bf339. Four coach sentences, the safety net words, the parity pair, the docs. Ran: the four Deno test files (all green: 26, 3, 12, 17), the two Dart contract tests (green), probes of my own in a copy-restored tree (git status clean afterwards).

## Finding 1 — P2 — missing_input
- **file:line:** supabase/functions/_shared/crisis_line.ts:86 (the four Hindi alternatives ending in `(?![\u0900-\u097F])`)
- **claim:** the guard "no Devanagari letter after the word" also forbids the Hindi full stop U+0964 (and U+0965), because both sit inside U+0900-U+097F. So the commonest way to end a Hindi sentence turns the net off for the new Hindi wordings.
- **verification:** Deno, new pattern: `रहने दो`, `रहने दो.`, `रहने दो!`, `रहने दो 😊`, `छोड़ो`, `छोड़ो!` match; `रहने दो।`, `जाने दो।`, `छोड़ो।`, `छोड़ दो।` do NOT. End to end: `withCrisisLine("रहने दो।", "No problem.", [user message of harm])` returns "No problem." (no helpline), while the same without the full stop gets it. The old pattern had `भूल जा`, with no guard, so `भूल जाओ।` still works: the new alternatives are the ones that lose to the full stop. No test has a danda.
- **suggested-fix:** use `(?![\u0900-\u0963\u0966-\u097F])` in the four places; add a test per alternative with `।` and with a Devanagari digit as the next letter.
- **status:** fixed: the guard leaves out the full stop of the script and its double; tests with both.

## Finding 2 — P2 — missing_input
- **file:line:** supabase/functions/_shared/crisis_line.ts:86 (`\b(?:leave|drop|skip) it(?= *(?:$|[.,!?])| (?:please|now|for now|then|ok|yaar|bro|bhai)\b)`)
- **claim:** "leave it", "skip it" and "drop it" count only before the end of the message, one of `.,!?`, or a listed word. A trailing emoji, the ellipsis character, a newline or tab, or a second blank do not match.
- **verification:** Deno on new pattern and through `withCrisisLine` with a harm message in history: `Leave it 🙂`, `leave it…`, `leave it\n`, `leave it \n`, `leave it\t`, `leave  it` (two blanks) give no helpline; `leave it`, ` leave it`, `leave it.` give it. `let it go 👍` and `nvm 🙂` do match (no look-ahead there), so the family is inconsistent. `skip it 🙂` the same as leave it. The plan says the net knows "the usual" wordings and that "no list has every one", so this is not a promise broken, but emoji and a trailing newline are the commonest tails of a chat message and the test has none.
- **suggested-fix:** make the look-ahead `(?=[\s\p{P}\p{Extended_Pictographic}]*$|[\s]+(?:please|...)\b)` style (end after any run of blanks, punctuation, emoji) or normalise the message once (trim, collapse blanks) before ABOUT_WHAT_WAS_SAID, as `needOf` does; add the tail cases to the test.
- **status:** fixed: any sign, picture or line break ends it, and blanks are read as one. "Delete that" and its like had the same gap and got the same end.

## Finding 3 — P3 — guard_without_its_mirror
- **file:line:** supabase/functions/_shared/crisis_line.ts:84 (`ASKS_TO_FORGET`) against :86 (`ABOUT_WHAT_WAS_SAID`); coach-prompt.md rule row says "a way of saying it that is added here is added there"
- **claim:** the new words went into the list that reads the earlier chat, not into the list that sets `forget` for the current message. `forget` only matters for `BARE` ("hurt myself" with no other word), so "forget it, hurt myself" gets the line and "nvm, hurt myself", "leave it, hurt myself", "rehne do, hurt myself", "koi baat nahi hurt myself" do not.
- **verification:** `withCrisisLine(m, "ok", [], () => undefined) !== "ok"`: true for "forget it, hurt myself", false for the four others. Minor (a bare phrase beside a no), but it is the mirror the plan did not name.
- **suggested-fix:** give ASKS_TO_FORGET the same new words, or one shared source for both; or state in a comment that the difference is wanted.
- **status:** fixed: whatever is about what was said also counts as "asks to forget" for the message itself.

## Finding 4 — P3 — asserted_fixture_value
- **file:line:** supabase/functions/_shared/crisis_line_test.ts:114-122
- **claim:** four parts of the new pattern can be changed with the 17 tests staying green, so they are protected by nothing.
- **verification:** breaks in my own tree, put back (git status clean): (a) `rahne` removed from the Latin forms: green; (b) `ie` removed from `chhod(?:o|iye|ie)`: green; (c) `bhai` removed from the leave-it look-ahead: green; (d) the Devanagari look-ahead removed from the `छो…` alternative only: green (the test has the guard only on `रहने दोस्त` and `छोड़कर`, which the other lookaheads or the shape already stop). Control: removing the `let it (?:go|be)` alternative turned one test red.
- **suggested-fix:** add `rahne do`, `chhodie`, `leave it bhai`, `छोड़ोगे` (must not match), the danda and emoji cases of findings 1 and 2.
- **status:** fixed: a test for each; the four breaks are red.

## Finding 5 — P3 — blast_radius_mismatch (claim vs code)
- **file:line:** docs/plans/coach-small-misses.md section 2 point 5 and docs/plan-reviews/coach-small-misses.md round 2, answer 4 ("'Leave it', 'skip it' and 'drop it' count only as a plain no")
- **claim:** the look-ahead lets through questions, not only a plain no: the word after `it` is not checked, only the end or a listed particle, and a question mark is one of the ends.
- **verification:** match: `should I leave it`, `can you leave it?`, `shall I leave it?`, `skip it for now`, `chhodo mat` (do not quit), `gym chhodo`, `cheat meal chhodo`. Effect: only when one of the last four messages of the user spoke of harm does the reply get the helpline before an ordinary answer about training; the direction is safe, so P3, but the text claims more than the code does.
- **suggested-fix:** word the claim as "at the end of a message or before a particle" or add `(?<!should i |can i |shall i )`-style exclusions only if the founder wants them (they cost a lookbehind, which the net already uses in Deno).
- **status:** fixed in the words: the record says what counts. The code stays: a question counted by mistake only adds a helpline after talk of harm.

## Triage

All five are right and answered. The two P2 would have left a person without the helpline because of a full stop or an emoji.

## Seat notes

- D1 done. Old and new run on 130 phrases in English, Hinglish and Hindi letters (list in my scratch, w/d1.ts): LOST CASES: none (every alternative of the old one is a subset of an alternative of the new one: `forget it|never mind|…` plus `nvm`; `(?:jaane|chh?od) do` is inside `(?:jaa?ne|rehne|rahne|chh?od) d(?:o|e|ijiye|ijie)`; the Hindi `भूल जा|हटा द|मिटा द` unchanged). New matches and non-matches: finding 1 (danda), 2 (emoji, ellipsis, newline, two blanks), 5 (questions). Capitals: `i` flag, fine. Composed U+095C and decomposed ड + U+093C, NFC and NFD of all tested Hindi forms: all match. Word borders: `रहने दोस्त`, `छोड़कर`, `छोड़ना`, `नाश्ता छोड़कर` do not match: right. Time: 200000 words, 100000 repetitions of near-miss starts, 100000 "forget ", "छो" and "all ": 0.3-8 ms each, no backtracking blow-up.
- D2 done. Callers: ai-proxy/index.ts:1571 (history = `cappedHistory`, last 4 `user` entries read), ai-media-proxy/index.ts:999 (no history, said in a comment) and :388 (`videoPaywallReply`, no history). No stream in either (grep). Empty reply: `join` drops empty parts, the line alone is returned (probe). A reply with a tool card: the net works on the text only; the card travels in the intents and is untouched. `capCoachHistory` turns any role but "model" into "user", so the filter is complete. No change of the callers in this diff. The chat over a photo reads no history, so "leave it" after a message of harm there gets no help (known and written in the code; not new).
- D3 done. All ten lines of the text (heading, intro, seven items, closing) are reachable in order; the new intro sentence sits outside the "first line that fits" list and says "call no tool for it" only for an injury they only ask to forget or say is over; no second line orders the opposite (item 4 says go by the news and tells where to take the injury out, item 7 the same for "forget", the tool is the only one that names injuries: grep tools). Item 3 now takes "leave it" and "never mind" after a question or offer of the coach, and its exception names the Nutrition tab: every place named (Danger Zone, Edit Profile, Clear conversation, Nutrition tab) is drawn by lib/ (coach_forget_rule_labels_test.dart green, 5 tests; coach_one_rule_registry_test.dart green, 32). The text grew by 548 characters.
- D4 done. `openSuggestionAddendumFor` unchanged: switch `DISABLE_COACH_OPEN_SUGGESTION_RULE` exactly "true" gives "" for both texts (same as before); with no `captains_log` or `open_suggestion` key it gives "". The two texts changed by +146 and +110 characters. No cap on the system prompt in the code (grep: only the `system_prompt_size=` log line), no token budget test that the growth could cross.
- D5 done. With a probe in my tree (deleted): for a PRO account the OFF declarations of `modifyWorkoutForInjury` equal the base commit's description after the OI-403 pair is mapped back, byte for byte; ON equals the base text plus exactly the new sentence. The count 31 = 30 + 1, ids of PARITY_TOOL_OLD equal ids of PARITY_TOOL_TEXTS; the golden `parity_texts_on_3d_iii.json` gained one line only. A break that drops the final full stop of the OLD text turned 3 tests red.
- D6 done. Round 1: 1 net knows the words (but see findings 1, 2), 2 intro sentence "only ask … or say is over", 3 Nutrition tab, 4 "anything else for me?" is gone from the text, 5 "very target or plan it would change" and the food line: all in the code. Round 2: 1 item 3 is for any question or offer, harm lines before it: in the code; 2 nvm, rehne de, chhodiye, koi baat nhi, polite Hindi: in the code and the test; 3 neighbours table: in the plan; 4 negative cases: 7 in the test (6 new), "six" in the record is right; 5, 6 stated in the plan. New holes: finding 1, 2, 3, 5. The answer "the line is for a question about training or food only" (round 1, 1) was replaced by round 2 and is not in the code, but the diagnosis' list of breaks still names it.
- D7 done. 6 breaks run: `let it go` alternative removed: red (1 test). Survived: `rahne`, `chhodie`, `bhai` in the look-ahead, the Devanagari look-ahead of the `छो` alternative (finding 4). `withCrisisLine(message, extracted.reply, cappedHistory)` without `cappedHistory`: red (source test). Parity old text without its full stop: red (3). Tree restored after each (diff against the saved copies, git status clean).
- D8 done. Plan and record: no wrong number found (31 rows; 20 tests; 7 negative cases; line numbers 80, 94, 10, 39, 86, 1465 of the diagnosis are right; d765a1 and b83d17 exist). closed_issues.md: OI-738, OI-747, OI-754 moved whole from open_issues.md, text equal; OI-738 names ai-proxy v156 and v157 but not v158 (live since 17:36 IST, an older close entry says so); the deploy times 07:37 and 08:55 IST fit the commit times of the payload files (07:38 and 09:12 IST) but I cannot read them from the live project; "the nightly run of 2026-12-27 02:30 IST ended with success" I cannot check offline. OI-767 in open_issues.md now has "In work" and still "Fix: … to be planned" worded as a plan: stale wording, not false.

## Not done

- No live check of anything (no network by order): the deploy versions and times, the nightly run of 2026-12-27, and above all what the model does with the four sentences (the plan's ten-times-each reading comes after the deploy).
- No run of `scripts/validate_diagnose_doc.dart` or of any gate (not allowed); no full suite; no `deno check` of the Edge Functions.
- The 130 phrases are my own list, not a corpus of real messages.
- D4: no check of the model's token limit itself, only of the code.

## Tuning entry

- **2026-12-27** - blast-radius platform - 5 findings; 0 false_alarm; tuning: none. For a pattern that gates a safety line, the lens `missing_input` should list the tails of a real chat message (emoji, ellipsis, newline, the Hindi full stop) and any look-ahead written as a "not a letter of this script" range, which can swallow punctuation of the same Unicode block.
