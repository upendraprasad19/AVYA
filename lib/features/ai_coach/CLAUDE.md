---
scope: ai_coach
parent: ../../../CLAUDE.md
created: 2026-05-18
updated: 2026-12-24
status: active
---

# AI Coach — Local Rules

> This file is auto-loaded by Claude Code when working under `lib/features/ai_coach/`.
> Root CLAUDE.md (../../../CLAUDE.md) contains process invariants and a pointer index.

## What lives here

`lib/features/ai_coach/` owns the AI Coach tab: a single server-side agent (`ai-proxy` → Gemini 3.1 Flash Lite) with **tool access** to log raw workouts / meals, do confirmed plan edits, swap exercises, and read the user's activity snapshot. The surface is **derive-only** (ADR-0012): the AI logs raw input only — PRs, completion and calorie targets are *computed* by the app. **21 tools (FREE 11 / PRO 10 by tier)** (`pausePlan` left with the pause feature, 2026-11-30, ADR-0023; `getExerciseHistory` free since OI-538 Landing 4e-iii, founder decision 1); a client that omits `client_capabilities` sees exactly the 19 legacy tools (`allTools` requires the capability string to be present, not merely PRO). See `coach_swap_workout_days` and `coach_completion_tile_request` in `.claude/rules/workouts.md`.

Pieces:

- `screens/ai_coach/screen.dart` — chat UI + photo upload (5 free lifetime reads, then PRO; PRO capped 10/IST-day, OI-153; was 50 until Part B) + suggested-actions sidebar. The coach lives in the app only (OI-466): the overflow menu holds `Clear conversation` and, on a free account, `Upgrade to PRO` (`coachHeaderMenuItems`, pinned by `test/contracts/telegram_surface_removed_test.dart`). The look, the + sheet and what a turn under way blocks: `.claude/rules/chat.md`. `Clear conversation` HIDES the thread (never deletes; `coach_chat_cleared_at` in `.claude/rules/chat.md`), asks first (`confirmClearCoachConversation`) and is disabled while a reply is in flight. There is NO video uploader (`media_picker.dart` is the only `sendWithMedia` call site and always sends `mediaType: 'image'`); the server's PRO video cap (5/IST-day; was 10 until Part B, 2026-10-01; server-side duration validation is OI-276) protects the API surface, not a UI path.
- `widgets/` — chat bubble, ai breakdown card (logs meals from text/photo via tool call), the photo uploader, quick-prompt chips. The mic is in `screens/ai_coach/input_bar.dart`: the public `CoachComposer` (tap to start, **Stop** keeps the words in the field, **Send** stops and sends once through the screen's `_sendMessage`, **X** discards; the words form live in the bar; no hold-to-talk, no slide-to-cancel; the field and the live words wrap to `kDictationFieldMaxLines` (6) lines, newest in view, then scroll, and `onHeightGrew` -> `keepBottomAfterChip` keeps a chat at its bottom as the bar grows, OI-348 Landing 3e `c7e3a2`), built on the one shared `SpeechInputService` (`lib/core/services/CLAUDE.md`). A turn that starts while the mic is on commits the words and leaves the bar. `onListeningChanged(true)` reaches the screen at once; `false` is deferred past the frame in which a Stop commit asks for the keyboard (else the measurement chip shows for one frame), and a hidden tab or a preemption never takes the keyboard (`speechEndWantsFocus`).
- `copy/coach_replies.dart` — the CLIENT MIRROR of `supabase/functions/_shared/coach_replies.ts`. Every server key must have a byte-identical Dart twin and neither file may say "unlimited" (`test/contracts/coach_replies_test.dart` derives the key set from the `.ts` object — a drifted, missing or unmirrored key fails). Nothing on the client reads the new OI-153 keys today; the refusal reaches the user as the server's 200 `reply`, which `sendWithMedia` already renders as a coach bubble.
- `services/tool_dispatcher.dart` — receives the agent's `tool_call` and routes to the canonical WriteService (NEVER calls Hive directly — `coach_derived_completion` SoT). After a coach `logSet` on a scheduled day `_maybeCompleteScheduledDay` derives completion: auto-`markCompleted` ONLY when EVERY planned exercise is now logged (the all-logged backstop, Unit 1 / 280c4d), else it writes a `completion_prompt_<date>` tap-card row (IST today only) — one coach `logSet` no longer completes the whole day. Since 1b (OI-490, `24e630`) the decision is the shared `decideCoachDay` (`lib/features/train/services/coach_day_completion.dart`, fed the RAW row): the backstop, the chat card, the tile and Train's COMPLETE WORKOUT all use it; never a future day; the prompt row's one owner is `CompletionPromptStore`.
- `services/ai_snapshot_builder.dart` — builds the snapshot payload (recent logs + today's targets + plan day + coach memory excerpt). Read-only.
- `repositories/ai_coach_repository.dart` — Hive read for chat history + snapshot inputs; cloud upward sync for `coach_interactions` + `coach_memory.coach_notes`.
- `providers/ai_coach_provider.dart` — chat state, error mapping, dedup ring buffer.

## Rules by topic

The rules of this folder are split: each topic file loads by itself when one of its code files (the `paths:` at its top) is read or edited.
Looking for a concept, or working without that automatic loading: open the file. A NEW code file, or a rule that names one, goes through `test/scripts/rule_topic_files_test.dart`.
A NEW file belongs to no topic yet: read the topic it will belong to BEFORE writing it, its rules for new code included.

| Topic file | Concepts and pitfalls in it |
|---|---|
| `.claude/rules/snapshot.md` | `ai_snapshot_building`; `coach_extraction_locked_fields`; `bodyweight_trend_nudge` (W2.6); `coach_recent_actions` (OI-538 Landing 3c, `a7e3c9`); `diet_preference_vocabulary`, coach side (diet plan Unit 2b, `c9bc6a`); `diet_supplements`, coach side (diet plan Unit 4) |
| `.claude/rules/chat.md` | "The free weeks of AI are over"; The look; Nothing typed or picked is dropped; "A long chat opens above its newest message (`d1b6e9`)"; `coach_interactions`; `coach_chat_cleared_at` (OI-479, `5970aa`); `coach_client_key` (OI-503, `d4a7c9`); `coach_chat_history_replay` (Unit 2); `push_note` (push-lands, `d4b7e9`); `coach_opening` (`docs/plans/coach-speaks-first.md`); `coach_answer_helpful` (`docs/plans/coach-helpful.md`); "Mic stops after 2-3 seconds"; "Chat 3× duplicates after weak network"; "A chat refresh wipes the loading dots while a reply is pending (3e7b41)"; Chat daily limit |
| `.claude/rules/cards.md` | `coach_queued_line_settlement` (OI-654, `5e8b3a`); `coach_card_outcome` (OI-663, `6c3d9e`); "The coach says "Logged" before anything is saved (OI-368/369)"; "A card draws a stored word of an exercise (`pull · full_gym`)"; "A card's button is called something else than the coach's sentence says"; "A card in the chat list takes over the timer of the card that stood above it" (`b7e4d2`) |
| `.claude/rules/workouts.md` | `coach_derived_completion`; `coach_swap_workout_days`; `coach_completion_tile_request` (S3, OI-492); `coach_workout_card_saved_state` (OI-370 B', 5aa251); "The coach schedules a split and one day lands on every date, or creates the same split twice (Landing 2b, `9d4e1b`)"; The coach sends exercise NAMES (no snapshot key carries a library id) and a library name was not found, or `createTemplate` stored the name as `exercise_id` (OI-538 3d-ii, `d7a3e9`); "The coach puts one exercise name in a day twice (OI-358, `e6a4d9`)"; "The injury swap gives an exercise the library marks unsafe for the injury, or leaves one in the plan (OI-403, `b83d17`)"; "The injury swap offers a movement the user's equipment cannot do, or silently drops an exercise (81a2dd)"; `widgets/log_workout_sheet.dart` |
| `.claude/rules/meals.md` | `coach_meal_log` (OI-493 Landing A) |
| `.claude/rules/goals.md` | `coach_switch_goal_writes_targets` (OI-191, diagnose `b5d2e8`); "A goal tool's `z.enum` drifts from the `FitnessGoals` SoT" |
| `.claude/rules/media.md` | `chat_media_signed_url`; `coach_media_consent` (Unit 8, OI-25); "Photo analysis returns 500 with no actionable error" |
| `.claude/rules/measurements.md` | `widgets/measurement_chip_slot.dart` |
| `.claude/rules/suggestions.md` | `coach_captains_log` (AS6a); `coach_open_suggestion` (AS6b-1) |

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| `coach_memory_coach_notes_upward_sync` | `ai_coach_repository.dart` → cloud `coach_memory.coach_notes` (renamed from `coaching_notes`; Hive key preserved) | `ai_snapshot_builder.dart`. APK Test #16.2 / 9th writer/reader drift. |
| `ai_proxy_placeholder_resolution` | `ai-proxy` Edge Function v66 inserts placeholder row BEFORE Gemini call (rate-limit trigger SoT) | dedup logic checks placeholder before issuing a new request. |

## Tool dispatch contract

When the agent emits a `tool_call`, the dispatcher MUST:

1. Validate the tool name against the kept allowlist (`logSet`, `logMealByText`,
   `createCustomExercise`, `createCustomTemplate`, `scheduleTemplate`,
   `swapExercise`, `shortenWorkout`, `generateHotelWorkout`, `swapWorkoutDays`
   (day-swapper + sync-load batch — PRO + capability-gated, see
   `coach_swap_workout_days` in `.claude/rules/workouts.md`), plus the 4 plan-edit
   tools `switchGoal` / `regeneratePlanBlock` / `rescheduleWeek` /
   `modifyWorkoutForInjury`, plus the read tools). A type the dispatcher does not know (a removed tool's card from an
   older server, a replayed intent) is refused with "That action is not available any more." and logged as
   `tool_dispatch_unknown_type` (the pause tool was removed 2026-11-30, ADR-0023). A confirmed `modifyWorkoutForInjury` also adds the body part's
   canonical token to `profile['injuries']` (Unit 3C, d77 / d78, f3c9a6: `InjuryVocab.coachPartToken`, nearest joint for
   quad / calf / chest / upper_back; `ProfileWriteService.patchProfileWith` with the owner captured at handler start, then
   the `injuries` lock with a 4 s timeout; also when every swap failed), so the cardio finisher rule and later plans see
   it; the diff preview says so first (`injury_adds_profile_line`) and the result carries `profile_injury_added`, which `ToolConfirmSheet` (the intent is destructive) announces after the confirm. The 4 derive-violating tools
   (`logPR`, `markWorkoutComplete`, `adjustCaloricTarget`, `prelog`) were
   **removed 2026-05-31** — the dispatcher has no case for them (defense-in-depth
   against a stale/replayed intent). See ADR-0012. `switchGoal` / `regeneratePlanBlock` never
   write past the stored `plan_end` (OI-189, `b9e4d1`): `RegeneratePlanResult.totalWeeks` is the bounded count; an empty regen whose sweep removed rows returns SUCCESS (`count: 0, cleared: N`), and is refused only when the sweep removed nothing. **Failure means nothing changed (Landing 2a, `7c2e91` / `b3d5f8`):** the six list-applying handlers (reschedule, hotel, regenerate, switch goal, schedule template, injury) settle through `ToolDispatcher._settle`. A day counts as done only when its write returned success (`_putCoachRow`, IST-safe date); every offered change not made goes into `not_applied` (`{date, reason, to?}`, codes in `NotAppliedReason`) beside `partial_errors`; anything that changed rows (a day written, a sweep, the goal write, a move that copied a day) is a SUCCESS so `execute`'s refresh / sync / stamp tail runs; the one exception is the injury all-swaps-failed failure. `tool_outcome.dart` is the ONE reader of `not_applied` and the one place its words live: the confirm sheet announces a result with gaps (`announcesResult`), `PendingToolIntentsNotifier.confirm` stores `outcomeLabel` / `outcomeNote` with `executed` in one write, and `IntentTerminalPill` shows `Applied in part: <days>` in amber for `kPartialPillVisibleFor` (30 min; a plain pill goes after 2). A coach preview never says `replaces` / `was:` for a `moved` / `dropped` row (it still writes that day, `d6b9c7`). Tests `test/contracts/coach_apply_write_result_behavioral_test.dart`, `test/ai_coach/tool_outcome_test.dart`, `intent_outcome_surfaces_test.dart`, `pending_intent_outcome_note_test.dart`, `test/contracts/coach_preview_terminal_row_test.dart`.
2. Call the corresponding **canonical WriteService** — never raw Hive,
   never bypass `wrapUserScopedBox`. Bypassing surfaced as APK Test #16.2 / E
   (the now-removed `logPR` path) — the dispatcher is a *router*, not a writer.
3. Fire-and-forget `unawaited(SyncService.instance.syncWorkoutData())` or `syncNutritionData()` after the write.
4. Return a structured `ToolExecutionResult` to the agent so the next assistant turn can
   refer to it.

## Common pitfalls

| Pitfall | How to avoid | Source |
|---|---|---|
| "Restart the app" error copy | Never use. Map server errors to actionable user messages in `ai_coach_provider.dart`: `Message too long` → "shorten it", `Snapshot too large` → "try a shorter question", `Image too large` → "max 5 MB", `502/503/504` → "model temporarily unavailable, try in a minute". | (relocated 2026-05-18 — see docs/diagnoses/INDEX.md, a local build: CLAUDE.md §4.1.5) |
| AI breakdown card "didn't log" but data was saved | Data WAS saved; the bug was UI (no confirmation signal). `AiBreakdownNotifier.saveMeal` returns `Future<WriteResult>`, card shows `Meal saved ✓` snackbar + `HapticFeedback.lightImpact()`, `_saving` guards double-tap. **Every save action that mutates data MUST give the user a confirmation signal.** Canonical patterns: `scan_meal_section.dart`, `log_food_modes/search_mode_body.dart`. | (relocated 2026-05-18 — see docs/diagnoses/INDEX.md, a local build: CLAUDE.md §4.1.5) |
| Tool dispatcher writes to Hive directly | Always route through the canonical WriteService. The dispatcher is a *router*, not a writer. (Founding incident was the now-removed `logPR` path — APK Test #16.2 / E.) | `coach_derived_completion` SoT |
| AI tool asserts a derived value (PR, completion, calorie target) instead of raw input | Derive-only surface (ADR-0012): the AI logs raw sets/reps/weight/meals; PRs derive via the app's PR rule (`prFlagsOf` / `loadAllExercisePRs`), completion derives via `_maybeCompleteScheduledDay → markCompleted`, calorie target stays derived. Never re-add a tool that lets the model assert a computed result — it's a progression-gaming / data-integrity hole. | ADR-0012 + `derive_only_tool_surface_test.dart` |

## Tests pinning the rules here

- Writer/reader contracts: `test/contracts/coach_interactions_writer_to_reader_test.dart`, `coach_replies_test.dart`, `coach_notes_upward_sync_test.dart`, `coaching_notes_writer_to_reader_test.dart`, `ai_snapshot_builder_only_test.dart`, `ai_snapshot_building_writer_to_reader_test.dart`, `ai_proxy_placeholder_resolution_test.dart`, `ai_proxy_day_injection_test.dart`, `conversational_log_handler_uses_write_service_test.dart`, `zero_set_completion_behavioral_test.dart` (OI-361: `submitWorkoutDraft` and `WorkoutLogConfirmCard` share `draftHasLoggableSet`; a no-set chat draft never runs `markCompleted`), `chat_media_signed_url_test.dart`, `ai_media_proxy_*_test.dart` (SSRF allowlist, status classification, telemetry, user scope).
- `test/contracts/derive_only_tool_surface_test.dart` (registry = 21 tools, 5 removed absent, dispatcher has no removed cases, completion-derivation wired; the tile tool's dispatch and `offerTileIfPartial` hold no completion writer; exactly two callers of `_maybeCompleteScheduledDay`).
- `test/contracts/no_legacy_log_set_with_pr_rescan_declaration_test.dart`, `bodyweight_trend_nudge_test.dart`, `coach_media_consent_test.dart`, `coach_media_repository_test.dart` (behavioral / source-grep pins).

## See also

- `supabase/functions/CLAUDE.md` — `ai-proxy` + `ai-media-proxy` deploy + rate-limit triggers.
- `docs/architecture/ai-coach-detail.md` — moved-out history, provenance and full test inventory for this file.
- `docs/architecture/ai.md` — model matrix + tools + triggers + semantic retrieval.
- `lib/features/nutrition/CLAUDE.md` — AI breakdown card lives in nutrition (cross-feature).
