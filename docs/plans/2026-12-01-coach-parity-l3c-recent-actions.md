# Coach/app one rule, Landing 3c: the coach is told what its plan changes did (OI-536 remainder, OI-538)

Status: v5.2 (2026-12-01), CONVERGED. Rounds 5 and 6 found no P0 (one P1 each); their folds are edited in place (no override sections) and
mapped in section 9. Before that, v5 was a clean rewrite after four review rounds. Every finding is folded in; section 9 maps each one.
v4 is archived (`plan_v4_archive.md`). Under §4.12.1, rounds 3 and 4 kept finding issues in the layered overrides, so v5
narrows the mechanism. It records ONLY the six plan-changing coach tools. That removes the `origin` field, the
routine-type eviction question and the app-made intent residue.

- Execution mode: inline, one worktree `coach-parity-l3c`, based on `main` after 3a and 3b merge. Every line number is
  re-read on that base before the first edit.
- Tier: L (Edge Function prompt text plus the ai-proxy and ai-media-proxy deploys). Blast radius: account.

## 1. The defect (measured at main cb0084f9)

After the user taps APPLY on a coach plan-change card, the model never learns what happened.

- **Writers.** `ToolDispatcher._settle` (`lib/features/ai_coach/services/tool_dispatcher.dart` ~2112) and `_gap` (~2049)
  put `not_applied` `{date, reason, to?}` in the success data. `PendingToolIntentsNotifier.confirm`
  (`providers/pending_tool_intents_provider.dart` 66-104) turns it into `outcomeLabel` / `outcomeNote` in provider STATE
  only. `build()` returns `const []`, so a restart loses it.
- **Hive.** The only Hive writes are timestamps: `intent_<id>_dispatched_at` (`_stampDispatched` ~579) and
  `_dismissed_at`.
- **Readers.** None of them carry the result:
  - `buildAiContext` is rebuilt on every send (`ai_coach_provider.dart` 734 / 1078 / 1174) and has no such key.
  - `recentHistoryExchanges` replays the pre-APPLY "Queued. Tap APPLY" reply.
  - `_shared/tool-loop.ts` answers a write tool with `queued_for_user_confirmation`.
- **Prompt.** `WRITE_CLAIM_RULE` / `MEDIA_WRITE_CLAIM_RULE` (`_shared/write_claim_prompt.ts` ~170-190) end: say it is
  done only when the snapshot shows it, else "Not in my data yet". So after a partial apply the coach cannot name the days
  left out or why, and after a failed or declined card it can only guess.

Bug history: before the build, grep `docs/diagnoses/INDEX.md` for `not_applied`, `outcomeNote`, `write_claim`, `intent_`.
Neighbours: b3d5f8, 7c2e91, 90a784. The diagnose states recurrence or not.

## 2. Design: one small record of plan-change outcomes, sent in the chat snapshot

Considered and not chosen:
- Rewriting the history row: it changes a synced row's meaning, is capped at 2000 chars and is hidden by Clear.
- A new request field: it adds a server input and cap for data the snapshot already carries.

### 2.1 Scope: which intents

Only intents whose `type` is in `kToolDoneListKey` (`tool_outcome.dart` ~98) are recorded:

| Coach tool | Intent `type` |
|---|---|
| rescheduleWeek | `reschedule_week` |
| modifyWorkoutForInjury | `modify_workout_for_injury` |
| generateHotelWorkout | `generate_hotel_workout` |
| regeneratePlanBlock | `regenerate_plan_block` |
| switchGoal | `switch_goal` |
| scheduleTemplate | `schedule_template` |

These are the exact six types; the build reads them from the map, never retypes them. They are the LIST-APPLYING tools.
Two other plan-changing tools, `swap_workout_days` and `shorten_workout`, have no done-list shape and are not recorded:
a failed or declined card of theirs stays "Not in my data yet". That residue is stated in section 5; adding them is not
this landing. They come only from the server
(`ToolIntent.fromJson`); the app makes only `swap_exercise` and `log_set` intents itself. Every other type (set, meal,
swap, template creation, completion tile) records nothing, and the existing "Not in my data yet" rule still covers it.
Auto-run intents never reach `confirm` or `reject`.

### 2.2 Result: one table, six values

A pure `coachActionResultOf(String type, Object? data, {bool failed, bool declined})` in `coach_action_log.dart`, built
on `toolOutcomeOf`. It agrees with `partialPillLabel` and the confirm card.

| Condition | `result` | Words carried (from the app's own functions) |
|---|---|---|
| success, `applied > 0`, no gaps | `applied` | `shown` |
| success, `applied == 0`, no gaps, and OTHER state written: `switch_goal` (the goal write, `changedOtherState: true` ~1667), or an injury result carrying `profile_injury_added` | `applied` | `shown` (for example `No workouts changed · Knee added to your injuries`) |
| success, `applied == 0`, no gaps, nothing else written | `nothing_changed` | none |
| success, `applied > 0`, gaps | `applied_in_part` | `shown`; `not_applied`: `notAppliedList(gaps)` |
| success, `applied == 0`, gaps | `changed_not_finished` | `shown`; `not_applied`: `notAppliedList(gaps)` |
| dispatch returned failure | `failed` | `error`: the user-facing `errorMessage`, cut to 120 runes |
| user dismissed or cancelled the card | `declined` | none |

**Why `nothing_changed` exists (rounds 5 and 6).** `_settle` (`tool_dispatcher.dart` 2122-2123) returns SUCCESS with an
empty done list whenever there are no gaps. It fails only on an empty done list WITH gaps and no other change (2133).
So an empty, gap-free success is possible:
- an empty cached plan;
- every move a `keep`.

For `switch_goal` and an injury that added a profile token, something did change, so that success is `applied`. For the
other four types nothing changed.

**The same false claim on the screen.** For those four types the card's executed line today would read "Week
reshuffled" / "Template scheduled" / "Plan regenerated" over an apply that changed nothing (`executedMessageFor`). That
is the same defect class as OI-536 (reporting more than was done). The build MEASURES whether each of the four previews
can produce such an apply:
- read each planner's empty-plan guard, then run its handler on an empty / all-`keep` cached plan;
- `schedule_template` already answers an empty plan with `nothingToScheduleText` (2b).

The measurement decides:
- A REACHABLE empty success also changes the card: `executedMessageFor` returns `No changes were made` (one
  `kNothingChangedText` in `tool_outcome.dart`), the record says `nothing_changed`, and a test covers both.
- An unreachable one keeps `nothing_changed` as a guard. The diagnose records the measurement either way.

**`shown`** is the card's executed line, `executedMessageFor(intent, result.data)`, so the coach and the card cannot
differ.
- **Where it lives.** The function and its private `_executedMessage` move from `widgets/tool_confirm_card.dart`
  (~489, ~503) to a new `services/executed_message.dart`. They depend on `ToolIntent`, `InjuryVocab` and
  `ShortenDayResult` (`core/services/swap_service.dart`); a service may import those. They do NOT go into
  `tool_outcome.dart`, which stays import-light.
- **Callers keep compiling.** The card keeps `export 'package:…/services/executed_message.dart' show executedMessageFor;`,
  so its own use (~216), the sheet (`tool_confirm_sheet.dart:9`, `:91`) and the four test imports keep compiling with no
  edit:
  - `test/ai_coach/tool_outcome_test.dart:10`
  - `test/contracts/cardio_finisher_shown_pure_test.dart:16`
  - `test/contracts/coach_apply_write_result_behavioral_test.dart:44`
  - `test/contracts/goal_target_weight_two_doors_behavioral_test.dart:30`
- **Docs that name it.** The `docs/sot_registry.yaml` reader row (~21392) and the l2a plan's citation are repointed to
  the new file. `nlog_food_name_reader_guard_test.dart:74`'s count of `food_name` in the card file is unchanged by the
  move (re-run it).
- **Agreement test.** It compares `shown` with the card's rendered line for an injury with no swaps and a goal switch.

Every entry also carries:
- `summary`: the card's `previewSummary`, cut to 80 runes. It is model-authored text, shown inside the snapshot block the
  prompt already treats as data.
- `id`: the intent id.
- `at`: a UTC instant.

### 2.3 Store: `CoachActionLog` (new, `lib/features/ai_coach/services/coach_action_log.dart`)

- **Key and shape.** `coachBox['recent_coach_actions']` holds a JSON `String`, `{"v":1,"entries":[...]}`.
  - The value is a String, so every `is! Map` loop over coachBox values skips it, prefixed or not
    (`ai_coach_provider.dart:195`, `coach_interaction_repository.dart:312/412/476`, `sync_coach.dart:366/379`,
    `coach_memory_service.dart:85`, `ai_snapshot_builder.dart:118`).
  - The key has no `coach_` prefix.
- **Entries.** Newest first, at most 3. A new entry with the same `id` REPLACES the older one, so a retry after a failure
  leaves one entry, and a dismiss after a failure leaves `declined`. The serialized list is at most 1,200 chars: oldest
  entries are dropped until it fits.
- **Clock.** One injectable `now` (default `DateTime.now`) drives `at` on write, the 24 h filter on read and write,
  `minutes_ago` on read (clamped at 0), and the comparison with `CoachChatClear.clearedAt()`. That value is itself a
  `DateTime.now` instant read from `userBox`; tests seed it there. `nowWall()` is not used anywhere in this feature.
- **Owner.** The caller captures `HiveUserSession.currentOwnerFullId` BEFORE dispatch and passes it as `expectedOwner`.
  At record time:
  - no open session (`currentOwnerFullId == null`): a silent no-op, no telemetry;
  - a different owner: refused, with telemetry `coach_action_log_owner_changed`;
  - otherwise: an awaited write through `HiveService.instance.coachBoxGuarded.put`, fetched at that moment, never a
    cached box.

  This follows `_maybeCompleteScheduledDay(expectedOwner:)` in the dispatcher. A Hive error is caught and sent to
  telemetry; the method never throws.
- **Read.** `entriesForSnapshot()` drops entries older than 24 h and entries at or before the Clear instant, then returns
  `{result, summary, shown?, at_ist, minutes_ago, not_applied?, error?}` per entry.
  - `at_ist` comes from a new `istDateTimeStr(DateTime)` (`'YYYY-MM-DD HH:mm'`), placed beside `istDateStr` in
    `lib/core/utils/ist_date.dart` and built the same way (never a hand-added 5.5 h), with its own unit test.
  - The 1,200-char cap bounds the STORED list. The sent form adds about 60-90 chars per entry (roughly 1,400 at most).
    Test s measures the sent size.

### 2.4 Writers

**`confirm`, for a list type.**
1. Capture the intent (the local `intent`, never re-read from state) and the owner BEFORE `execute`.
2. Read the replay marker BEFORE `execute`, through the one key formula `dispatchedMarkerKey(id)`. That formula replaces
   the literal at `tool_dispatcher.dart:132`, `:580` and `screens/ai_coach/screen.dart:97`, `:113`. It lives where the
   file-size check allows: in `coach_action_log.dart` if `tool_dispatcher.dart` is at a ceiling.
3. If the marker was present (a replay returns the bare `success()` at `:138`), record nothing.
4. After the existing state write, await the record. A failed dispatch writes no marker, so a retry records.

**`reject`, for a list type.**
- It stays `void` and synchronous: find the intent, read its status, and update state as today.
- `declined` is recorded only when the intent was found AND its status was `pending` or `failed`.
- The record is an `unawaited` helper with its own catch, holding the owner captured at that moment.
- The existing synchronous tests stay unchanged.

**Residue, stated.** Nothing is recorded for:
- an intent that expires unanswered;
- an app killed while `executing`;
- an app killed between the dispatched stamp and the record: a retry then takes the replay path and also records
  nothing;
- `confirm`'s own early returns ("Already handled", expired).

The dispatcher's own expiry failure ("over an hour old", `tool_dispatcher.dart` ~122) is almost unreachable, because
`confirm`'s `isActionable` guard filters expiry first. If it fires, it is recorded as `failed`, which is true.

In those cases the coach says "Not in my data yet", which is true.

### 2.5 Reader and push

- `buildAiContext` adds `'recent_actions': ?entries`, null-aware: absent when empty. This follows the `hold` /
  `plan_status` precedent, so a user with nothing recorded gets a byte-identical snapshot.
- The key is added to the `keep` set in `trimSnapshotToBudget` (`ai_snapshot_builder.dart` ~363). The 1,200-char cap
  keeps that safe under the 8,500 budget and the server's 10,000 (`_shared/ai_proxy_input_limits.ts:29`).
  `_compactContext` (`ai_service.dart` ~221) never drops it, because its drop lists are fixed key names that do not
  include it. Test s asserts the key is still present in that output.
- **No client kill switch, stated (§4.6).** The change is additive. A user with nothing recorded gets a byte-identical
  snapshot (key absent), and the only consumer, the prompt addendum, has its own server switch,
  `DISABLE_COACH_RECENT_ACTIONS_RULE`. That switch silences the GUIDANCE, not the key: the key is still sent, and the model
  sees it as plain data inside the snapshot block the prompt already fences as untrusted (`ai-proxy/index.ts`
  ~1132-1157). That is harmless, so no client release is needed.
- **Registration follows the null-aware precedent.** `hold` and `plan_status` are not in `docs/snapshot_contract.yaml` or
  in `_snapshotContractKeyManifest`, so `recent_actions` is not added there either. Its meaning is documented in the SoT
  registry, the nested CLAUDE.md and the addendum (section 4).
- `compileDailySnapshot` removes `recent_actions` from the PUSH payload, beside `fitness_summary`
  (`sync_service.dart:1264`). The record is this device's chat aid, and no server job reads it.

### 2.6 Server (prompt text only; existing rules byte-identical)

- **Switch.** `isCoachRecentActionsRuleDisabled(get)` sits beside `isCoachMealItemsRuleDisabled`
  (`write_claim_prompt.ts:33`) and reads `DISABLE_COACH_RECENT_ACTIONS_RULE === "true"`, once per request in each proxy.
- **Shape check.** `hasRecentActions(snapshot: unknown)` is pure. It returns true only for an object whose
  `recent_actions` is an array of length at least 1. A string, an array, null or a non-array value gives false.
- **When the addendum is emitted.** `recentActionsAddendum(ruleOn, switchOff, present)` returns "" unless the write-claim
  rule is on AND this switch is off AND `present`. An old client or an empty list therefore gets a byte-identical prompt.
- **Addendum text** (no word "tool", the same check as the media suffix). For an action listed in `recent_actions`:
  1. Say what its `result` says, using the six meanings, and its `shown` line when present.
  2. When days were left out, name them with their reason (from `not_applied`).
  3. When it failed, give its `error`.
  4. When it was declined, say it was not applied.
  5. Never claim more than the entry says.
  6. The entry overrides the last line of the write-claim rule and supersedes an earlier "Queued, tap APPLY" turn.
  7. An action not listed may still have happened: only plan changes from the last 24 h are listed. So for an unlisted
     action the existing "Not in my data yet" line applies.
- **Placement.**
  - ai-proxy: after `completionTileWriteClaimAddendum` (`index.ts` ~1210-1214). Log `recent_actions_rule=<bool>` beside
    `write_claim_rule=` (~1217).
  - ai-media-proxy: appended to the suffix built at ~756, before the snapshot at ~758.
- **Detector noise.** `write_claim_detector.ts` (log-only) will count a correct "applied" or "moved" as a claim. The
  diagnose records this as expected measurement noise; the detector is not changed.
- **Not changed.** The `antiFabricationRule` key list is read and left alone, because it is a list of evidence keys, not
  a registry.
- **Switch registered** where its sibling `DISABLE_COACH_MEAL_ITEMS_RULE` is: `supabase/functions/CLAUDE.md`,
  `docs/naming_conventions.md`, `docs/sot_registry.yaml`.
- **Deploys.** ai-proxy and ai-media-proxy, by the host-shell emit/deploy flow with `../_shared/` imports. For each: a
  rollback payload built first, `verify_jwt` stated, a boot check after. This runs after the client merges, under the
  founder's standing go for this initiative (time recorded).

## 3. Tests (each new protection mutated once, rule 21)

### 3.1 `test/contracts/coach_recent_actions_writer_to_reader_test.dart`

Behavioral: real Hive through `HiveUserSession`, the real notifier, REAL handlers (as in the 2a / 2b tests), and no
dispatcher fake.

| # | Case | Expected |
|---|---|---|
| a | `schedule_template` on a free day and a completed day | `applied_in_part`; the completed day named in `recent_actions` in the pill's words |
| b | all applied | `applied` |
| c | `changed_not_finished` shape | that result |
| d | an injury with no swaps but a profile token, and a goal switch with no rebuilt days | `applied`, with `shown` equal to the card's executed line (agreement test) |
| d2 | a failed `swap_workout_days`; `confirm`'s early return ("Already handled", expired) | nothing recorded |
| d3 | an empty, gap-free success of reschedule, schedule_template and hotel (empty / all-`keep` cached plan) | `nothing_changed`; the card's line per the build-time measurement in 2.2 |
| e | a failed dispatch (template missing) | `failed` with the error |
| f | reject a pending card | `declined` |
| g | reject an executed card | nothing |
| h | a replay of a stamped intent | nothing new |
| i | a retry after a failure | one `applied` entry for that id |
| j | a non-list type (`log_set`) applied, failed or declined | nothing |
| k | 4 entries | 3 kept, list at most 1,200 chars |
| l | 24 h window and Clear instant (Clear seeded in `userBox`), on the injected clock | old and cleared entries dropped |
| m | close and reopen the user session | record read back |
| n | owner switch between `execute` and the record (the top-level `debugAuthUidResolverForTests` in `guarded_box.dart` ~227, as `setUpHiveForTests` sets it, plus a real Hive session switch) | nothing written to either account |
| o | no session open | silent |
| p | every coachBox value loop listed in 2.3 | ignores the key |
| q | `compileDailySnapshot` output | no `recent_actions` |
| r | a snapshot with nothing recorded | byte-identical to today's (key absent) |
| s | fixture over budget only because of a large non-`keep` field | `recent_actions` intact after the trim at 8,500 and at 9,500, and present in the final `_compactContext` output under 10,000 |

### 3.2 Deno, `write_claim_prompt_test.ts` (plus an assembly pin per proxy)

- the addendum is "" for each of: write-claim off; switch on; `present` false;
- `hasRecentActions` cases: string, array, null, non-array `recent_actions`, empty, non-empty;
- the existing rules are unchanged (count == 1 asserts and goldens green);
- no word "tool";
- both proxies append it at the stated place.

### 3.3 Mutants (each must redden a test)

- record on replay;
- replay check moved after `execute`;
- partial collapsed into `applied`;
- `changed_not_finished` collapsed into `failed`;
- an injury-with-no-swaps success given no `shown` line;
- `istDateTimeStr` without the IST shift;
- record a non-list type;
- `reject` without the status check;
- no 24 h filter;
- no Clear filter;
- owner compare skipped;
- write through `coachBox.put`;
- emit `[]` when empty;
- key not in `keep`;
- push not stripped;
- addendum ignores the switch;
- `hasRecentActions` true for an empty list;
- media proxy without the addendum.

## 4. Registration and docs

- **Snapshot contract and manifest: no entry.** This follows the null-aware `hold` / `plan_status` precedent (2.5).
  Before deciding that finally, run on the real tree:
  - `scripts/check_snapshot_contract.dart`;
  - `snapshot_contract_consolidated_test`, `ai_snapshot_builder_only_test`, `closeout_snapshot_keys_test` and
    `snapshot_keys_test`.

  If any of them demands an optional key, register it shaped like `recent_meal_deletes`, with self-consistent counts.
- **SoT registry concept `coach_recent_actions`.**
  - Writer: `CoachActionLog.record`, called by `confirm` / `reject`.
  - Readers: `buildAiContext`, and the addendum in both proxies.
  - `behavioral_test_path`: test 3.1.
- **Nested CLAUDE.md.** A row in `lib/features/ai_coach/CLAUDE.md`, plus the switch in `supabase/functions/CLAUDE.md`.
- **`docs/naming_conventions.md`.** `recent_coach_actions`, `recent_actions`, `CoachActionLog`,
  `DISABLE_COACH_RECENT_ACTIONS_RULE`.
- **Remaining docs.** The diagnose doc, the closure ledger, the plan-review record (rounds 1-5), an OI-536 progress note,
  and the deploy payload archives.

## 5. Out of scope, stated

- Another device's coach does not see this record (it is not pushed); that device's snapshot shows the plan as it is.
- Routine cards (set, meal, swap, template creation) are not recorded.
- `swap_workout_days` and `shorten_workout` change the plan but have no done-list shape. Their cards are not recorded
  (2.1).

## 6. Device checks (founder list at close-out)

1. Schedule a template on a completed day plus a free day, then ask "did that work?". The coach names the day left out
   and why.
2. Dismiss a reschedule card, then ask. The coach says it was not applied.
3. Clear the conversation, then ask. The coach does not mention it.

## 9. Review folds (rounds 1-4)

**Round 1**

| Finding | Fold |
|---|---|
| P0 push | 2.5 |
| P0 keep set / size | 2.3, 2.5, test s |
| P1 eviction | 2.1, list types only |
| P1 replay | 2.4 |
| P1 prompt | 2.6 |
| P1 registration | 4 |
| P1 seam | 3.1, real handlers |
| P2 restart / user switch | m, n |
| P2 Clear | l |
| P2 clock | 2.3 |
| P2 prefix | 2.3, p |
| P2 writer location | 2.3 |
| P2 terminal paths | 2.4 |
| P2 words | 2.2 |

**Round 2**

| Finding | Fold |
|---|---|
| P1 shapes | 2.2 |
| P1 trim test | s |
| P1 conditional addendum | 2.6 |
| P1 reject / retry | 2.4, i |
| P2 awaited put | 2.3 |
| P2 String value | 2.3 |
| P2 clock / IST | 2.3 |
| P2 marker sites | 2.4 |
| P2 detector | 2.6 |
| P2 size / writer_line | 2.4, 4 |

**Round 3**

| Finding | Fold |
|---|---|
| P1 owner accessor | 2.3 |
| P1 own switch | 2.6 |
| P2 one clock | 2.3 |
| P2 test (g) | s |
| P2 app-made intents | 2.1, list types only (both are non-list) |
| P2 reject sync | 2.4 |
| nit omit-empty | 2.5 |

**Round 4**

| Finding | Fold |
|---|---|
| P1 origin lost in `copyWith` | `origin` removed; list types are server-only |
| P1 owner after a completed switch | captured `expectedOwner`, n |
| P1 vocabulary | one six-value table, 2.2 |
| P1 reject / no-session predicate | 2.3, 2.4, o |
| P2 switch registry | 2.6 |
| P2 snapshot shape | `hasRecentActions` |
| P2 Clear seeding | 2.3, l |
| nit mutant list | 3.3 |

**Round 5** (verdict "close to converged", no P0, one P1)

| Finding | Fold |
|---|---|
| P1 `nothing_changed` wrong for `switch_goal` / injury | value removed (`_settle` makes that shape a failure); success is `applied` with `shown`; agreement test d |
| P2 coverage framing | "list-applying"; `swap_workout_days` / `shorten_workout` named in the residue |
| P2 seam name | test n |
| P2 stored vs sent size | 2.3; test s measures the sent size |
| P2 IST time helper | `istDateTimeStr` |
| P2 client kill switch | none, with the reason (2.5) |
| P2 registration | null-aware precedent; no yaml or manifest entry |
| P2 extra tests | d2 |

**Round 6** (narrow delta check; "no further round needed after these folds")

| Finding | Fold |
|---|---|
| P1 `executedMessageFor` move | new `services/executed_message.dart`; the card re-exports it; the sheet, the 4 test imports and the registry row are listed (2.2) |
| P2-a empty, gap-free success | `nothing_changed` restored for four types; the build measures the card's same claim and fixes it if reachable; d3 |
| P2-b two registration rules | section 4 edited in place; the real-tree check runs first |
| P2-c residue | the kill between stamp and record; the dispatcher expiry failure stated |
| P2-d server switch scope | silences the guidance, not the key (2.5) |

## 10. Build-time measurements (2026-12-01, on 3b head 6f65452b)

- **Bug history (§4.1.5).** `docs/diagnoses/INDEX.md` grep (`not_applied`, `outcomeNote`, `write_claim`, `recent_actions`,
  partial): b3d5f8 and 7c2e91 left "the coach is not told the result" to later work (this landing is that work, not a
  recurrence); 90a784 is the write-claim rule the addendum extends.
- **Empty, gap-free success (2.2).** REACHABLE for `reschedule_week` and `generate_hotel_workout`:
  - their previews render "No scheduled workouts in this week - nothing to move." / "No days to plan."
    (`reschedule_week_diff.dart` ~74, `hotel_workout_diff.dart` ~79);
  - the sheet's APPLY is disabled only while executing (`tool_confirm_sheet.dart` ~166);
  - the handler then loops over an empty or all-`keep` list and `_settle` returns success with an empty done list,
    which the card words "Week reshuffled" / its hotel line.

  `schedule_template` answers an empty plan with `nothingToScheduleText` (2b). `regenerate_plan_block`'s empty set is a
  failure, or a success that cleared rows (`cleared`). `switch_goal` always writes the goal.
- **Fix, one rule from the dispatcher's own knowledge.** `_settle` adds `nothing_changed: true` to the success data ONLY
  when the done list is empty, no other state changed and nothing was left out. Every other result keeps today's exact
  data. The injury handler passes `changedOtherState: added != null`; no behaviour changes, because the all-failed case
  with a token returns before `_settle`. The flag drives two places:
  - `executedMessageFor` says `kNothingChangedText` ("No changes were made"); the injury's "No workouts changed" still
    wins for an injury.
  - `coachActionResultOf` records `nothing_changed`.
- **Addendum target sentence (2.6 item 6), corrected at build.** The write-claim rules' LAST line is "Say something
  is logged only when the snapshot ... shows it"; the sentence an entry must override is the one before it ("Not in
  my data yet. ..."). The new Deno test failed on the plan's wording on its first run; the addendum now names that
  sentence, and the test pins it once in both rules.
- **Mutations.** 30 client and 10 server mutants (diagnose `a7e3c9`): all red except two equivalents, `coachBox` vs
  `coachBoxGuarded` (the former is the latter's `rawBox`) and the array clause of `hasRecentActions` (removed).
