---
bug_id: d4f604
date: 2026-12-17
batch: coach-one-rule-b3f2
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  After part 1 the coach's logSet tool and Train shared one rule, but the coach's own doors on the device did not: the Log workout sheet confirmed any numbers that parse (61 to 999 reps, 501 kg and more, up to 99 sets), the dispatcher checked only for nulls, and the tag draft had no bound. The coach tools refused a 1 or 2 character name that the app accepts, and trimmed with JS trim where the app uses Dart trim. The photo prompt told the model that cardio is logged as "time/distance" while the draft saves minutes only.
concept: Rule 25 (coach and app use one rule), OI-604 (part 2 of 2). The bounds of a logged set at the coach's device doors, the name of a new custom exercise or template, and the logging types the tag draft saves.
sot_registry_entry: train_number_field_bounds
writers:
  - { file: lib/features/train/services/log_exercise_logic.dart, method: "logSetBoundsError (the ONE app rule of a logged set, from part 1; unchanged)", line: 128 }
  - { file: lib/core/services/custom_exercise_rules.dart, method: "customNameError / kCustomNameMax (new, the ONE name rule)", line: 40 }
  - { file: supabase/functions/_shared/custom_name_rules.ts, method: "customNameError (new, the server port over dartTrim)", line: 14 }
  - { file: supabase/functions/_shared/write_claim_prompt.ts, method: "DRAFT_TYPES_SENTENCE_NEW / DRAFT_CARDIO_EXAMPLE_NEW (the prompt text under the parity-text opt-in)", line: 128 }
readers:
  - { file: lib/features/ai_coach/widgets/log_workout_sheet.dart, method_or_widget: "_ExerciseCapture.boundsError and the line above LOG WORKOUT", line: 62 }
  - { file: lib/features/ai_coach/services/tool_dispatcher.dart, method_or_widget: "_executeLogSet refuses with the rule message, nothing written", line: 396 }
  - { file: lib/features/ai_coach/services/conversational_log_handler.dart, method_or_widget: "draftBoundsError, used by submitWorkoutDraft (a failed index)", line: 323 }
  - { file: lib/features/ai_coach/widgets/workout_log_confirm_card.dart, method_or_widget: "_ExerciseRow._badSet shows the set and the rule before CONFIRM", line: 511 }
  - { file: lib/features/train/repositories/workout_repository.dart, method_or_widget: "createCustomExercise and createTemplate call customNameError", line: 1360 }
  - { file: lib/features/train/widgets/create_custom_exercise_sheet.dart, method_or_widget: "_saveOnce calls customNameError on a create", line: 383 }
  - { file: lib/features/train/screens/template_builder_screen.dart, method_or_widget: "_saveTemplate and the name field call templateBuilderNameError / templateBuilderNameMaxLength (lib/core/services/template_names.dart: a create or a rename; the limit only when the opening name fits)", line: 385 }
  - { file: supabase/functions/_shared/tools/workout/createCustomExercise.ts, method_or_widget: "the name field superRefine calls the port", line: 8 }
  - { file: supabase/functions/_shared/tools/plan/createCustomTemplate.ts, method_or_widget: "the name field superRefine calls the port; day names use dartTrim", line: 39 }
hive_key_prefix: exlog_
hive_key_formula: "exlog_<IST date>_<name hash> (written by WorkoutWriteService.logExercise, unchanged: it keeps floors only); custom_exercise_<ms> and template rows keep their shapes"
sync_methods: [none]
restore_methods: [none]
cloud_table: workout_log_exercises
cloud_columns: [reps_completed, weight_kg]
contract_test_path: test/contracts/coach_log_set_bounds_doors_test.dart
related_bugs: [c3f604, 5c9e1a, 9b4f2e, 7b3d9e]
recurrence: >
  Rule-25 class (the OI-538 4f inventory; memory feedback_coach_and_app_must_use_one_rule): a second copy of an app rule on the server, and here also doors on the device that held no rule. Part 2 of c3f604, not a recurrence of an earlier bug (docs/diagnoses/INDEX.md searched 2026-12-17). Known-good fix: one rule, one port, held together by a fixture both sides read.
ist_handling: not_applicable (no date).
cross_account_guard: not_applicable (pure rules and prompt text; no per-user write path changes).
provider_invalidations: none.
telemetry_op_types: none.
forbidden_patterns_checked: >
  The writer logExercise keeps floors only (restore, edit and heal paths write through it). The draft helper applies UPPER bounds only and passes reps and weight only when above 0, so a weight-only set and a blank row plus a good set still save, and a negative value keeps the card's existing text (workout_log_confirm_card_saved_signal_test pins it). The draft runs the rule with a NULL type (the model's label is not what the writer stores under), so no label can skip the bounds; stated: a set carrying reps above 60 or a weight above 500 kg is refused whatever its label. The sheet and the dispatcher both call the rule with a NULL type, so the sheet never confirms what the dispatcher refuses. The Template Builder checks the length on a create or a rename only, and sets the field limit only when the opening name fits, so a stored coach-made name longer than 60 is neither refused nor cut. Tool text mechanism: the tool file holds the ON text ("1-60 chars") and PARITY_TOOL_OLD maps it back under DISABLE_COACH_PARITY_TEXT_RULES (the plan worded this the other way round; the mechanism is the table's own, the served texts are as planned). zodToGemini unwraps ZodEffects and emits no field min/max, so the declarations differ only by that description (parity_text_rules_test.ts: OFF equals the frozen golden byte for byte). The frozen pre goldens are untouched; the reviewed ON golden gains the one new entry. The create sheet used to return silently on a blank name; it now shows the rule's message (test/features/train/custom_exercise_sheet_bounds_test.dart, whose older case expected silence and failed on the PR's first CI run: rewritten to the stated behaviour, plus a spaces-only and a one-character case; the mutant removing the sheet's check reddens 2 tests).
proposed_fix: >
  The coach Log workout sheet, the dispatcher's log_set branch and the tag draft (submit and card) call logSetBoundsError. One name rule customNameError for the repository writers, the create sheet, the Template Builder and, through a port over dartTrim, both coach tools; the template tool's day-name trims become dartTrim. Under the existing parity-text opt-in both tag-instruction builders say "cardio (minutes)" and the example drops its distance. The server's own numbers become own: rows with the reason (plan docs/plans/coach-one-rule-batch3.md, Unit F step 6). OI-604 closes.
regression_test_planned: >
  test/contracts/coach_log_set_bounds_doors_test.dart (the draft helper, the dispatcher with real Hive and the real writer, the repository name doors); test/ai_coach/coach_draft_bounds_behavioral_test.dart (the card text, the failed index, the edit that saves); test/widgets/log_workout_sheet_completed_day_test.dart (the sheet line and button, an empty box, a prefill past the rule); test/contracts/custom_name_parity_test.dart and supabase/functions/_shared/custom_name_rules_test.ts over supabase/functions/_shared/testdata/custom_name_fixture.json (the rule, the port, both tools' real schemas, the builder's pure check); test/train/template_builder_name_guard_test.dart (the builder); test/contracts/draft_logging_types_parity_test.dart and supabase/functions/_shared/water_sizes_test.ts over draft_logging_types_fixture.json; supabase/functions/_shared/parity_text_rules_test.ts (27 pairs). MUTATION PROOF (self-attested; each mutant applied once with its match count confirmed, run, restored; no compile error counted): 37 mutants; 35 red, 2 equivalent. Sheet (5): a type that skips the rule (2 red), the button ignoring the rule (2), the line not shown (2), the line without the exercise name (2), an error on an incomplete row (1). Dispatcher (2): the check removed (1), the set count dropped (1). Draft (9): the submit loop's check dropped (2), the count fed exercise.sets (1), the raw type passed (1), reps 0 passed (1), a negative weight passed (1), the count skipped (1), the card's per-set branch dropped (2), the card's count line dropped (1); "blank rows not skipped in the helper" is EQUIVALENT (a blank row passes no reps and no weight, so the rule returns null). Names, app (8): max 61 (5), no trim (3), a create opened with a name not checked (1), an unchanged long name refused (1), the builder's check removed (1), the field limit always 60 (1), each repository check removed (1 and 1). Names, server (7): JS trim in the port (2), max 61 (3), each tool's refine neutered (1 and 1), the template tool given the exercise wording (1), the day name back to JS trim (1); "the day key back to JS trim" is EQUIVALENT (the shown name is already Dart-trimmed and the whitespace collapse cannot put U+0085 at an end). Prompt (5): the media builder skipping the swap (1), the chat builder skipping it (1), the example keeping its distance (1), the new sentence naming distance (2), the swap applied without the opt-in (2). Tool text pair (1): the OFF text equal to the ON text (4). The first run exposed two tests of this batch that could not fail (the day-name test used an invalid exercise, so the schema refused it for another reason; the schema test did not assert that an accepted name is accepted): both were tightened with control cases and the message asserted, then their mutants reddened. B-PASS dd7ec5413 FOLD (review docs/reviews/dd7ec5413-review.md, 5 findings, no P0/P1): the rule and its port gained the lower bound of 1 set (0 sets passed the sheet and was refused by the writer in its own words); the draft helper runs the rule with a null type (the writer resolves the type from the library, not from the model's label, so a set labelled timed on a weight exercise was stored with 900 kg); CONFIRM is enabled only when one exercise would be written; a registry row for the chat prompt; the pre-existing cardio distance gap is OI-694. Eight more mutants, each applied once (match count 1), run and restored, each red: the Dart lower bound dropped (5), the TS lower bound dropped (3), the timed label trusted again (1), a count of 0 checked (1), the confirmable predicate ignoring the bounds (1), the card back on the old check (1), the edit sheet refusing a changed 0 (1), the create sheet's check removed (2).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "the sheet, the dispatcher, the draft helper and card, the name rule and its four app doors; whole-project analyze clean." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "no stored shape changes; a refused log writes no exlog row (dispatcher and draft tests read the box); a stored long template name still saves." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no column or table changes." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no data is migrated or rewritten." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "deployed 2026-12-17 19:10 IST from the merge commit 6a9bab15c (PR #551): ai-proxy v144, ai-media-proxy v48, weekly-report v59 (every function whose bundle holds a changed file; weekly-report only carries the tool-text tables); the live files equal the merge commit file for file and each function answers its own 401 to an anon bearer. Rollback points: ai-proxy v143 (81db3a830), ai-media-proxy v47 and weekly-report v58 (71ba3feb7), each confirmed live before the deploy." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "no cron job reads this." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no table access changes." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret involved." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "no external service call changes." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "two fixtures read by a Deno and a Dart test each: the name rule (through both tools' real schemas) and the draft's logging types (against the served prompt sentence)." }
impact_analysis: >
  The coach's Log workout sheet now refuses reps outside 1 to 60, a weight above 500 kg and more than 20 sets, and says why; a coach tag draft with such a set is not written until the user edits it. A coach-made exercise or template may have a 1 or 2 character name, as in the app. The Template Builder refuses a new name longer than 60 characters and words a blank name as "Template name cannot be empty.". Nothing stored changes. An old app build keeps its own doors as they were.
---

# The coach's device doors and names use the app's rules (OI-604, part 2)

See the front matter.
