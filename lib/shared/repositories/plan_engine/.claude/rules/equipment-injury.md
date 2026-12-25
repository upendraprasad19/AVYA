---
paths:
  - "core_list_selector.dart"
  - "equipment_capability.dart"
  - "exercise_selector.dart"
  - "finisher_safety.dart"
  - "injury_substitutes.dart"
  - "plan_engine_flags.dart"
  - "plan_generator.dart"
  - "training_history_analyzer.dart"
  - "warmup_cooldown.dart"
---

# Equipment capability, exclusions and injuries

## V4 Pipeline (MuscleSlot Architecture)

**Safe omission (U2):** a slot whose every core row is contraindicated is dropped by `rankedPool`'s hard filter (fewer-but-safe), then the top-up asks `queryV4` with the injury exclusions; never a contraindicated pick (`injury_safe_omission_production_test.dart`). The 5-attempt cascade and its universal pool (and `disable_injury_universal_filter`) were deleted by Unit 1B-F.

**Injury vocabulary (U1/U4):** injuries must be canonical library tokens (`InjuryVocab.canonicalTokens` in `lib/core/utils/injury_vocab.dart` — ankle/elbow/hamstring/hip/knee/lower_back/neck/shoulder/wrist), NOT the legacy UI vocab. Every writer normalizes via `InjuryVocab.normalize`; `generateV4` normalizes CENTRALLY; readers use crash-safe `InjuryVocab.fromProfile`. SoT `injury_vocabulary_contract`.

**Equipment exclusion filter (⑥ B1):** (D) item-level PURE-EXCLUSION filter from the `equipment_exclusions` profile field, derived ONCE in `generateV4` (`PlanEngineFlags.equipmentExclusionsEnabled`; FLIPPED ON 2026-08-05, diagnose `e2d6b8`; kill-switch `disable_equipment_exclusions`, DEFAULT ON — the `enable_` key is retired). `EquipmentVocab.floorSanitizedExclusions` strips none/bodyweight (floor never excludable). Threaded to EVERY pick path: `rankedPool`'s hard filter, `queryV4` (the top-up), repeat pins; the `queryV4 exclusions` param is REQUIRED. `equipment_tier` filter UNTOUCHED; no-op at empty. SoT `equipment_exclusion_filter`; test `equipment_exclusion_filter_behavioral_test.dart`.

## Common pitfalls

| Pitfall | How to avoid | Source |
|---|---|---|
| **A bodyweight user is prescribed something needing equipment** | OI-89 (2026-08-28): `equipment_tier` is a CURATION hint — never key a safety check on it. The check is `EquipmentCapability.canPerform(equipment_needed, effective)`, `effective = tierItems[tier] ∪ equipment_owned − equipment_exclusions` (`EquipmentVocab.effectiveItems`). `capability` is a **required, non-defaulted** param on `pickV4` / `_pickCoreList` / `buildPinnedDays` / `topUpDays` / `_topUpVariant` (the cascade's three went with it, Unit 1B-F) — do not give it a default. `null` = DO NOT ENFORCE (flag off / Hive unreadable), NOT an empty set (`canPerform` fails CLOSED). The floor applies at EVERY tier; capability SUBSUMES queryV4's tier block (`exercise_repository.dart:458`, `capability == null`, never both). Unrecognised tier → `bodyweight`. | OI-89 + OI-144, diagnoses `f7b2c4` / `c9a7e2` / `b6f4d1` / `d3a8f5` |
| **A capability filter empties a slot instead of substituting** | Every pick path applies the capability drop itself: `rankedPool`'s hard filter, `queryV4` (the top-up) and repeat pins (`buildPinnedDays.resolve`, via `canOfferInPicker` so a `[]` custom is kept); an emptied slot is a `drop`, never a name-picked fallback (the universal pool that bypassed `queryV4` was deleted by Unit 1B-F). Proof: `universal_pool_capability_behavioral_test.dart` (pins), `bodyweight_capability_leak_test.dart`. | OI-89; B1 Task 1 `b1c4e7` |
| **A pattern satisfies the floor invariant and STILL leaves slots empty** | The invariant describes the LIBRARY; empty slots are a property of the GENERATOR over it (`pickedNames` dedups across a plan; `suitableFor` narrows further). Working number: **6–7 baseline rows per pattern**. Assert on the generator's OUTPUT, not row counts. | OI-89, wave 2 (E274–E294) |

## Tests pinning the rules here

- `test/contracts/bodyweight_capability_leak_test.dart` — ⑦ OI-89 behavioural proof on the PRODUCTION path (`pickV4`, the core-list pool), oracle reading `equipmentNeeded` off the built `PlannedExercise`, never `equipment_tier`.
- `test/contracts/equipment_tier_consistency_test.dart` — `derive(equipment_needed) == equipment_tier`, **EQUALITY on both sides** since OI-89 (it was a subset, and the tolerated over-tag side is what shipped Chin Up to bodyweight users), plus the per-pattern floor.
- The equipment `== 0` (the deleted scorecard's 606 personas since OI-89) is now the core-list gate's `canPerform` hard zero over its 1,036 personas (the 1,010 golden and 26 scorecard).
