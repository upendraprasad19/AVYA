# The server stops the AI for an ended free account (unit C2)

Version 3, after review rounds 1 and 2. Part of `2026-12-30-ai-stops-after-week-four.md` (this file replaces its C2 section); needs C1
(`2026-12-30-free-ai-end-date.md`). Tier L (Edge Functions). Inline. One switch, `free_ai_config.is_on`,
off: every answer is the same as before. The cost of a free AI call: one read, and once per person one stored row (C1).

## The check

`_shared/ai_access.ts` gets `freeAiEnded(client, userId)`: `aiAccessFor(...) === "ended"`. "unknown" is
not ended: today's daily caps still bound the cost, and a failed read never locks a payer out. A door
that knows the caller is PRO does not ask.

`FREE_AI_ENDED` answer of the food doors: 403 `{ error: "Free AI has ended", code: "FREE_AI_ENDED" }`, before any
reservation, unit or model call. The chat, media and door bodies are made by pure functions in
`_shared/ai_ended.ts`, which the handlers call and the tests run.

## Doors

| Door | Where | Answer |
|---|---|---|
| `ai-proxy` chat | after the dedup / keyed replay branches, before `chatReservation`; only when `!isProUser` | always 200, the shape of `helpInstead`: `reply` = the emergency or crisis help when the message needs it, then `AI_ENDED_LINE`; `model_used: "gated"`, `refunded: true`, `had_hard_failure: true`, `code: "FREE_AI_ENDED"`. The app of today shows it, does not count it and never replays it to the model, with no change |
| `ai-proxy` `food_text_analysis` | after the request-id replay, before the 60 s pending dedup | 403 |
| `ai-proxy` `scan_meal`, `cart_auditor` | after the image checks and the replay, before `insertVision` | 403 |
| `ai-proxy` `prediction` | first; no app sends it, but any signed-in user can | 403 |
| `ai-media-proxy` | after the `subscriptionError` answer and before the first `checkFreeImageQuota`, so before any quota read and the Storage fetch; image or video; only when `!isPro` | the function's own shape: 200, `gated: true`, `gate_reason` and `code` `"FREE_AI_ENDED"`, `refunded: true`, `had_hard_failure: true`, `reply: withHelp(message, COACH_REPLIES.freeAiEnded)`. No row is written here: the app pushes its own row of the turn (`in_app_orphan`) and a restore brings it back as a photo turn; the comment "never itself pushed" in `sync_coach.dart` is corrected. An app of today still shows the save-photo question under it, as for the other refusals |
| `assess-body-composition` | `!isPro && use_free === true`: asked before the date of birth is read; ended = `use_free` counts as not sent | its existing 403 `pro_required`, which the app shows as the PRO offer |
| `weekly-report` | asked only when `!hasPro` and the free report is unused; ended = `isFirstReport` is false | its existing 403 `NOT_PRO` |
| `daily-snapshot` extraction | in `extractCoachingNotes`, after the read found new messages, before `consume_quota`; through an injectable reader beside `geminiChatFn`. It runs per snapshot push, so a PRO push with new messages costs one read more | skipped, watermark unmoved. Messages older than 48 hours are then never read for facts, as for anybody who is offline that long |
| `rolling-context` | the per-user callback goes through a new exported `archiveUnlessEnded(...)` | the existing state `skipped` (a new state would count as trouble and as an error), plus one `console.log` with the count of ended users; nothing is deleted, so the turns are summed up if they go PRO |

The last two write no answer to a person. `progress-review` calls no model and is not touched.

`help` in chat is computed before the dedup branches already, so emergency and crisis text survives.
`AI_ENDED_LINE`: "The AI coach is part of PRO now. Your logs, workouts and history stay free."
`COACH_REPLIES.freeAiEnded` has the same words and its Dart mirror (`coach_replies_test`).

An answer already paid for is still replayed in `ai-proxy`: the check sits after every replay branch. The
one exception is `assess-body-composition`: an estimate whose answer was lost on the way in the last
minutes before the end is not given again.

If the switch is turned off again in an emergency, a phone that was refused the weekly report keeps
hiding its free one (`first_report_generated`). Accepted.

## Tests

- `ai_access_test.ts`: `freeAiEnded` true only for "ended".
- `ai_ended_test.ts`: the chat answer with and without help (all fields), the plain 403.
- `ai-media-proxy/index_test.ts` drives `handleRequest`: ended = no quota read, no Storage fetch, no model
  call, no insert, the emergency line kept; open, unknown and PRO go on as before.
- Pure `useFreeAfterEnd(useFree, ended)` for `assess-body-composition`, fed into `refusalBeforeScan`; pure
  `weeklyReportDenied(hasPro, isFirstReport, ended)`.
- `extractCoachingNotes` with an injected reader (ended: no quota, no model, watermark kept; unknown: goes
  on). Its default is the real reader; the fake client of the existing tests answers every rpc with 1, so it
  gets an answer of its own (null) for `free_ai_ends_at`.
- `archiveUnlessEnded`: ended = `skipped` and nothing archived; unknown = archived.
- Dart sync test: a refused photo turn without a server row is pushed once and restores as a photo turn.
- `ai-proxy`, `assess-body-composition` and `weekly-report` have no handler a test can call: order pins
  (source), each broken once: the literal `await freeAiEnded(` (a missing await is a Promise, always true, and would refuse everybody),
  after the replay, before the reservation; a PRO caller never asks. `presence_only` in the registry. The live proof comes after the deploy with one test account whose `ends_at` is in the past and
  the switch on for the minutes of the test: each door once, then PRO once.
- Each guard broken once.
- `deno check --node-modules-dir=none` on the six functions and the whole Deno test tree.

## Coach's words

The coach manual changes with this deploy (`freeTier`, 2026-12-30-free-ai-screens.md, unit E); the switch follows in
the same sitting.
`coach-one-rule.md`: `ai-proxy`, `ai-media-proxy` rows for the end date (`own:`, the database computes).

## Order

The C1 migration is live and checked. Code review, founder's go; `git diff --name-only HEAD...origin/main -- supabase/functions` is empty (else merge
main first); deploy the six functions (switch off); smoke test, a free account with the switch off included (same answers as
before); merge, which builds the web app; then the switch. It waits for the
app build with unit D: an older one shows the food 403 as a general error.
