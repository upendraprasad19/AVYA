---
reviewed_at: 2026-12-08T11:23:29+05:30
staged_against: fc84ff0bd
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 6
verdict: accepted
verdict_note: one fresh read-only seat on the committed diff origin/main...fc84ff0bd (CI's full suite green on its parent feedd8092); no P0 or P1; all six findings accepted and fixed in the same batch.
---

# Code Review: fc84ff0bd (OI-663, the coach card outcome in the cloud)

Branch `oi663-coach-card-outcome`, PR 482. Plan record `docs/plan-reviews/oi663-coach-card-outcome.md` (three plan-review rounds). The seat ran no test and no mutation (read-only); every fix below was verified by the author with a test, and F1 and F2 by a mutant.

## Finding 1 - P2 - guard_without_its_mirror
- **file:line:** lib/core/services/sync/sync_coach.dart (`_pushCoachCardOutcomesPass`, the `on PostgrestException` branch)
- **claim:** every `PostgrestException` counted a try and the entry was dropped at 5. postgrest-dart also raises one for an outage (a 5xx or an HTML gateway page, PGRST000-003, a 429, an expired-JWT 401), and a pass runs on every tap and every coach sync, so five passes during a short outage would silently discard a real outcome. The recorded decision "only a PostgrestException counts a try" did not separate a refusal from an outage; its stated intent was "the server refused".
- **verification:** `grep -n "isCardOutcomeRefusal" lib/core/services/sync/sync_coach.dart lib/core/services/coach_card_outcome_outbox.dart`
- **suggested-fix:** count a try only for refusal-shaped codes; keep the entry on outage-shaped ones.
- **status:** accepted. Fixed: `isCardOutcomeRefusal(code)` (PGRST1xx / PGRST2xx, SQLSTATE classes 22, 23, 42, P0, HTTP 400 / 404 / 406 / 422); anything else keeps the entry untouched and ends the pass. Tests: `test/sync/coach_card_outcome_push_test.dart` (seven outage-shaped answers in a row keep both entries with no try and no event; the code table). Mutant (the check removed): the outage test reddens.

## Finding 2 - P3 - guard_without_its_mirror
- **file:line:** lib/core/services/coach_card_outcome_outbox.dart (`singleFlight`)
- **claim:** the owed slot held ONE user; a call for the next account during a pass could be overwritten by a late call for the previous one, and the next account's owed pass would not run until another trigger.
- **verification:** `grep -n "_owed" lib/core/services/coach_card_outcome_outbox.dart`
- **status:** accepted. Fixed: a set of owed users. Test: "single flight: a pass owed for the next account is not lost ..."; mutant (the set cleared on each add): red.

## Finding 3 - P3 - function_exception_swallow
- **file:line:** lib/core/services/sync/sync_coach.dart (head of `_syncCoachInteractions`)
- **claim:** the awaited card push could hold the whole coach sync for the flight limit (60 s) behind a call that does not answer.
- **verification:** `grep -n -A3 "await pushCoachCardOutcomes(userId)" lib/core/services/sync/sync_coach.dart`
- **status:** accepted. Fixed: the wait is bounded at 5 s (the pass keeps running, single flight).

## Finding 4 - P3 - missing_input
- **file:line:** test/sql/coach_card_outcome_draft.sql (the 8-day bound)
- **claim:** the header compared two clocks (the reply's age on the server, the tap's age in the outbox).
- **verification:** `grep -n -A5 "8 days bounds" test/sql/coach_card_outcome_draft.sql`
- **status:** accepted. Fixed in the header: the bound is on the reply's age; a card lives one hour after its reply and an unsent outcome seven days after the tap, so a pending outcome's reply is at most 7 days and 1 hour old.

## Finding 5 - P3 - asserted_fixture_value
- **file:line:** test/contracts/coach_card_outcome_writer_to_reader_test.dart (`_settle`)
- **claim:** the settle polled about 200 ms of wall clock and returned silently; a slow runner could fail by timing, and a "nothing sent" case passed trivially.
- **verification:** `grep -n -A4 "Future<void> _settle" test/contracts/coach_card_outcome_writer_to_reader_test.dart`
- **status:** accepted. Fixed: `CoachCardOutcomeOutbox.debugIdle()` (no queued step, no running pass, checked twice a turn apart), with a 20 s ceiling that fails the test.

## Finding 6 - P3 - asserted_fixture_value
- **file:line:** test/contracts/coach_card_outcome_writer_to_reader_test.dart (the stub rpc)
- **claim:** the stub models first-write-wins on the queued element only; the caller scope, the 8-day bound, the array guard and the uuid type are not proven by this test.
- **verification:** `sed -n 20,26p test/contracts/coach_card_outcome_writer_to_reader_test.dart`
- **status:** accepted. The test header now says so and names `test/sql/coach_card_outcome_local.sh` as their proof.

## Author additions in the fix round
- The two-session SQL case (C8) raced a slow `docker exec` under load (one red run in four); it now waits until the first session's transaction is open (52 checks).
- Lens 1, inserted-lines sub-check, run by the author before dispatch: 36 `docs/sot_registry.yaml` line ranges of four edited files were stale behind a passing parity gate; re-cited by mapping every structured cite through the branch's hunks, and mapped again after this round's edits.

## Founder triage notes
All six accepted and fixed in the same batch (no deferral). Nothing here needs a founder decision; the two live steps (the migration apply, the `ai-proxy` deploy) each wait for the founder's own go.

## Tuning entry
- **2026-12-08** - blast-radius platform - 6 findings; 0 false_alarm; tuning: none (lens 6 found the refusal-versus-outage mirror of a recorded decision; the brief's instruction that a fix reversing a decision must argue against the decision worked as intended).
