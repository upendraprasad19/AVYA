---
adr_id: 0023
title: The pause feature and Travel Mode are removed; streak freezes are the only protection for a missed day
status: accepted
date: 2026-11-30
deciders: Upendra
---

# ADR-0023: The pause feature and Travel Mode are removed; streak freezes are the only protection for a missed day

Amends ADR-0012 (its list of five plan-edit tools: `pausePlan` is gone, four remain) and supersedes the
"Paused days × streak" rule of the 2026-09-18 spec
(`docs/superpowers/specs/2026-09-18-ai-coach-ux-tool-integrity-design.md`, C1 and C3). Recorded on the board as
OI-538, rulings (a), (b) and (d). Plan: `docs/plans/2026-11-30-coach-parity-l1-removals.md`.

## Context

- The AI coach had a tool, `pausePlan`, that set `status: 'paused'` on up to 30 future workout days
  (`WorkoutScheduleWriteService.pauseRange`). The 2026-09-18 rule made a paused day INVISIBLE to the streak walk and
  to the rank completion rate: it never broke a streak, never spent a freeze, never counted as a scheduled day.
- That rule had no limit on how often a pause could be taken. A user could ask the coach to pause, skip training,
  and keep both the streak and the rank completion rate. The app already has a bounded protection for a missed day:
  streak freezes, which are earned and spent one per missed day.
- The app never offered pause outside the coach. Nothing in Train, Home or Profile could set or lift it, so the app
  and the coach did not behave the same, which the founder's standing rule forbids (a coach action must follow the
  app's own rule).
- Travel Mode (`SwapService.activateTravelMode`, `status: 'travel'`, the `travel_start` / `travel_end` keys) was a
  second way to get the same exemption: a travel day was skipped by the streak walk. No screen and no coach tool
  called `activateTravelMode`; it had no caller outside tests.
- `WorkoutScheduleWriteService.copyWeek` and `CurrentPlanNotifier.copyWeek` had no caller either. The free feature
  list still advertised "copy week to week"; what a free user really has after week 4 is the hold week.
- Measured on the live database on 2026-11-30: `scheduled_workouts` holds only `completed` (58), `planned` (961) and
  `rest` (531). There is no `paused`, `travel`, `moved` or `dropped` row for any account, and the app is not in a
  store yet (every account is a test account).

## Decision

1. **Pause is removed everywhere:** the `pausePlan` tool and its registration, the `pause_plan` dispatcher case,
   `PausePlanPlanner`, the diff preview, the `/PAUSE` row of the coach's tools sheet, `pauseRange`,
   `PausePlanException`, and every reader arm for the `paused` status.
2. **Travel Mode is removed:** `activateTravelMode`, `isTravelDay`, the two stored keys' readers and writers, the
   `travel` arm of the streak walk, the Home week strip's travel state, the day-swap `travel` refusal, the snapshot's
   travel exclusion. The coach's hotel workout tool (`generateHotelWorkout`) stays: it writes ordinary planned days.
3. **Copy week is removed** (`copyWeek` on the write service, the facade and the notifier). The free feature list
   says hold week.
4. **Streak freezes are the only protection for a missed day.** The only rows invisible to the streak walk, the
   rank completion rate and `lapseFacts` are the terminal `moved` / `dropped` rows that a confirmed `rescheduleWeek`
   leaves. `invisibleScheduleStatuses` and `terminalScheduleStatuses` are both exactly `{moved, dropped}`; the server
   twin (`_shared/rank_engine.ts`, `_shared/workout_statuses.ts`) matches. (Note, OI-538 Landing 4e-ii-b, 2026-12-04: `_shared/workout_statuses.ts` is deleted; the coach's adherence now
   uses the app's `classifyScheduleDay` port in `_shared/adherence.ts`, which reads `moved` / `dropped` the same way.)
5. **A leftover row is an unknown status, not a special case.** No migration rewrites old rows (there are none on
   the server). A local row that still says `paused` or `travel` is read by each reader as any status it does not
   know: a due, not-done day for the streak and the rank rate; a pending day on Train; on the Home week strip a
   past one shows as missed (as the streak counts it) and a current or future one shows no mark, and the weekly
   planned counter does not count it; not movable by day swap (`noRow` today or later, `past` behind today, never
   rescuable); not offered by the coach's log and swap sheets. Marking it complete works as for any planned day.
6. **A card from an older server is refused in plain words.** The dispatcher's default arm answers "That action is
   not available any more." and logs `tool_dispatch_unknown_type` with the type. This covers the minutes between a
   client release and the server deploy, and any replayed intent.
7. **No kill switch.** The change deletes code paths and has no data migration; rollback is a revert of the commit
   and a redeploy of the previous Edge Function payloads.

## Alternatives considered

- **Keep pause, cap it** (for example 7 days per 90). Rejected by the founder: it is a second freeze system with its
  own counter, and the app would still need a pause surface of its own to match the coach.
- **Keep the `paused` status readable and stop writing it.** Rejected: every reader would keep an arm for a value
  nothing can produce, and the streak exemption would remain reachable through any stale row.
- **Heal leftover rows to `planned` with a one-time migrator.** Rejected as unneeded: zero rows on the server, and an
  unknown status already behaves as a due day at every reader that matters.

## Consequences

- A user who cannot train uses a streak freeze, or moves the day (`swapWorkoutDays`, the Train day swap), or reshapes
  the week (`rescheduleWeek`). Asking the coach to pause now gets an honest answer that there is no pause.
- The coach has 21 tools (FREE 10 / PRO 11); a client that declares no capability sees 19.
- `write_claim_prompt.ts` / `write_claim_detector.ts` keep "paused" in the list of things the coach must never claim
  to have done; that list is about wording, not about a feature.
- `user_config_migrator.dart` still lists `travel_start` / `travel_end` so a key an older build left moves with the
  rest of the user's config; nothing reads them.
- Historical records (the 2026-07 and 2026-09 diagnose docs, audit ledgers and plans) keep their references to the
  deleted files; they describe the code as it was.

## Status

Accepted 2026-11-30 (founder rulings in chat, recorded under OI-538). Landed with the first landing of the
coach/app one-rule initiative.

## See also

- `docs/architecture/business-rules.md` § Streak: what protects a missed day
- `docs/architecture/functionality-flow.md` `HOME-04A`, `TRAIN-18`
- Tests: `test/contracts/pause_travel_copy_week_removed_test.dart`,
  `test/contracts/streak_terminal_rows_invisible_test.dart`, `test/services/day_swap/day_swap_rules_test.dart`,
  Deno `_shared/rank_engine_terminal_status_test.ts`, `_shared/tools/__tests__/registry_completion_tile_test.ts`
- ADR-0012 (derive-only coach tool surface)
