---
bug_id: 5d8e2a
date: 2026-12-05
batch: custom-food-slot-carry
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  Programme step 6d-ii (OI-587, the second unit of 6d; founder decision 1 of 2026-12-01: "a blank value is shown as
  unknown, never as zero"). Step 6d-i made a logged entry remember which values were unknown (`unknown_fields` on the
  entry, `unknown` on each item), but the slot sync copies an entry and its items field by field from a FIXED key set in
  BOTH directions: `NslotEngine.buildPayload` builds each cloud entry from `id k s la ca src t n` and each cloud item from
  seven keys, and `NslotCloudRow.toLocalEntries` / `_localItem` rebuild each local row from the same set. A meal logged
  on device A with an unknown protein therefore reached device B as a plain known 0, and a take-cloud on A (a conflict,
  a re-baseline after a reinstall, a restore) rewrote A's OWN marked row without the marker. The signature
  (`nslotCanonicalText`) ignored the marker too, so a marker-only change (a stated total clears the entry key) was never
  pushed: the ledger saw nothing changed, and an equal signature never exchanges rows.
concept: >
  Bug class 2.190 (a marker stored where a field-by-field copier drops it), second instance, on the sync path. The 6d-i
  doc corrected a false claim ("the payload carries the key verbatim"): the RPC stores `p_entries` verbatim (migration 181
  `:292`, `:307`, live body md5-identical to the file, below) but the client never sent the key. Fix pattern in
  `.claude/skills/debugging/bug-classes.md` (2.190, "Second instance").
sot_registry_entry: nutrition_logged_unknown
writers:
  - { file: lib/core/services/sync/nutrition_slot_engine.dart, method: "NslotEngine.buildPayload — sends the normalised entry set as `u` and the per-item sets as `ui` (same loop as the items, position within the entry), each only when non-empty", line: 375 }
  - { file: lib/core/services/sync/nutrition_slot_remote.dart, method: "NslotCloudRow.toLocalEntries — rebuilds `unknown_fields` and each item's `unknown` from `u` / `ui` exactly as sent (every read through normalizeUnknownFields, an excess ui member ignored)", line: 120 }
  - { file: lib/core/services/sync/nutrition_slot_merge.dart, method: "nslotCanonicalText / _writeUnknown — both sets are part of the signature (`~u=<list>` after the fifth total and after the marked item's fiber number, normalised inside the function)", line: 61 }
  - { file: lib/core/services/logged_unknown_rules.dart, method: "kEntryCloudUnknownKey ('u') and kEntryCloudItemUnknownKey ('ui'): one constant per cloud key for both sides", line: 28 }
readers:
  - { file: lib/core/services/sync/nutrition_slot_engine.dart, method_or_widget: "NslotLocalRow (signature of the local row), applyLocked / conflict path / re-baseline / snapshot restore (every cloud-to-local path goes through toLocalEntries)", line: 92 }
  - { file: lib/core/services/nutrition_write_source.dart, method_or_widget: "FoodItem.fromMap — every copier downstream of a restored row", line: 83 }
  - { file: lib/features/nutrition/widgets/edit_macros_sheet.dart, method_or_widget: "editMacrosInitialText / EditMacrosSheet — the sheet reads unknown_fields of the (now restored) row", line: 41 }
hive_key_prefix: nlog_
hive_key_formula: "unchanged (nlog_<IST date>_<slot>_<8 hex>[_n])."
sync_methods: [NslotEngine.buildPayload / push (nutrition_slot_put), NslotEngine.pull / applyLocked, rebaseline, restoreSteady]
restore_methods: [NslotCloudRow.toLocalEntries (every cloud-to-local path); the legacy restore (_restoreNutritionLogsLegacy via nutritionMergedSlotRow) is unchanged and derives the entry key from the union items]
cloud_table: nutrition_logs (entries jsonb) / nutrition_log_items
cloud_columns: "none added: `entries` already holds the optional keys `u` and `ui` verbatim; `nutrition_log_items` has fixed columns, so the item sets travel as a list held by the ENTRY (`ui`)."
contract_test_path: test/sync/nutrition_slot_unknown_marker_test.dart
related_bugs: [d6e1a9, a6c4e2, 5b2d71, 6a7e2c]
recurrence: >
  Recurrence of 2.190 (d6e1a9, step 6d-i) on the sync path: the same class (a field-by-field copier names a fixed key
  set), the known-good fix (extend BOTH copiers, one constant per key, pin the round trip). There is NO earlier incident
  of a rebuilt entry re-pushing forever; the no-ping-pong guarantee is `a6c4e2`'s own design (sender and receiver sign the
  same text), which this fix keeps by signing exactly what each side holds after normalising. (An early draft of the plan
  cited `d4f7a2` for such an incident; `d4f7a2` is a test-wait flake in `Dev.settle`, a different class, and only its harness is reused.)
ist_handling: not_applicable — no date key is read or written (the slot key is the stored IST date string, unchanged).
cross_account_guard: not_applicable — no new Hive write path, no new account-scoped read; the engine's existing owner checks (`ownerChangedSince` at each sink) are unchanged.
provider_invalidations: "None added: the pull's existing `invalidate` after a placement."
telemetry_op_types: "None added (the existing sync_nslot_put and slot-sync failure op types)."
forbidden_patterns_checked: >
  No Supabase or Hive call from a widget; no new box or key (the markers are keys of existing rows); no migration, no
  Edge Function change, no live write (read-only `pg_get_functiondef`-class catalog select); no new switch (the creation
  switch `disable_logged_unknown_marker` is never read on the sync path, on purpose: a switch only on the payload loses the marker
  on a pull, a switch on the signature gives two devices different signatures for one entry). The unmarked payload and
  signature are byte-identical to 95701aa09 (pinned with a captured literal).
proposed_fix: >
  Two optional keys on the cloud entry, both stored verbatim by the RPC: `u` (the entry's set) and `ui` (a list of
  per-item sets by position WITHIN the entry; the RPC's `item_index` is slot-global, so the list is per entry), each present only
  when non-empty and each named by one constant used by sender and receiver. The receiver rebuilds the local row exactly
  as the sender had it (NO rule that copies the entry set into every item: an early draft did, which mislabelled the known food of a
  mixed entry and left two devices disagreeing about which items were unknown after a stated total cleared only the entry key).
  BOTH sets are signed (an unsigned set can never be delivered or reconciled: an equal signature never exchanges rows), normalised inside
  the signature, after the fifth total (entry) and after the marked item's fiber number (item); `[]`, junk and unsorted lists
  sign as unmarked so every unmarked signature is unchanged.
regression_test_planned: >
  test/sync/nutrition_slot_unknown_marker_test.dart (24 tests on the two-device harness against the fake server: payload,
  mixed entry, two-entry shuffled slot, marker-only and item-only edits, conflict (two tests, one per winner: the harness clock is deterministic, so the test decides who wins), fresh device and snapshot restore, foreign cloud rows,
  split / relog of a restored entry, the creation switch engaged, an older build's strip, the fake server's own copy, the upgrade
  state of 6d-i rows), the 7 pure signature tests in test/sync/nutrition_slot_merge_test.dart (the unmarked signature literal
  c34d210e-33e8-55e5-bc7d-ed70352d329a captured at 95701aa09), the marked round trip in test/contracts/nutrition_slot_sync_writer_to_reader_test.dart,
  the marker ops of the 500-seed convergence test, and the docker rehearsal test/sql/logged_unknown_entries_local.sh (corroboration:
  migration 181 applied verbatim to a stub; `u` and `ui` stored and returned byte for byte; a put without them stores none).
  MUTATION PROOF (SELF-ATTESTED; the harness `mutate.py` lived in the session scratchpad and is not committed): 26 live mutants
  (M1-M12, M14, M16-M28; M13 and M15 were dropped by the plan as compile errors or equivalent), each applied once with its match count
  asserted to be exactly 1, the files restored from a backup copy after every run; ALL 26 red on the first full run, the first run
  of M26 (`ui` indexed by the slot-global item index) was red only through the upgrade-state test and NOT through the shuffled
  two-entry test written for it: the fixture marked only one entry, which sorts first in every slot (global and per-entry index coincide). Both
  entries now carry a marker, so whichever sorts second starts at a non-zero global index; M26 re-run red through it
  (and M18, M23, M19 re-run red). The convergence test's marker ops were mutated separately (M6, M8, M25 red there). A docker mutant (a copy of
  migration 181 whose put rewrites `entries` without `u` / `ui`) reddens the rehearsal script (3 failures). Live ground truth:
  read-only `select md5(prosrc)` of `public.nutrition_slot_put` (10178 bytes) and `public.nutrition_slot_state` (587 bytes) on
  dedsavbjuwgarrhphgnl equals the md5 of the bodies in migration 181 (`32356b28...`, `2af00753...`).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "buildPayload, toLocalEntries, nslotCanonicalText and the constants; 26 mutants red; the existing slot-sync, sync-engine-tier and logged-unknown tests green (13 files run together: the new file, nutrition_slot_merge / sync_behavioral / split / store_readers / race_behavioral / harness_settle, nutrition_rebaseline, the writer-to-reader contract, server_on_target_parity, nlog_food_name_reader_guard, logged_unknown_rules and logged_unknown_behavioral: 184 tests); whole-project flutter analyze is the gate." }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "real-Hive two-device tests: a pulled row carries unknown_fields and each item's unknown exactly as the sender had them, no key for an empty or absent set, no shared list instance." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "migration 181 validates only id k s la ca src n t and stores p_entries verbatim (lines 166-206, 292, 307); nutrition_log_items has fixed columns; no later migration redefines either function; the live prosrc md5 of nutrition_slot_put and nutrition_slot_state equals the file's." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no data written or read; pre-launch every account is a testing account (CLAUDE.md 1)." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "no Edge Function changed: the server readers of nutrition_logs.entries (_shared/on_target.ts, getNutritionHistory.ts, morning-alert/today_facts.ts, weekly-report, protein-gap-alert, getProgressSummary, restore-user-snapshot) read only id, la, t and never u / ui." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "two-device trace: A logs a mixed entry, pushes u and ui, B pulls the same markers and signs the same text, no further put on either device; the docker rehearsal shows the RPC stores and returns both keys." }
impact_analysis: >
  Stated limits, each ledgered (docs/audit/2026-12-05_custom_food_slot_carry.closure.yaml, CLAUDE.md 4.2): (1) VERSION SKEW: an OLDER
  build's `buildPayload` rewrites every entry of its slot from the fixed key set, so any push of that slot (logging another meal in
  it) strips `u` and `ui` from every entry, including entries it only pulled; a new-build device holding the original then finds its
  local signature equal to its ledger base and the cloud's different, merge rule 2 takes the cloud copy, and the marker is lost on the
  ORIGINATING device too (no loop: the ledger converges on the unmarked signature). Real during testing too (the web app deploys
  independently of the phone APK), so the device check lists "web and phone both on the 6d-ii build". After the store launch a staged
  rollout makes it a standing property: `upstream_blocked`, `reopen_when: store launch` (the fix then is a server-side merge that keeps the keys,
  or a minimum client version). The legacy sync path (the kill switch `disable_nutrition_slot_sync`, whose trigger nulls `entries`) has the
  same strip. (2) `kLoggedUnknownFields` is now a signature contract: a new member re-signs every marked entry on the next sync, and two builds with
  different lists sign different text for one cloud entry (a silent divergence, not a loop); a literal-list test pins it. (3) UPGRADE: unmarked entries keep
  their signature; every 6d-i row with a marker (the entry key, or items only after a stated total) gets a NEW signature and is pushed once on the first
  sync after the upgrade (the push is what delivers the markers; no loop; a peer with an unmarked ledger takes the cloud copy by rule 2; a peer that edited
  the same entry meanwhile is decided by rule 4, the newer `logged_at`). A re-baseline interrupted BEFORE the upgrade leaves `inflight_sigs` holding the old-algorithm signature of a
  marked row; after the upgrade the row is classed as a user edit of the interrupted run's output and kept as is (`keptAsIs`), and the normal sync pushes it: a stale classification, nothing lost, no loop. (4) An item name containing BOTH `|` and `;` can already forge whole items in the canonical
  text at HEAD (a pre-existing ambiguity of the text); it reaches the new suffixes the same way, is not a ping-pong risk (both sides sign the same text) and is not
  introduced here. (5) The coach `meals_today` and the manual are 6d-iii (an `ai-proxy` deploy needs the founder's go); the unit is step 7; the switch removal is
  OI-617. (6) The random convergence test draws its marker ops from a SECOND random stream so the main stream's draws, and every existing seed's script, are unchanged.
  Device check added to the programme's end list (`docs/plans/2026-12-01-signout-foodlog-followups.md`, "Steps 6d-i and 6d-ii"): log an own food with a blank protein on one device, open the other (web and phone both on the 6d-ii build): the
  entry shows protein as unknown (caption, blank field with the hint) there too; state a protein total on one device and see the other stop reading it as unknown.
---

# The slot sync carries a logged entry's unknown marker (programme step 6d-ii)

## Writer / reader map

See the front matter. Before: `unknown_fields` and `unknown` lived on the local row only; the slot sync's two copiers named a fixed key set and the signature
ignored them, so the marker reached no other device and a take-cloud dropped it from the device that made it. After: two optional cloud entry keys
(`u`, `ui`), one constant each, written by `buildPayload`, read by `toLocalEntries`, and signed.

## Why `ui` is a list held by the entry, and why both sets are signed

`nutrition_log_items` has fixed columns, so a per-item KEY can never reach the server, but `entries` is a verbatim jsonb, so the entry can hold the per-item sets. The
first design copied the entry set into every item on pull (no server change at all); two review rounds showed that this mislabels a known food of a mixed entry and,
after a stated total cleared only the entry key on one device, leaves the other device's items unmarked, so a later append on it counts the unknown food as a known 0
while the first device re-marks it. A faithful round trip removes both. Signing only the entry set (the first form of the plan) left item markers undeliverable: a
6d-i row whose entry key a stated total had cleared, with items still marked, has the unmarked signature, which equals its ledger entry, so nothing would ever push it,
and two devices could hold one signature with different item markers forever (an equal signature never exchanges rows). So both are signed, with the position
rule: `ui[i]` is the i-th item of ITS ENTRY, because the RPC's `item_index` is the position over the whole slot's `p_items`.

## What review and the mutation run found

Round 1 (two seats): no P0; five P1 (a wrong bug-history citation, a test that could not engage the switch, harness additions missing from the plan, a forgery argument that
is not constructible, the CLAUDE.md 4.6 position unstated). Round 2: no defect in the mechanism, three holes in the test spec, and the lossless alternative that became the design.
Round 3 (one seat on the delta): the unsigned item markers (above). Final mechanical seat: converged. The mutation run then found one more real gap: the two-entry shuffled test
could not see M26 because its marked entry always sorted first. Both entries are marked now.
