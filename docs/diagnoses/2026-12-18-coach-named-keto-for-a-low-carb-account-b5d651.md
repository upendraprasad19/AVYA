---
bug_id: b5d651
date: 2026-12-18
batch: coach-one-rule-b5d
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  The Coach told one PRO account "You're on a Keto strategy" (2026-12-07) and "Your current strategy is Keto" (2026-12-06) while the account's strategy was Low carb. Not reproduced: the two chats are no longer in ai_coach_interactions, and every record that still exists (the cloud column and eight target-history entries from 2026-11-26 to 2026-12-16, one of them on 2026-12-07 17:32 IST) says low_carb. The cause is unproven.
concept: OI-651. CLAUDE.md rule 25, the coach and the app use one rule. The app shows the strategy by DietStrategy.label; the snapshot already carries that label (profile.diet_strategy_label) but no server text told the model to use it, so the model was free to name a strategy from what the user ate or from the numbers. The manual now says to name the strategy only by that label, and the chat proxy logs which strategy the snapshot carried.
sot_registry_entry: diet_strategy_targets
writers:
  - { file: lib/features/profile/providers/profile_provider.dart, method: "setDietStrategy / _applyDietStrategy (the Diet Plan selector's write door: one field, diet_strategy)", line: 190 }
  - { file: lib/features/profile/screens/edit_profile_screen.dart, method: "_save (updates['diet_strategy'], the same stored key)", line: 2197 }
  - { file: lib/core/services/sync/sync_profile.dart, method: "_syncUserProfile payload: dietStrategyPushEntry (the only writer of user_profile.diet_strategy)", line: 240 }
readers:
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method_or_widget: "buildAiContext: profile.diet_strategy and profile.diet_strategy_label from the effective strategy", line: 173 }
  - { file: supabase/functions/_shared/captain_manual.ts, method_or_widget: "PARITY_MANUAL_NEW.whatTheAppSends: the bullet that names the label", line: 214 }
  - { file: supabase/functions/_shared/diet_strategies.ts, method_or_widget: "snapshotStrategyLogValue: the proxy's log word", line: 48 }
  - { file: supabase/functions/ai-proxy/index.ts, method_or_widget: "the system_prompt_size log line, field snapshot_strategy", line: 1430 }
hive_key_prefix: none
hive_key_formula: "userBox['profile']['diet_strategy'] (a canonical key: balanced, low_carb, keto)"
sync_methods: [_syncUserProfile]
restore_methods: [_restoreUserProfile]
cloud_table: user_profile
cloud_columns: [diet_strategy]
contract_test_path: test/contracts/coach_strategy_label_manual_test.dart
related_bugs: [c7d4e2, b4e592, b5c599]
recurrence: >
  Not a recurrence of a fixed defect. docs/diagnoses/ searched 2026-12-18 for diet_strategy, keto and strategy label: c7d4e2 (the snapshot's numbers as the app shows them) and b4e592 (the weekly report's own strategy line) concern the strategy's numbers, b5c599 the food filter; none concerns the NAME the coach gives the strategy. The class is "a snapshot key the app sends that no server text names" (the 3d-iii path test proves a named path exists; it cannot prove a sent key is named).
ist_handling: not_applicable (no date logic).
cross_account_guard: unchanged (setDietStrategy keeps its account-changed check; the push keeps its owner checks).
provider_invalidations: none added.
telemetry_op_types: none (one field in an existing server log line; three strategy words or absent, never user text or an id).
forbidden_patterns_checked: >
  No second copy of the labels on the server: the bullet's three labels are compared with DietStrategy.values by a Dart test. The strategy passage (removed by DISABLE_DIET_STRATEGY_MANUAL_RULES) was not edited, because the OFF golden holds it. The log word is one of four fixed words; an unreadable value is never echoed. The log helper accepts any input and never throws (it sits on the chat path).
proposed_fix: >
  One bullet in the manual's "What the app sends" list (off with DISABLE_COACH_PARITY_TEXT_RULES like the rest of the list): name the strategy only by snapshot.profile.diet_strategy_label; Low carb is not Keto; a vegan on Keto keeps the label Keto. One log field snapshot_strategy in ai-proxy's size line through snapshotStrategyLogValue. A sync test that the cloud row follows the device after each strategy change. No app code changes.
regression_test_planned: >
  supabase/functions/_shared/captain_manual_strategy_label_test.ts (the bullet once, after targets_are_default, in all 8 switch variants, gone with the parity switch; the log word over 18 unreadable snapshots), test/contracts/coach_strategy_label_manual_test.dart (the bullet's labels are the app's; the proxy logs the word once inside the size line), test/contracts/diet_strategy_targets_writer_to_reader_test.dart (the snapshot carries key and label for each strategy, Balanced without PRO), test/sync/diet_strategy_push_test.dart (the pushed row after low_carb, keto, low_carb, balanced; no key with the flag off; a change fires the profile sync).
touched_layers_checked:
  - { tier: 1, name: client_code, status: verified, evidence: "no app code changed; writers and readers re-read by file and line (above); flutter analyze of the whole project clean." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "diet_strategy_push_test.dart: setDietStrategy stores the canonical key, read back from UserRepository before each push." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "no schema change; user_profile.diet_strategy exists (migration 179)." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "read-only SELECTs 2026-12-18: the reported account's user_profile.diet_strategy is low_carb; its target_history holds low_carb entries on 11-26, 12-01, 12-07 17:32, 12-09, 12-11, 12-12, 12-14, 12-16 and no keto entry; ai_coach_interactions no longer holds the 12-06 / 12-07 chats; coach_memory holds no keto text." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "ai-proxy deployed 2026-12-18 09:22 IST as v149 from the merge commit 8bb1457c2 (a throwaway clone): before it the live files equalled f23fb686c (v148), after it they equal 8bb1457c2 and differ from f23fb686c (101 files read back); an anon-bearer POST got the module's own 401, so it booted. Rollback source: main at f23fb686c (v148). weekly-report bundles the manual but has no snapshot; it is not redeployed and its live copy lacks the bullet until its next deploy, which changes nothing it says." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "no cron function reads the changed text with a snapshot." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no table access changes." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: verified, evidence: "no new secret or switch; the bullet follows the existing DISABLE_COACH_PARITY_TEXT_RULES." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "the Gemini request gains one manual line (about 450 characters)." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "server_text_snapshot_paths_test.dart resolves snapshot.profile.diet_strategy_label and snapshot.profile.diet_strategy against the app's own snapshot and now asserts the label's value; coach_strategy_label_manual_test.dart compares the bullet's labels with the enum." }
impact_analysis: >
  COACH: the model is told the one name to use for the strategy. It can still disobey; the log field then shows what it was sent. APP: nothing changes. WEEKLY REPORT: states the strategy in its own line (weeklyReportDietStrategyLine), unchanged. With DISABLE_COACH_PARITY_TEXT_RULES on, the manual is byte-identical to the pre-3d-iii golden. OI-651 stays OPEN: its done-when asks for the device value and an explanation, and neither can be had from the records that remain.
---

# The Coach said Keto to an account whose strategy is Low carb

See the front matter. Plan: `docs/plans/coach-one-rule-batch5.md` (PR 3b, plan v3; review round 1 not converged, round 2 converged).

## What the records say

- Cloud `user_profile.diet_strategy` of the account: `low_carb`.
- `target_history`: eight entries, all `low_carb`, none `keto`. `TargetHistoryService.reconcile` writes an entry only when the effective targets differ from the last one, so no device that pushed its list ever held an effective Keto with PRO known.
- That does not prove the model was never sent Keto: a second device holding Keto locally that never pushed its list, or the chat of 12-07 before the 17:32 entry, would leave no cloud trace. Neither supported nor excluded.
- The two chats are gone, so what the model was sent and what it answered cannot be re-read.

## What was ruled out by reading the code

The snapshot builder reads the profile from Hive, applies PRO and the flag (`resolveNutritionTargets`), and sends key and label of the effective strategy: Low carb gives `low_carb` / `Low carb`; a free or lapsed user gives Balanced; a flag-off build sends no key. No Edge Function writes the column. `suggestMeal` reads the cloud column and would have said Low carb. `diet_strategy_label` was named by no server text. The manual's "Older values" line (`captain_manual.ts:498`: keto or low_carb as OLD food-type values meaning non_veg) is the one other place the model reads both words; it is about the food type and says the strategy is a separate field; it is unchanged.

So the plausible cause is the model naming a strategy itself (a Low carb user's meals and carb target look like Keto to it). Plausible, not proven.

## What changed

1. The manual bullet (front matter). The ON golden `parity_texts_on_3d_iii.json` was regenerated; its only change is that bullet (checked key by key). The OFF golden does not move.
2. `snapshot_strategy=<balanced|low_carb|keto|absent>` in the proxy's size log line.
3. The tests above. The OI's "a test that the cloud copy follows the device" did not exist (there was a source pin and a pure test of the push entry); `test/sync/diet_strategy_push_test.dart` is it.

Edit Profile's write (`edit_profile_screen.dart:2197`) stores the same key the push reads; it is not separately driven by the new sync test.

## Mutation proof (rule 21)

Sixteen mutants, each confirmed applied, run against the two Deno files and the four Dart files:

| mutant | reddened |
|---|---|
| bullet removed | 2 Deno, 2 Dart |
| bullet moved to the list's end | 2 Deno (place test, ON golden) |
| "Low-carb" in the bullet | 2 Deno, 1 Dart |
| a fourth word (Paleo) | 2 Deno, 1 Dart |
| the bullet names only the key | 2 Deno, 2 Dart |
| the app's label changed to "Low Carb" | 2 Dart, 0 Deno (the app side moved; the Dart test is the one that reads both) |
| push entry dropped from the payload | 2 Dart (the new sync test and the old presence pin) |
| push entry sent with the flag off | 2 Dart |
| log helper echoes the raw value | 2 Deno |
| log helper reads a non-string as balanced | 1 Deno |
| log helper without the profile guard (throws on null) | 1 Deno |
| proxy does not log the field | 1 Dart |
| proxy logs it in a second line | 1 Dart |
| snapshot label sends the key | 4 Dart |
| snapshot label from the STORED strategy (ignores a lapsed PRO) | 1 Dart: only the new test (the first form of this mutant did not compile and was redone) |
| log helper without its array check on the snapshot, or on the profile | none: both equivalent (an array has no `profile` and no `diet_strategy`, so the next check answers absent); the checks stay as a statement of intent |

## B-pass (docs/reviews/0e87c4b24-review.md, an independent seat after green CI)

No P0 or P1; one P2 and three P3, all fixed in the fix commit:

1. The sync test called the push by hand and never observed the trigger. It now counts the profile sync's fire at `ProfileWriteService.debugOnFireSync`: one per real change, none for an unchanged value. The seat's mutant (the fire removed from `patchProfile`) is red now.
2. A vegan on Keto: `suggestMeal`'s note says "Diet strategy: Low carb" for them. The bullet now says such a note names the plan, not the strategy.
3. The weekly report bundles the manual and has no snapshot. The bullet now says "a snapshot without the key = Balanced" and that with no snapshot at all the strategy is the one the prompt's own Diet strategy line names.
4. The proxy pin tied the call to a line, not to the size line's own template literal. It is one anchored pattern now; the seat's mutant (a second console.log on the same line) is red.

The bullet as served: "- snapshot.profile.diet_strategy_label (chat snapshot): the user's diet strategy as the app shows it: Balanced, Low carb or Keto (snapshot.profile.diet_strategy is the same value as a key; a snapshot without the key = Balanced). Name the strategy only with this label; Low carb is not Keto, so never tell a Low carb user they are on Keto, whatever they eat. A vegan on Keto keeps the label Keto while the plan is a Low carb plan (a tool note that says Low carb for them names the plan, not the strategy); snapshot.daily_targets stays the Keto split. Where there is no snapshot at all (a report), the strategy is the one the prompt's own Diet strategy line names."

## Open

OI-651 stays open, blocked on the next report. The founder may close it as a one-off.
