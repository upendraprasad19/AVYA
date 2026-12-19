# Plan: the nutrition slot test wait must not give up while the device is busy

**Execution mode:** inline (one session, no unit subagents). **Tier:** M (`test/**`, `docs/**`, `.claude/**`; not
S-eligible). Classifier verdict is run on the real diff before commit. **Scope:** tests, one diagnose doc, one
debugging-skill entry, one open-issue entry. No file under `lib/`, `supabase/` or `scripts/` changes.

Revised after review round 1 (two P2, six P3).

## Symptom
CI run 46235550014 on `main` (`d0c667de`), shard 4/4, one failure:
`test/sync/nutrition_slot_convergence_random_test.dart` S15, `seed 373: s373d1 not re-baselined`. The same tree
(`72f769d5^{tree}` = `d0c667de^{tree}`) passed on PR 365. The next `main` run (`ca6388cb`) passed.

## Writer, reader, wait
- Writer: `lib/core/services/sync/nutrition_slot_engine.dart:1325` `box.put(kNslotMetaKey, {'rebaselined': true})`,
  the last await of `rebaseline()`, inside the section's `SerialSlot` ticket.
- Reader: the S15 test, line 184, `d.meta['rebaselined'] != true`.
- Wait between them: `test/sync/nutrition_slot_harness.dart:162-170` `Dev.settle()`: at most 200
  `Future.delayed(Duration.zero)` turns, then it RETURNS SILENTLY even if `section.busy` is true. The work it waits
  for does real Hive file I/O. After it gives up, the next `pull()` / `push()` of the 8 quiesce rounds finds the
  slot busy, sets "owed" and returns, so rounds are skipped too (in the harness an owed push only counts).

## Evidence (measured 2026-11-29, temporary copies, since deleted)
1. Seed 373 repeated 200 times, unchanged code: 1 failure. At the check `section.busy == true`, meta
   `rebaselined: false, full: legacy_seen, inflight_since: ...`; 2 s later `busy == false`,
   `rebaselined == true`, `failures == []`.
2. A server page held for 300 ms (`FakeNslotServer.rowPageGate`) with the CURRENT `settle()`: `section.busy` is
   true after it returned. With a wait-until-idle `settle()`: it is false.
3. Seed 373 repeated 1000 times with a wait-until-idle `settle()` (convergence and duplicate-id checks included):
   0 failures. A repeat run is weak evidence for a timing fault; (2) is the proof.

## History
Same class as `f3c7d2`, `a3e9b7`, `b3f8e5` (a stand-in for "the work finished" returns early), covered by
debugging bug-class §2.131: wait for the signal the production code already has. Here it is `NslotSection.busy`
(`SerialSlot.isBusy`). In the harness it covers the work a release starts: `_release` calls `_owedPull`, and
`pullBody` reaches `_slot.enter()` with no await between; `schedulePush` is a counter in the harness (in the app it
starts a sync, which this plan does not model). The engine has no `unawaited` call.

Fixed-count loops in the nutrition slot tests (sync ~199, ~347, ~442; race ~252) repeat data actions. The fixed
sleeps at race ~450 and rebaseline ~146 / ~284 and the zero-delay waits at sync ~301 / ~318 were traced in review
as safe: the state each relies on is reached through microtasks only. `test/contracts/
subscription_payment_grace_window_behavioral_test.dart` keeps its older fixed drain (b3f8e5 left it by name,
OI-86); this change does not touch it.

## Change
1. `test/sync/nutrition_slot_harness.dart`, `Dev.settle`:
   - signature `Future<void> settle({Duration limit = const Duration(seconds: 20)})`;
   - loop until `!section.busy` has held across one more zero-delay turn;
   - after the first 200 turns also yield 1 ms of real time per turn (no hot spin while disk I/O is pending);
   - when `limit` of real time has passed, throw `StateError` with the device name, `meta`, `failures` and the
     last `lows`. Never return while busy.
   The limit is a backstop for a stall with no timeout of its own (Hive I/O, a never-released gate). A hung server
   call is ended earlier or about then by the engine's own timeouts (10 s RPC, 20 s page), after which the body
   fails, releases the slot, and `settle()` returns normally: "idle" does not mean "succeeded".
2. `test/sync/nutrition_slot_convergence_random_test.dart:184`: the "not re-baselined" message also carries
   `busy`, `meta`, `failures` and the last `lows` (S15 never asserts `failures`, so today a rebaseline that threw
   prints the same words as this flake).
3. New `test/sync/nutrition_slot_harness_settle_test.dart` (beside the harness it tests, not `test/contracts/`):
   - a held page released by a chain of 1000 zero-delay turns, not by a clock (the old loop's 200 turns interleave
     with the chain and run out first, on any machine speed): after `settle()` the section is idle and
     `meta['rebaselined']` is true;
   - the mirror: a page never released, `settle(limit: 200 ms)` throws `StateError`.
   Both cases clean up in `addTearDown` (complete the gate if not complete, null `rowPageGate`, await the pull) so a
   red run leaks nothing into the next case.
   Mutations, each with the NEW signature kept and the edit confirmed by grep: (a) the old 200-turn body: case 1
   red; (b) the throw replaced by `return`: case 2 red. A compile error is not a proof.
4. `docs/diagnoses/2026-11-29-nslot-settle-returns-while-busy-<id>.md`: full template, `related_bugs`,
   `recurrence`.
5. `.claude/skills/debugging/bug-classes.md` §2.131: add this instance to it (no new class number).
6. Open-issue board: file the app finding below with `sh scripts/mint_oi.sh`.

## Found in review, in app code, NOT changed here
The new-mode restore's abandon path (`nutrition_slot_section.dart` ~302-305) calls `ticket.release()` directly,
not `_release`. Read from the code, not reproduced. Preconditions: body A holds the slot and is not this user's
running re-baseline (~291-297 would return that run's result without queueing), and A holds it for more than 15 s
after a restore queues behind it. The restore times out. When A finishes, `_release` fires what A owes (its own
`pullAfter`, or a pull another caller owed): `_owedPull` still sees the abandoned ticket as the tail, so it only
sets "owed" again; the abandoned ticket then releases without `_release`, and nothing fires. The owed work waits
for the next section body to finish. The legacy abandon path (~371-376) is not this case: it runs only in legacy
mode, where `pullBody` returns before it can owe a pull. No harness test waits 15 s for a ticket. The founder
approved a tests-only change, so this goes on the board (with "Blocked on" naming the founder's call) and to the
founder.

## After review round 2 (folded, not re-reviewed)
No P0 or P1; the mechanism was unchanged. Besides the finding above:
- the case-1 release chain keeps its own reference to the gate and checks `isCompleted`; the teardown awaits it;
- case 2 also asserts it threw well under 20 s and that the section is still busy;
- a held page is also bounded by the engine's page timeout, so the `settle` limit is a backstop only for a stall
  with no timeout of its own (Hive file I/O);
- mutation (a), the old body, is expected to redden BOTH cases (measured: 2 red; (b): 1 red);
- the diagnose doc says why the test sits in `test/sync/`.

## Limits
- `settle()` watches the current slot only. After `onUserChanged()` the section takes a fresh slot while an old
  generation's body can still run. Unchanged by this plan.
- S15 coverage changes slightly: today an early return can let later random writes overlap a still-running owed
  pull; after the change it cannot. A deterministic test for a write during a re-baseline exists
  (`nutrition_rebaseline_test.dart` ~137-159).
- Review round 1 read every `settle()` / `sync()` call in the four files that import the harness and found none
  that calls it on a section it is holding. The whole set is run to check that.

## Verification and close-out
All `test/sync/nutrition_slot_*_test.dart` and `nutrition_rebaseline_test.dart` (S15 at its default 500 seeds);
`flutter analyze --no-fatal-infos` on the whole project; `validate_diagnose_doc.dart`; the pre-commit gate loop;
commit `fix(test): ...` with `closes-diagnose:`; CI on the PR; the §5 checklist; merge only on the founder's go.
