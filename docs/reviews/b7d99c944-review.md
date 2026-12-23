---
reviewed_at: 2026-12-23T23:20:00+05:30
staged_against: b7d99c944f1b596765dfcbe36c3219916207a29e
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink]
findings_count: 6
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16); every finding is terminal, CI was green on the reviewed commit (PR 619)
---

# Code Review — b7d99c944 (AS7 Landing 1, PR 619)

## Finding 1 — P2 — guard_without_its_mirror
- **file:line:** supabase/functions/workout-window-closing/index.ts:505
- **claim:** "off makes no new call" rests on `claims &&` before the release, and no test protects it: without it all tests pass, and a push that fails at 21:00 calls `workout_reminder_release`.
- **verification:** mutant, plus a side-by-side run against the old version.
- **status:** fixed: test `AS7 off: a push that fails at 21:00 is an error as before`; the mutant is caught.

## Finding 2 — P2 — test gap
- **file:line:** supabase/functions/workout-window-closing/message.ts, `earlyReminder`
- **claim:** no case with exactly one exercise left; `>= 1` changed to `> 1` passes.
- **status:** fixed: a case with one exercise left and another plan-day name; the mutant is caught.

## Finding 3 — P3 — function_exception_swallow
- **file:line:** supabase/functions/workout-window-closing/reminder_timing.ts:36, :63
- **claim:** a request that never got through has `code: ""`, so the log line names no reason.
- **status:** fixed: `no_code`; test `a database call that never got through is named in the log`, which also pins that the message is not logged.

## Finding 4 — P3 — visibility
- **claim:** a release that fails is only a log line, and a run in which every push is refused (a revoked key) is a `success` row.
- **status:** fixed: the counter `release_failed`, and `pushes_refused` ends the row `failed`; only while the switch is on, an unknown answer does not count.

## Finding 5 — P3 — the answer's body is not read after a 2xx
- **file:line:** supabase/functions/_shared/send_notification.ts
- **status:** not changed: it was so before, it is harmless by the reviewer's own words, and the shared sender of eight other functions stays as it is.

## Finding 6 — P3 — documents
- **claim:** SECRET_INVENTORY says an early run answers `disabled` (a dry run still looks); "the rule exists once" leaves out that the pick also reads the minutes.
- **status:** fixed in SECRET_INVENTORY and the registry.

## What the seat did
The 21:00 run, old against new, with identical fakes: 190 cases with the old request bodies, identical in answer, database calls, pushes, log rows and console. About 63 mutants of the function, two survivors that change behaviour (findings 1 and 2). The SQL proof in its own container, and probes on 200,000 profiles: 70 ms for a full page, about 1.3 s for a quarter with nobody due.
**Not done by the seat:** 12 of its own SQL mutants. Of those, the ones that could matter ran afterwards in the script: the pick without `ORDER BY` first had no case that could see it, so user 2 is now stored before user 1; the pick without `btrim` survived until a stored time with spaces was added; kind and time kept on a new claim were already covered. Real OneSignal and PostgREST answers wait for the smoke test after the deploy.

## Tuning entry
- **2026-12-23** - blast-radius platform - 6 findings, 0 false_alarm; tuning: none (both P2 are a condition only one side of which had a test; the lens guard_without_its_mirror names that).
