---
reviewed_at: 2026-12-15T06:41:30+05:30
staged_against: caac4515a
branch: number-field-3c-1
blast_radius: account
reviewer: claude-sonnet-via-skill (context-blind adversarial B-pass, self-initiated, §4.3)
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, function_exception_swallow]
findings_count: 3
verdict: accepted
verdict_note: 0 P0/P1; two P2 test gaps closed and mutation-proven; the comma nit hardened and pinned
---

# B-pass: coach draft edit and coach fields on the shared field (PR 525, number-field 3c-1)

The reviewer saw no conversation context. It reviewed `git diff origin/main...HEAD` at `caac4515a`, with CI green on that head (sweeps ran). It ran 14 mutants in an archive copy and did not touch the worktree:
- 10 turned red;
- M2 and M3 are equivalent mutants (see Finding 3);
- M10 is equivalent too, because the reps field takes no decimals;
- M9 and M12 survived (Findings 1 and 2).

Checked and found clean:
- a shape-valid old text keeps its old behaviour;
- an insertion into a malformed value is still refused;
- the readers of `DraftSet` after `updateSet` accept every value the new save can produce;
- the Log workout sheet's `isComplete` / `_confirm` parses agree with what its fields accept;
- no reference to `DraftSetInputFormatter` remains.

## Finding 1 (P2, test gap): the reps "unreadable" branch was untested
- **file:line:** `lib/features/ai_coach/widgets/workout_log_confirm_card.dart` (`draftEditSavePlan`)
- **fix:** a test where a seeded `-3` is backspaced to `-`; it expects null, so nothing is saved.
- **mutation:** removing the line makes 1 test red.
- **status:** fixed

## Finding 2 (P2, test gap): the weight box's 2-decimal limit was unpinned
- **fix:** the sheet test types `62.255` over `62.5` (refused) and `62.75` (accepted).
- **mutation:** `maxDecimals` 2 to 1 makes 1 test red.
- **status:** fixed

## Finding 3 (nit): the deletion branch ran before the comma was read as a dot
- **claim:** a deletion result such as `5,0` kept its comma. It was harmless, because `parseNumberInput` reads a comma.
- **fix:** the comma replacement now runs first, so the deletion branch returns the converted value. A test checks that `-5,0 -> 5,0` reads `5.0`; making the branch return the raw value makes it red.
- **note:** the reviewer marked the `!_shape.hasMatch(old)` guard as behaviourally redundant (M2 equivalent). It stays because it states the intent: the deletion help applies only to a malformed old text.
- **status:** fixed

## Founder triage notes
Self-triaged under the founder's standing authorisation. Nothing needs a founder decision.

## Tuning entry
- **2026-12-15** - blast-radius account - 3 findings; 0 false_alarm; tuning: none (a guard whose result never reaches a test, such as the reps twin of a tested weight branch, shows up only under its own mutant; mutate each twin separately).
