---
reviewed_at: 2026-12-01T18:37:56+05:30
branch: coach-parity-l3d-v
review_type: b-pass
staged_against: 31a0f53f
blast_radius: platform
reviewer: claude-sonnet-via-agent (two fresh context-blind seats on 7092704b..31a0f53f, the CI-green head of PR #384; one delta seat on the fold commit)
lens_set: [test_passes_for_wrong_reason, guard_without_its_mirror, writer_reader_drift, record]
findings_count: 14
verdict: accepted
verdict_note: two seats, no P0/P1; seven P2 (five test gaps, two wording defects: a template question that named data the snapshot does not carry, and a swap clause that redirected a substitute request) and two P3, folded in 4aa62e38; the delta seat found no P0/P1, one P2 (the allow-list pin could be fooled by a second mention in its window) and four P3, folded and mutated red
---

# B-pass review - coach/app one rule, Landing 3d-v (the chat reply rules reach the model)

Scope: PR #384 at `31a0f53f` (CI green; `7092704b` = the main commit it was merged with). Plan
`docs/plans/2026-12-01-coach-parity-l3d.md` (3d-v); record `docs/plan-reviews/coach-parity-l3d-v.md`; closure
`docs/audit/coach-parity-l3d-v-bpass.closure.yaml`; diagnose `c5e3a9`.

Seats (fresh, context-blind Sonnet, each in its own detached worktree at `31a0f53f`; each brief carried the discipline
preamble, the author's 22 mutants and an exhaustive command list). Reports saved to the scratchpad as they arrived
(`l3d_v/bpass/report_{a,b}.md`).
- **Seat A (the switch machinery and the wiring):** 6 counted mutants, 4 survived. It confirmed OFF is the base bytes
  of the whole assembled prompt in both proxies, `CHAT_SUFFIX_LINES_OLD` equals the base suffix, the `workoutAsk`
  restructure changes nothing when the option is absent (every `enabled` x `mealItems`), the switch is read before use
  on the one prompt path of each proxy, and only `chatPromptHead` calls `captainPrompt` in production code.
- **Seat B (are the new texts right, do they fight another block):** 6 mutants, 2 survived, 3 more killed only by byte
  goldens. It confirmed /LOG is "Log workout" and /SWAP "Swap exercise" in the app, no block demands a long chat reply,
  and no other tool description asks a checklist.

## Findings

| # | Seat | Sev | Finding | Outcome |
|---|---|---|---|---|
| A1 | A | P2 | no test ran ai-proxy's real assembly: stripping the suffix from `promptParts[0]`, or injecting it under OFF, after the parts were built survived | FIXED: `chatLeadParts({chatSuffixOff, isChatChannel, writeClaimRule, mealItems})` in `_shared/ai_proxy_prompt_parts.ts` builds the head and the ICBF part; ai-proxy calls it once and the tests assemble with it; an allow-list pin: every mention of `promptParts` in ai-proxy's code is the declaration, a `.push(` or the one `.join(`, each mention checked on its own (delta D1); mutants (index write, OFF injection, `splice`, an index write inside a `.push(`, a spread copy) red |
| A2 | A | P2 | ai-media-proxy: reading the switch after the prompt (a TDZ throw on every photo turn) and re-adding the "detailed analysis" demand after the lead survived | FIXED: the read precedes `let systemPrompt`; only `+` and whitespace sit between `mediaReplyLead(!mediaSuffixOff)` and the image bullets; mutants red |
| A3 | A | P3 | the text switch is read inside `captainManual()` / `captainPrompt()` as well as by ai-proxy's `parityTextOn`; "read once" holds for the new switch only | FIXED (comment): `chatPromptHead`'s doc says so (same env per request, cannot disagree) |
| B1 | B | P2 | the `createCustomTemplate` description told the model to "state what the snapshot shows" with the example "about an hour", but the snapshot carries no session length (equipment `equipment_access` / `equipment_effective` and days `cadence.plan_target` / `current_plan_summary.days_per_week` only): the model would guess | FIXED: "the equipment and days per week the snapshot shows, plus the session length and focus if the user has not said them (for example 'Gym, 4 days a week; how long per session?')"; pinned, "about an hour" absent; mutant red |
| B2 | B | P2 | the deference to a block's exact line or order sat only in ASKING FOR DATA; "Numbers first" / "Never narrate" in REPLY LENGTH met the write-claim block's "queued line(s) FIRST" and the manual's "Name the move you are making" with no rule saying who wins | FIXED: a REPLY LENGTH line "A block below that gives an exact reply line or an order (what goes first, what to say) wins over these rules: use it as written."; "Never narrate the steps ... (one short opener naming the move is fine)"; pinned by position; mutants red |
| B3 | B | P2 | the assembled-prompt test was a tautology (lines grepped from the blocks, asserted in a prompt containing the blocks) and left out the recent-actions addendum | FIXED: the queued lines, "Put the queued line(s) FIRST", both day-swap lines and the five tile lines named literally and asserted BELOW the suffix; the recent-actions addendum assembled; the queued-line-LAST mutant red |
| B4 | B | P2 | `WORKOUT_ASK_NEW` reworded back into a checklist and `MEDIA_REPLY_LEAD_NEW` asked for "a full breakdown" both survived (checked only against their own constants) | FIXED: both pinned as reviewed literals; mutants red |
| B5 | B | P2 | the /SWAP clause would make the model ask or redirect on "give me a substitute for bench press" (a swapExercise use case), and told a FREE caller (no swapExercise, tier pro) to "use the tool" | FIXED: "swap ONE exercise but has not named which one"; "When they ask for a substitute for a named exercise, propose one."; "use the tool if you have it; if you do not, point them to /LOG or /SWAP"; mutants red |
| B6 | B | P3 | the template description still asked when the user had given all four; the media bullets list macros beside the 60-word cap | FIXED: "If the user already gave all four, call it without asking."; the bullets stay as the list of what to look at (recorded decision D-2) |

## Delta seat (fresh Sonnet, detached worktree at `4aa62e38`)

7 mutants: 6 killed, 1 survived. Report saved on arrival (`l3d_v/bpass/report_d.md`). It confirmed `chatLeadParts` is
byte-identical to the pre-fold inline array for every input and a non-chat type keeps the same ICBF ask.

| # | Sev | Finding | Outcome |
|---|---|---|---|
| D1 | P2 | the allow-list pin matched a 40-character window per match, so `promptParts.push(promptParts[0] = "x", ...)` hid the index write inside an allowed `.push(` | FIXED: every mention is found with `matchAll` and checked on its own; `/* */` blocks stripped; mutants (that one, a spread copy) red; an index write inside a block comment stays green (equivalent, by design) |
| D2 | P3 | the pin is brittle: a mention in a string passes, a legitimate new use (`.length`) reddens | VERIFIED: an allow-list is meant to fail closed; the test comment says a new use is added to the list on purpose; no string in ai-proxy names `promptParts` (grep) |
| D3 | P3 | "one short opener naming the move is fine" could put the opener before the write-claim block's queued line | FIXED: "... is fine, after anything a block below puts first"; pinned; mutant red |
| D4 | P3 | "If the user already gave all four": two of the four come from the snapshot | FIXED: "If the user has said, or the snapshot shows, all four, call it without asking."; pinned; mutant red |
| D5 | P3 | the review's A1 row overclaimed the pin | FIXED: the row names the per-mention check and the mutants it kills |

## Mutants after the folds

See the diagnose `c5e3a9`, section "B-pass folds" (17 of 17 red) and "Delta seat" (4 of 4 red, one equivalent kept green).

## Tuning entry
- **2026-12-01** - blast-radius platform - 9 findings; 0 false_alarm; tuning: a prompt-wiring change pinned by source
  counts of the call text can still be undone by any later statement that rewrites the built value (an index write, a
  `splice`, an injection under OFF); and a text change "checked" by asserting quoted lines grepped from the same
  prompt proves nothing. For a prompt assembly, put the assembly in a pure function both the handler and the test
  call, pin the handler's uses of the built array by an ALLOW-list (declaration, push, one join), and pin every
  reviewed ON sentence as a literal. Seat B's wording findings (a question naming data the snapshot does not carry, a
  swap clause that redirected a substitute request) came from reading the new text against the snapshot builder and
  the tool descriptions: a prompt text change needs that read as a seat task, not only mutants.
- **2026-12-01 (delta)** - a source pin that matches "name + N following characters" with a global regex checks only
  the FIRST mention in each window: a second mention inside the window (`push(promptParts[0] = ...)`) is never
  inspected. Find every mention (`matchAll`) and check each one from its own index.
