---
reviewed_at: 2026-12-07T09:20:00+05:30
staged_against: oi-579-adopt-cloud-edit (PR 465, head 8d6ed687c; CI green on that head, sweeps ran) vs main
blast_radius: platform
reviewer: two fresh-context Sonnet seats (1: the code, `nutrition_write_service.dart` `adoptCloudFoodEdits`, `custom_food_rules.dart`, `sync_community.dart`, `sync_service.dart`; 2: the new tests, the held-GET stub, the registry rows and ranges, the docs and the merge path)
lens_set: [writer_reader_drift, guard_without_its_mirror, unawaited_no_error_sink, test_passes_for_wrong_reason, blast_radius_mismatch]
findings_count: 15
verdict: accepted
verdict_note: no P0 or P1; every P2 folded into tests or registry, the P3s folded or accepted with a stated reason in the diagnose doc (0addc4, impact_analysis e to i)
---

# Code Review (B-pass) - a device that holds a custom food adopts another device's newer edit (OI-579)

Seat 1 (code) ran 9 mutants on a `git archive` copy, all red; no P0, P1 or P2. Seat 2 ran 51 mutants of its own: 13 survived, 5 of them equivalent, the rest below.

## Seat 1 (all P3)
1. A comment said a timeout in the first adoption means the second never starts; `Future.timeout` does not cancel, the second runs LATER under the lock. Comment corrected; T18 drives the late run, T6c pins the in-lock reads. FOLDED.
2. A true 3-step name swap (id1 X to Y, id2 Y to X) is skipped on every restore. ACCEPTED, stated limit (e): the cloud's unique name index means the cloud never holds an intermediate state; a chain converges.
3. A multi-key id whose keys differ only in `created_at` never adopts (the fingerprint holds it; the push already alternates on such an id). ACCEPTED, stated limit (f).
4. `putAll` and `recordConfirmed` are two writes. ACCEPTED, stated limit (g): recording first would be worse, one write is impossible under gate G1.
5. The adoption ignores the debug-only switches `disable_custom_food_unit` and `disable_custom_food_unknown_values`. ACCEPTED, stated limit (h).
6. The engaged switch still reads the baseline and takes the lock for a no-op call. FOLDED as wording (OI-640, flag doc, diagnose limit i): same outcome, not byte-identical timing.

## Seat 2
- **P2-1** record before `putAll` unpinned (mutant green). FOLDED: T19.
- **P2-2** the `ownerChangedNow` guards of both recordings unpinned. FOLDED: presence pin in the arms test, diagnose claim corrected.
- **P2-3** a dropped value column stayed green (the list is the push projection's too). FOLDED: exact-list pin and a loop over all nine keys.
- **P2-4** a duplicate `readers:` key in the registry block (line-wise gates pass it, a YAML loader keeps one). FOLDED: merged.
- **P2-5** `_invalidateNutritionProviders()` unpinned. FOLDED: wake counter in T1 and T1b.
- **P3-1** the T8b "no-op row" claim was false confidence (that mutant is equivalent in reachable states). FOLDED: test renamed, claim removed.
- **P3-2** counts (30 sync tests, 17 rules, 2 pin, 3 arms, 32 own mutants). FOLDED.
- **P3-3** my 3-line comment shifted the registry ranges after line 662. FOLDED: re-derived.
- **P3-4** the getter's `catch` (unreachable without a Hive failure), the first-time record's edit-sync term (FOLDED: T20), a naming entry for the test seam (FOLDED), a double blank line (FOLDED).

## Founder triage notes
none (self-triaged; no founder decision needed).

## Tuning entry
- **2026-12-07** - blast-radius platform - 15 findings; 0 false_alarm; tuning: a mutation seat must save the FULL test log per mutant (a tail hid failing names), mutate a copy of the worktree, and be asked for mutants of RECORDING ORDER and of OWNER GUARDS on closures handed across a layer boundary (five of the seven real survivors were there).
