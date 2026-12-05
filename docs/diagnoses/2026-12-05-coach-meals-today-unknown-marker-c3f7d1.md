---
bug_id: c3f7d1
date: 2026-12-05
batch: coach-unknown-marker
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  Programme step 6d-iii (OI-587, the third unit of 6d; founder decision 1 of 2026-12-01: "a blank value is shown as
  unknown, never as zero"). Steps 6d-i and 6d-ii made a logged entry remember which values were unknown and carried the
  marker to the other device, but the AI Coach read the day's meals from `AiSnapshotBuilder._getMealsToday`, which builds each
  `meals_today` row from `total_calories`, `total_protein`, `total_carbs` and `total_fat` only. A meal logged with a blank
  protein reached the prompt as `protein_g: 0` (or, in a mixed meal, as the known foods' sum), so the coach could say "you
  had no protein in that meal" about a value the user never entered, while the app's own screens show it as unknown.
concept: >
  Bug class 2.190 (a marker stored where a reader drops it), third and last instance: the READER class. 6d-i fixed the
  writers and copiers, 6d-ii the sync copiers, 6d-iii the one reader that states the day's numbers to a model.
sot_registry_entry: nutrition_logged_unknown
writers:
  - { file: lib/core/services/nutrition_write_service.dart, method: "logMeal sets the ENTRY key `unknown_fields` through withEntryUnknown (entryUnknownOf, the union of the items); editLog clears a stated field from the ENTRY key only (_applyStatedFields)", line: 166 }
  - { file: lib/core/services/logged_unknown_rules.dart, method: "kEntryUnknownKey ('unknown_fields') and normalizeUnknownFields: the one key name and the one reading of it", line: 18 }
readers:
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method_or_widget: "_getMealsToday — the coach snapshot's meals_today rows; now reads the ENTRY key through normalizeUnknownFields and adds `unknown_fields` to the row only when non-empty", line: 925 }
  - { file: supabase/functions/_shared/captain_manual.ts, method_or_widget: "PARITY_MANUAL_NEW.unknownValues in the Today's nutrition section — the one sentence that says the number leaves an unknown value out (served by ai-proxy only)", line: 204 }
hive_key_prefix: nlog_
hive_key_formula: "unchanged (nlog_<IST date>_<slot>_<8 hex>[_n]); the snapshot reads rows through NutritionReadService.loggedRowsForDate."
sync_methods: []
restore_methods: [a restored row holds the same `unknown_fields` key (6d-i legacy merge derives it, 6d-ii toLocalEntries writes it), so the snapshot reads it the same way]
cloud_table: none (the snapshot is built on the device; the server only stringifies it into the prompt, sanitizeJsonForPrompt)
cloud_columns: "none added."
contract_test_path: test/contracts/coach_meals_today_unknown_marker_test.dart
related_bugs: [d6e1a9, 5d8e2a, ec6f6c, 4cb58f, 4f9b2e]
recurrence: >
  Recurrence of 2.190 (d6e1a9, 5d8e2a): the same class (a stored marker that a reader never learned), the known-good fix (read
  the one key through the one normaliser, pin the round trip). `ec6f6c` (coach meal parity, 2026-11-12) built `meals_today`
  as the card's rows; `4cb58f` and `4f9b2e` fixed the coach's meal names and totals. None of them carried a marker because
  none existed; this is the first coach reader of one, so it is a recurrence of the CLASS, not of a coach bug.
ist_handling: not_applicable — the day is the IST day the builder already uses (`nowWall()`, loggedRowsForDate); no date key is read or written here.
cross_account_guard: not_applicable — a read-only change to a snapshot built from the signed-in user's own box; no Hive write.
provider_invalidations: "None (read only)."
telemetry_op_types: "None added."
forbidden_patterns_checked: >
  No Supabase or Hive call from a widget; no new box or key; no migration; no live write; no Edge Function DEPLOY in this
  step (the manual change is code only until the founder's own go). The key is absent when no meal is marked, so the snapshot of a
  day with no marked meal is byte-identical to before (pinned with an exact literal). The row reads the ENTRY key and never the items:
  an Edit Macros that states a value clears the entry key on purpose while the items keep their mark (pinned).
proposed_fix: >
  Client: `_getMealsToday` adds `unknown_fields` (the normalised entry set) to a row only when non-empty. Server: one manual sentence,
  `PARITY_MANUAL_NEW.unknownValues`, a pure-addition parity pair (OFF text empty, so `DISABLE_COACH_PARITY_TEXT_RULES` restores the
  pre-6d-iii bytes), telling the model a row that carries `unknown_fields` counts only the foods with a known value (0 when none has it),
  never to quote it as a measured amount, and, WHEN a row carries the key, that today_nutrition and the slot totals leave that value out the same way, so today's total of it
  may be higher than shown; the tool answers for past dates (a day's totals and its status) carry no marker, so the sentence tells the model not to add the caveat to them (B-pass seat 2, P2-1 and P2-2: the first
  draft hedged every total unconditionally, which the model could not act on for a tool answer). Each of these sums the same stored 0 the app's own totals sum (6d-i: "the day total is by design"), so coach and app agree and
  nothing is filed under rule 25 as a difference. The slot totals, `today_nutrition` and `nutrition_trend_7d` gain no key.
regression_test_planned: >
  test/contracts/coach_meals_today_unknown_marker_test.dart (10 tests, real Hive, the snapshot through buildAiContext; the tenth pins the split case of impact (7)), supabase/functions/_shared/captain_manual_unknown_values_test.ts (5 tests: the pair, the position, the hard-coded phrases, OFF, the
  older-switch passages), the whole-text goldens in parity_text_rules_test.ts (pair count 16; the ON golden gains exactly one key; the OFF golden is untouched),
  weekly-report/index_test.ts (the report never reads meals_today), test/contracts/server_text_snapshot_paths_test.dart (the fixture seeds a marked LUNCH:
  `_resolve` descends into the FIRST meals_today element, and lunch is the first slot the fixture seeds; 20 tests green, the 8500-character base cap holds),
  test/contracts/coach_one_rule_registry_test.dart (the new `fn:ai-proxy` row, 32 tests).
  ROW ORDER (measured by the plan reviewers): `loggedRowsForDate` walks the nutrition box in KEY order, not insertion order, so the test finds rows by name and the
  one order-dependent case (the leak mutant) logs the marked meal first and known meals of the SAME name and quantity after it (keys base, base_2, base_3) and asserts that order as a precondition.
  MUTATION PROOF (SELF-ATTESTED; the helper scripts live in the session scratchpad): 18 mutants (M9b and M17 were added after the B-pass reworded the sentence: deleting the scoped caveat, or the clause that keeps it off the tool answers, reddens the phrase test and the ON golden), each applied once with its match count asserted to be exactly 1,
  the file restored from a backup copy after each run (`diff` against the backup empty at the end). Client: M1 drop the row key (7 of 9 tests red), M2 emit it for an empty list
  (5 red: the exact-map and known-only tests), M3 a normaliser that filters but skips sort and dedupe (red only through the hand-written non-canonical rows and the builder pin),
  M6 rename the row key (3 red), M12 drop the key for the snack slot only (red through the per-slot test, which has a `snacks` meal and a typeless row), M13 read the items instead
  of the entry key (red through the edited-then-stated meal), M14 hoist the list so a marked row leaks to the next row (red ONLY through the leak test), M4/M16 mark the slot map (red through the
  exact slot key set), M5 mark today_nutrition (FIRST run survived: the test compared the day with itself before and after seeding a marked meal, so a key added to both passed; it now
  compares an absolute literal key set and M5 is red). Server: M7 empty the sentence (7 red), M8 delete "Never quote it as a measured amount" (2 red: the hard-coded phrase test and the ON golden),
  M9 delete "may be higher" (2 red), M10 move the placeholder before the PAST-dates paragraph with the literal newlines kept (the OFF golden stays GREEN, as the reviewers computed;
  only the ON order test reddens: the first attempt at this mutant dropped a newline and reddened the OFF golden for the wrong reason, and was redone), M11 a non-empty `old` (4 red), M15 delete the `old` key (4 red).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "_getMealsToday reads the entry key through the one normaliser; 16 mutants red; the 12 other test files that read ai_snapshot_builder.dart (snapshot contract, budget trim, numbers, trim, keys, purchase inventory, IST clock) green together (217 tests)." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "real-Hive tests: the row key is read from the stored nlog row; a hand-written legacy value (a string, numbers, an unknown name, a non-canonical duplicate list) reads as the sync reads it; no write." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no schema or column involved: the snapshot is built on the device." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "captain_manual.ts and parity_text_legacy.ts change in the repo only; ai-proxy is NOT redeployed (the founder's own go), so live ai-proxy serves the old manual until then, which is harmless: an app build that sends the new row key to an old manual shows the model a list of nutrient names with no sentence. Only ai-proxy and weekly-report import the manual; ai-media-proxy imports parity_text_legacy.ts for isChatSuffixDisabled only and reads no manual." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "trace: logMeal(FoodItem(unknown: [protein])) writes unknown_fields on the nlog row, loggedRowsForDate returns the row, _getMealsToday adds the key, sanitizeJsonForPrompt stringifies it, the manual sentence names snapshot.meals_today[].items[].unknown_fields; the Dart test reads the manual's literal and asserts it contains kEntryUnknownKey, so a rename of either side fails a test." }
impact_analysis: >
  (1) Rollback honesty (CLAUDE.md 4.6): the row key has no client switch. The creation switch `disable_logged_unknown_marker` gates CREATION only,
  so with it engaged the snapshot still carries the key for every stored marked row (by design: stored markers keep displaying and syncing); the old client
  path ("the key is absent") is reachable by reverting the merge. The key is inert for a server without the sentence. Audience: pre-launch testing accounts only (CLAUDE.md 1).
  The server half has the parity switch, but `DISABLE_COACH_PARITY_TEXT_RULES=true` reverts EVERY 3d-iii parity text, including the price and rank pairs (its OFF price text names fixed rupee
  figures and `snapshot.usage`, which contradicts the play_billing and none purchase modes), so the narrow rollback is redeploying the previous ai-proxy payload from `backups/edge_function_payloads/ai-proxy`.
  (2) weekly-report bundles the manual (+~480 characters) and is inert (no snapshot; pinned: the report never reads `meals_today`); its deployed bundle differs from the repo until its next deploy, and
  ai-media-proxy likewise (bytes only): both ledgered `verified_clean` (the founder need not give a go for a no-op).
  (3) The tools (`getNutritionHistory`, `getProgressSummary`) and `nutrition_trend_7d` name no unknown days: they sum stored numbers and judge a day's STATUS (onTarget, lowProtein, under, over) on those totals, as the app's own History does, so a tool that named unknown days would state something the app does not show.
  The sentence tells the model to add the caveat to today's totals only when a row carries the key, and not to a past-date tool answer (no marker reaches it). Server-side the marker is available as `u` / `ui` since 6d-ii, but no server reader exists and none is needed under rule 25.
  A day whose protein is all unknown can read `lowProtein` in History and in the tool: the same stored 0, the same judgement, a stated limit and not a difference.
  (4) Size: the marked row adds about 28 characters; `meals_today` is in `trimKeepKeys` (never trimmed), and the fixture's whole snapshot stays under the 8500-character cap.
  (5) The unit field is step 7; the switch removal is OI-617.
  (6) STALE ENTRY KEY, conservative direction (B-pass seat 2 P3): `appendItemsToMeal` and `editLog(items:)` write the entry key as the union of what the entry already held and its items (6d-i), so removing the unknown food through such a path leaves the key and the coach says "may be higher" for a meal that is complete. 6d-i's design, not introduced here; the Edit Macros sheet reads the same key.
  (7) A SPLIT RE-MARKS (B-pass seat 1 P2): `splitMealRows` gives each row what ITS items remember (6d-i), and the stored totals are allocated, so after Edit Macros states a protein (which cleared only the entry key) and the entry is split, the row that kept the allocation can carry the key again while its number is the user's own. The coach reads the SAME stored key the app reads, so coach and app agree; pinned as a stated property by the tenth test (each coach row equals the stored entry key of its row). Changing `splitMealRows` would change 6d-i's reviewed split semantics, not this reader.
  Device check, added to the programme's end list: with a meal logged from an own food with a blank protein, ask the coach about today's protein: it must say the number counts only the foods with a known value and may be higher, never "no protein"
  (needs the `ai-proxy` deploy and the app build that sends the key).
---

# The coach reads a logged meal's unknown marker (programme step 6d-iii)

## Writer / reader map

See the front matter. Before: the marker lived on the local row (6d-i) and travelled (6d-ii), but `_getMealsToday` built each `meals_today` row from four totals
and the manual said nothing about an unknown value. After: the row carries `unknown_fields` when its entry remembers one, and one manual sentence says what that means.

## Why the ENTRY key and why the totals stay unmarked

An Edit Macros that states a value clears that field from the ENTRY key only (the per-food split of a stated total is unknowable), so the entry key is the
statement "this number still leaves a value out"; reading the items would keep calling a stated total unknown. The slot totals, `today_nutrition` and the trend
are sums of the same stored numbers the app's own screens and History total (6d-i: the day total counts an unknown as 0 by design), so marking them would make the
coach say something the app does not; the sentence says they leave unknown values out and a total may be higher.

## The fixture lesson (6d-ii again)

Two of the plan's fixture instructions were wrong until the reviewers measured them: a Hive box iterates in KEY order, so "a known meal after a marked one" cannot be left to
logging order (same name and quantity gives base, base_2, base_3); and a key-set comparison of a day with itself passes a mutant that adds the key to both sides (M5 survived the
first version of the test). Both are now pinned as preconditions or absolute literals.
