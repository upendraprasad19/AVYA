---
reviewed_at: 2026-12-07T01:03:17+05:30
staged_against: dfbe76cb529d6d9383af7fd8b888fd59777a4f64
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [byte_identical_when_off, writer_reader_drift, guard_without_its_mirror, double_send, secrets_in_tree, unawaited_no_error_sink, blast_radius_mismatch]
findings_count: 5
verdict: accepted
verdict_note: no P0 / P1; one P2 (a test gap the reviewer's own mutation found) and one P3 fixed in the follow-up commit on the same branch, each fix mutated once (red); three P3 are stated behaviour, recorded as readings. The reviewer ran the morning-alert Deno tests (60 green), five Flutter files (green) and both registry gates first, then three mutations of its own (two red, one survivor that became finding 1)
---

# Code Review — dfbe76cb5 (weight photo timeline, slice 4, the Monday reminder; PR 460)

Committed three-dot diff `origin/main...HEAD` of the head whose CI is green (the plan-generator
sweeps ran). A fresh Sonnet reviewer with no context of the build. Nothing is deployed.

## Finding 1 — P2 — guard_without_its_mirror (test gap)
- **file:line:** supabase/functions/morning-alert/index.ts (the dormant Telegram block)
- **claim:** no test pinned the text that block sends. With `push.body` in place of the alert
  the Monday sentence would go to Telegram (a dropped channel) on a folded push; all 60 tests
  stayed green.
- **status:** fixed (test only; the code was right). The bot token is read at module load, so
  a real send cannot be asserted in the handler suite; the new case "the dormant Telegram block
  sends the alert alone, never the push body (source pin)" reads the comment-stripped source:
  the `morning_brief` guard, then the alert read, then ONE call whose text is the exact
  template over the alert, and no `push.body` after the guard. The reviewer's mutation
  re-applied: 1 red of 62.

## Finding 2 — P3 — byte_identical_when_off
- **file:line:** supabase/functions/morning-alert/monday_reminder.ts (`morningPushFor`)
- **claim:** a whitespace-only alert was "no alert" (`trim()`); main's `if (!alertMsg) return`
  sent it. Nil in practice (generate never writes one) but it contradicted "every send is what
  it was" off Monday and with the kill switch.
- **status:** fixed. The trim is gone: any non-empty text is an alert, as on main (new case "a
  whitespace alert is still an alert"; the trim restored: 1 red of 62). One difference stays
  and is now stated in `supabase/functions/CLAUDE.md`: a stored alert that is not text is no
  alert (main would have handed a number or an object to the push sender).

## Finding 3 — P3 — blast_radius (stated)
- **claim:** a dry run's response gains `would_send_folded` / `would_send_reminder_only`
  (0 off Monday) and every deliver run logs `weekly_checkin_reminder=on|off`.
- **status:** no change, intended and in `docs/operations/CRON_REGISTRY.md`; nothing reads a
  dry run's key set.

## Finding 4 — P3 — double_send (reading)
- **claim:** the dedup holds ONE type per user. If a user's morning preference flips between
  two deliver runs that both pick them on the same Monday, the type flips and a second push
  passes. A user is picked in exactly one 15-minute quarter a day (the two crons do not
  overlap), so it needs a re-run of the same quarter; the same-type re-run case exists on main
  for the morning push.
- **status:** no change; recorded as a reading for the founder on the board.

## Finding 5 — P3 — readings
- **claim:** the reminder goes out at the wake-up quarter, not at the Morning Check-in time
  setting (the morning push itself is sent the same way); a failed preference read sends the
  sentence to everyone (the function's existing fail-safe, pinned); a build without the new
  switch cannot turn the sentence off.
- **status:** no change; the last point is why the deploy is ordered after the APK that
  carries the switch (plan 8.5), with the kill switch as the server-side off.

## Lenses with nothing to report
The IST Monday against the cron hours; the dedup type, mark and body off Monday and with the
kill switch; every reader of `coach_memory.last_proactive_type` (a sanitised prompt line, a
plain client string, no constraint); every client path that enumerates `allKeys`; the line
cites of the four edited files; secrets; unawaited calls.

## Reviewer mutations
1. Telegram text from `push.body`: 0 red of 60 (finding 1; 1 red of 62 after the fix).
2. The mark moved outside `if (pushOk)`: 1 red.
3. The kill switch as "any non-empty value": 2 red.

No device run, no deploy, no live dry run.

## Founder triage notes
None needed: no P0 / P1.

## Tuning entry
- **2026-12-07** - blast-radius platform - 5 findings; 0 false_alarm; tuning: none to the lenses. A guard that keeps a dormant block away from new text was tested for WHO reaches the block and not for WHAT the block sends: when a diff adds a second candidate value next to an old one (`push.body` beside the alert), pin which of the two every old consumer reads.
