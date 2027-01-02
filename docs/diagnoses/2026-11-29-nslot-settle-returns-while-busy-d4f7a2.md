---
bug_id: d4f7a2
date: 2026-11-29
batch: nslot-settle-flake
status: fixed
blast_radius: feature
symptom: >
  CI run 46235550014 on main (d0c667de), unit shard 4/4, one failure:
  nutrition_slot_convergence_random_test.dart S15,
  "seed 373: s373d1 not re-baselined". The same tree (72f769d5 and d0c667de
  have the same tree hash) passed on its PR, and the next main run (ca6388cb)
  passed.
concept: >
  A test wait that gives up silently. Dev.settle() ran at most 200 zero-delay
  turns and then returned whether or not the section was still busy. The work
  it waits for does real Hive file I/O, which a count of zero-delay turns does
  not measure. After it gave up, the following pull and push calls of the
  quiesce rounds found the section busy, only set "owed" and returned, and the
  test read the meta before the re-baseline had committed it.
sot_registry_entry: >
  None added. nutrition_slot_sync already registers this writer set and no
  production file changes.
writers:
  - { file: lib/core/services/sync/nutrition_slot_engine.dart, method: "rebaseline() — the meta 'rebaselined: true' put, its last await, inside the section ticket", line: 1325 }
readers:
  - { file: test/sync/nutrition_slot_convergence_random_test.dart, method: "_runSeed — the 'rebaselined' check after the 8 quiesce rounds", line: 184 }
  - { file: test/sync/nutrition_slot_harness.dart, method: "Dev.settle — the wait between the writer and that reader", line: 171 }
hive_key_prefix: nslot_meta
hive_key_formula: "kNslotMetaKey = 'nslot_meta' in the nutrition box."
sync_methods: pushBody, pullBody, rebaseline (read only; none changed).
restore_methods: restoreBody (read only; not changed).
cloud_table: none — the suite runs against an in-memory fake server.
cloud_columns: none — see cloud_table.
contract_test_path: test/sync/nutrition_slot_harness_settle_test.dart
related_bugs: [f3c7d2, a3e9b7, b3f8e5]
recurrence: >
  Same class as f3c7d2, a3e9b7 and b3f8e5 (debugging bug-class 2.131): a
  stand-in for "the work finished" returns early on a loaded runner. Their
  known-good fix is applied here: wait for the signal the production code
  already has, NslotSection.busy (SerialSlot.isBusy). In the harness that signal
  covers the work a release starts, because _release calls _owedPull and
  pullBody enters the slot with no await between. schedulePush is only a counter
  in the harness.
ist_handling: not_applicable — no date key is derived by the changed code.
cross_account_guard: >
  Unchanged. One limit stays: settle() watches the current slot only, and after
  onUserChanged() an old generation's body can still run on the old slot.
provider_invalidations: none — test code only.
telemetry_op_types: none — no telemetry event is added or changed.
forbidden_patterns_checked: >
  No production file changed. No fixed sleep stands in for completion: the 1 ms
  yield only paces a loop whose exit is the busy signal or a throwing limit.
  Other fixed-count loops in the nutrition slot tests repeat data actions and
  are not waits. Their fixed 20 ms sleeps and zero-delay waits were traced in
  review as depending only on microtask work. The older fixed drain in
  subscription_payment_grace_window_behavioral_test.dart is untouched (b3f8e5
  left it by name, OI-86).
proposed_fix: >
  settle() loops until the section is idle across one more turn, yields real
  time after 200 turns, and after a limit (default 20 s) throws StateError with
  the device's state. It never returns while busy. The limit is a backstop for a
  stall with no timeout of its own (Hive file I/O); a hung server call is bounded
  by the engine's timeouts, after which the section reads idle, so idle does not
  mean succeeded. The S15 "not re-baselined" message now carries busy, meta,
  failures and the last low events, so a recurrence can be read from the log.
regression_test_planned: >
  test/sync/nutrition_slot_harness_settle_test.dart (new, 2 cases). It sits
  beside the harness it tests rather than in test/contracts/, because it imports
  that harness and the suite's fake server. Case 1 holds the server's first page
  and releases it after 1000 zero-delay turns, counted in turns and not in time,
  so the old 200-turn wait runs out first; it was run against the old body
  BEFORE the fix and failed (Expected false, Actual true). Case 2 never releases
  the page and requires a StateError well under 20 s with the section still
  busy. MUTATIONS, each with the new signature kept, confirmed applied and then
  restored to identical bytes: (a) the old 200-turn body reddened 2 of 2;
  (b) "return" in place of the throw reddened 1 (case 2). No compile error in
  either. MEASURED before the fix: seed 373 repeated 200 times failed once, with
  busy true at the check and, 2 s later, busy false, rebaselined true and no
  failures. With a wait-until-idle trial version, 1000 repeats had no failure
  (weak evidence for a timing fault; case 1 is the proof).
touched_layers_checked:
  - { tier: 1, name: client_code, status: verified, evidence: "No lib/, supabase/ or scripts/ file changed; only test/sync files, docs and the debugging skill." }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "Case 1 asserts the section is idle and nslot_meta.rebaselined is true after settle(); red on the old wait, green on the new one." }
  - { tier: 12, name: client_to_server_contract, status: not_applicable, evidence: "In-memory fake server; no request shape changed." }
impact_analysis: >
  Test-only, feature tier. Dev.settle is shared by the four nutrition slot test
  files, so all of them gain the stricter wait; review read every caller and
  found none that settles a section it is itself holding. S15 coverage changes
  slightly: before, an early return could let later random writes overlap a
  still-running owed pull; now it cannot. A deterministic test for a write
  during a re-baseline exists in nutrition_rebaseline_test.dart.
---

# A test wait that returned while the device was still working

Found in review and left unchanged (app code, outside the tests-only change the founder approved): the new-mode
restore's abandon path in `nutrition_slot_section.dart` releases its ticket without `_release`, which can leave owed
work waiting for the next section body. Read from the code, not reproduced. It is filed on the open-issue board.
Plan and both review rounds: `docs/plans/2026-11-29-nslot-settle-flake.md`.
