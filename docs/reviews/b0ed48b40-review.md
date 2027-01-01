---
reviewed_at: 2027-01-01T02:20:00+05:30
staged_against: b0ed48b40907c7abfe5e542a94ebfbe1b03ff518
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, function_exception_swallow, unawaited_no_error_sink, blast_radius_mismatch, secrets_in_tree, rls_and_privileges]
findings_count: 10
verdict: accepted
---

# Code Review — b0ed48b40 (android-update-prompt)

Fresh reviewer, no context, the whole diff against main. No P0.

## Finding 1 — P1 — a locked phone stays locked when the row or the table is gone
`lib/core/services/version_floor.dart`: an empty answer and a 404 counted as no answer, which changes nothing. An operator who drops the table to undo a mistake frees nobody.
**Verdict: confirmed.** Fixed: both count as 0; tests for each, and for 401 / 500 / 503 staying no answer.

## Finding 2 — P2 — `isPaused` is read without a notice of its own
**Verdict: no defect.** `_paused` turns true only together with `state = s` (`train_provider.dart:2230`), or when the provider is built.

## Finding 3 — P2 — a workout never finished keeps the screen away for the life of the process
**Verdict: as designed.** Written into `docs/operations/VERSION_FLOOR.md`.

## Finding 4 — P2 — the rehearsal's first check could not fail
**Verdict: confirmed.** Fixed: the exit status decides; the one-step raise is checked too.

## Finding 5 — P2 — side effects while building
**Verdict: confirmed.** Fixed: the keyboard and the event run after the frame.

## Finding 6 — P3 — nothing stops the test build from being published
**Verdict: accepted.** It reads a row that stays 0: it cannot lock anybody. The instructions say so.

## Finding 7 — P3 — a new HTTP client per question, no limits of its own
**Verdict: confirmed.** Fixed: one client, 5 s to connect and 5 s to answer.

## Finding 8 — P3 — "Your logs are safe" and an APK from elsewhere
**Verdict: confirmed as a rule of use.** Instructions: nobody is left on such an APK before the floor is raised.

## Finding 9 — P3 — gaps in the instructions
**Verdict: confirmed.** The ten minutes are in; the founder's go already was.

## Finding 10 — P3 — a constraint name made by Postgres in the rehearsal
**Verdict: accepted.** The rehearsal fails loudly if it changes.

## Founder triage notes
Accepted by the author under the founder's delegation (2026-12-16); each finding read against the code. The suggested breaks went into the mutation run.

## Tuning entry
- **2027-01-01** - blast-radius platform - 10 findings; 1 false_alarm (finding 2); tuning: none.
