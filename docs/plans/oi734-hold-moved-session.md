# OI-734: a hold week repeats a session the coach moved

Status: v3 (converged after round 2), 2026-12-24. Branch `oi734-hold-moved-session`. Execution: inline. Tier M (`workout_schedule_write_service.dart`). No switch: it corrects a wrong copy, nothing else changes.

## 1. The fault

Writer: the coach's reschedule (`tool_dispatcher.dart:1035-1090`) copies the session to its new day and leaves the old day as `status: moved` with its `type: workout`, its exercises and `moved_to`. Reader: `holdWeek` (`workout_schedule_write_service.dart`, `_holdWeekLocked`) copies the source week (week 3, or week 4 on every fourth hold) and sets `status` from `type` alone, so the old day comes back as `planned`. The hold has the session twice, one more than the plan's days per week. `_layoutOnChosenDays` counts by `type` too, so the user's chosen days are then not used.

## 2. The change

A source row with `status == 'moved'` is a day its session has left: the session stands on another day of the same week, wherever later moves or a day swap took it. So no look at `moved_to`. (The reschedule only moves inside one Monday to Sunday week, and a source week is such a week.)

1. In the copy, such a row gives a rest row, built new with exactly these keys: `date` (the hold's date), `phase`, `week_character` and `day_of_week` from the source row (`day_of_week` = the offset when a layout is used, as for any copied row), `type: rest`, `workout_name: Rest Day`, `workout_focus: Recovery & mobility`, `exercises: []`, `status: rest`, `completed_at: null`, `is_swapped: false`, `original_date: null`; then the hold stamps as for every row. The same shape as the plan writer's rest day (`workout_schedule_read_service.dart:330-345`).
2. `_layoutOnChosenDays` counts it as a rest day.
3. Cosmetic: a copied session no longer carries the old stamps `moved_to`, `moved_via`, `moved_at`, `rescheduled_via`, `rescheduled_at`, `dropped_via`, `dropped_at`. Nothing reads them on a hold row; a `planned` row that says `dropped_via` misleads whoever looks.

A `dropped` day comes back, as today and as the board says is right. A completed target day is untouched, stamps included.

No other code has the fault (review round 1): the repeat pins and the previous phase's names read through the display path, where a moved row is absent; the server reads only the week number; `holdWeek` is the only raw copier.

## 3. Tests

In `test/contracts/hold_week_mechanic_behavioral_test.dart`, rows by hand in the writers' shape:
- week 3 with a session moved from Tuesday to Saturday: the hold has as many sessions as the plan, Tuesday is a rest row whose keys and values equal a plan-written rest day plus the hold stamps, Saturday holds the session (red before the change);
- the fourth hold (deload week); a chain; a move onto a day that had its own session; the destination swapped with a rest day afterwards; a dropped day comes back; no old stamp in a copied row; a completed target keeps everything;
- with chosen days: the layout is used again.
The moves are made by the real coach reschedule (`ToolDispatcher`, `reschedule_week`) in the same file, each with its own intent id (a used id is skipped without a word).
Broken on purpose, one at a time: the status check, the layout count, the rest row's `day_of_week`, the stamp removal.
Run once besides: the other hold tests, `chosen_training_days_behavioral_test`, `workout_schedule_write_path_behavioral_test`, `hold_telemetry_writer_reader_parity_test` (it reads this file as text).

## 4. Documents

Diagnose document (full template), OI-734 closed, `docs/sot_registry.yaml` line ranges of the service if any moves. No `CLAUDE.md` change: none states the copy rule.

## 5. Review log

**Round 1** (independent seat, 2026-12-24, on v1; it reproduced the fault with the real `holdWeek`): needs-changes; 0 P0, 2 P1, 3 P2, 2 P3. P1: the rest row's keys and the coach harness were not spelled out: done. P2: a destination that is a rest day again (rule 2), the branch for another week had no producer (removed), a chain and an overwrite as tests (added). P3: the stamps are cosmetic (said), no `CLAUDE.md` edit (taken over).

**Round 2** (fresh seat, 2026-12-24, on v2; built the plan in its own copy and ran the real reschedule followed by the real hold): needs-changes; 1 P1, 3 P3. P1: the rest-day exception brought the fault back (move Tuesday to Saturday, then swap Saturday with Sunday: four sessions instead of three); nothing needs the exception, so it is deleted, with the case as a test. That deletion is the only change, and it is the reviewer's own fix. P3: a coach move onto a day that has its own session writes over it (`replace_existing`), so that week and its hold have one session fewer: by the user's own choice, as today. A rest row that still holds a workout type (`isRestHybrid`) is copied as before: outside this fix. `rescued_into` and `arranged_at_ms` are copied as before; nothing reads them on a hold.
