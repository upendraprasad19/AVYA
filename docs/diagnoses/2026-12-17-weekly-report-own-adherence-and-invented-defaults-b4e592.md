---
bug_id: b4e592
date: 2026-12-17
batch: coach-one-rule-b4
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  The weekly report told the model 'Workout days: 2/4 planned' for a user with no plan days stored, judged the week by days trained over days_per_week (so a deload week, a report taken before today's workout, or training on unplanned days read wrong, and it could exceed 100 percent), and chose the hard MIRROR tone from that number. It printed TDEE 2000, weight 70 kg, phase 1, streak 0 and 0 workouts for users with nothing stored or whose read had failed, printed 'not set kg', said the brief arrives 'Sunday at 21:00 IST' (it is made on demand; the push is 20:00), and bounded the promotion read at UTC midnight (05:30 IST). A failed exercise read was reported as a week with 0 training days.
concept: Rule 25 (coach and app use one rule), OI-592. The week's adherence and the user's stored numbers as the report states them.
sot_registry_entry: server_adherence_rule
writers:
  - { file: supabase/functions/_shared/adherence_reads.ts, method: "readAdherenceInputs (moved unchanged from getProgressSummary.ts; shared by the coach tool and the report)", line: 33 }
  - { file: supabase/functions/weekly-report/week_facts.ts, method: "weekAdherenceText / adherencePctForTone / storedNumberText / storedCountText / storedWordText / weekWorkoutLines / workoutSummaryOf (new, pure)", line: 19 }
  - { file: lib/features/train/repositories/workout_repository.dart, method: "getWorkoutAdherence (the app rule; unchanged)", line: 1150 }
readers:
  - { file: supabase/functions/weekly-report/index.ts, method_or_widget: "the adherence: workoutAdherence over the 7 IST dates, from the shared loader", line: 376 }
  - { file: supabase/functions/weekly-report/index.ts, method_or_widget: "the tone input: adherencePctForTone(adherence), null never MIRROR", line: 382 }
  - { file: supabase/functions/weekly-report/index.ts, method_or_widget: "the promotion bound: the IST start of the window", line: 398 }
  - { file: supabase/functions/weekly-report/index.ts, method_or_widget: "the response: workout_summary only for a whole exercise read", line: 740 }
  - { file: supabase/functions/weekly-report/plateau_tone.ts, method_or_widget: "toneInstructionFor takes number or null", line: 28 }
  - { file: lib/features/profile/screens/reports_screen.dart, method_or_widget: "the report card: workout tiles only when workout_summary is present (unchanged)", line: 896 }
hive_key_prefix: none
hive_key_formula: "not applicable (server reads of pushed rows)"
sync_methods: [none]
restore_methods: [none]
cloud_table: user_schedule_weeks
cloud_columns: [week_start, days]
contract_test_path: test/contracts/server_adherence_parity_test.dart
related_bugs: [4e2b7d, 7b3e9d, 4c7e1a]
recurrence: >
  Rule-25 class (the OI-538 4f inventory; memory feedback_coach_and_app_must_use_one_rule): a server text or number that differs from what the app shows. docs/diagnoses/INDEX.md searched 2026-12-17 for the symptom and the files. Known-good fix: one port or one stated fact, held to the app by a fixture or a test both sides read.
ist_handling: The window is the 7 IST dates ending today (istDatesEnding), the same for every read; the promotion bound is istDateWindow([first date]).start, the UTC instant of that IST midnight (tested: 2026-12-11 gives 2026-12-10T18:30:00.000Z).
cross_account_guard: not_applicable (pure rule or prompt text; every read stays filtered by the caller's user id).
provider_invalidations: none.
telemetry_op_types: none.
forbidden_patterns_checked: >
  The loader move changes no behaviour for the coach tool: its own tests (getProgressSummary_adherence_test.ts, getProgressSummary_test.ts, 65 tests) pass untouched and get_progress_summary_parallel_queries_test.dart still finds its pinned text. The two defaults are applied inside with ?? (a 0 the tool's tests pass survives). The byte-pinned TONE_MIRROR text is untouched; the variable keeps the name adherencePct so the shorthand pins hold; the pin of the old formula is rewritten on purpose. The profile select keeps diet_strategy last (its pin). The progress read is maybeSingle (no row is not an error); the profile read stays single. The quota read's (freeReportQuota?.used ?? 0) is a real count and stays. Old app builds: a missing workout_summary already hides the tiles (reports_screen.dart), so no app change. New prose in index.ts holds no snake_case word (server_text_snapshot_paths_test).
proposed_fix: >
  The report reads the adherence inputs through the loader it now shares with the coach tool and states workoutAdherence: 'Planned sessions completed: N of M', none planned, or unavailable; the MIRROR tone reads that rate. Every stored number is quoted, or 'not set', or 'unavailable (could not be read)'. A failed or page-cut exercise read says unavailable and sends no workout tiles. The send-time clause is removed; the promotion bound is the IST start of the window.
regression_test_planned: >
  supabase/functions/weekly-report/week_facts_test.ts (every state of every function; the bound's value; a source test that index.ts holds none of the invented defaults and is wired to the loader, the rule, the bound and the whole-read flag), supabase/functions/weekly-report/plateau_tone_test.ts (null never MIRROR, 79 MIRROR, 80 not), the existing adherence parity pair (adherence_fixture.json read by adherence_test.ts and test/contracts/server_adherence_parity_test.dart). MUTATION PROOF (self-attested, each applied once, match count 1, restored; mut_b4.py): null treated as 0 in the tone: 1 red; storedNumberText returning a default: 1; '?? 0' back on the streak line: 2; the bound back to Z midnight: 2; a page-cut read not flagged: 1; an unavailable read still returning the summary: 1; the loader's failure path returning empty maps: 4 (the coach tool's own tests); weekAdherenceText printing planned as completed: 1; a null adherence read as 0 percent: 1; the word formatter applied to a fixed text: 1. B-PASS FOLD (docs/reviews/280af781a-review.md): finding 1, the week line still printed 'Current week: 1' for a user with no progress row (reportWeekLineFor's default); it now goes through progressLines (not set / unavailable), tested behaviourally; findings 4 and 5, the format no longer invites a prior-week comparison or a sleep or festival pattern the data does not hold. Mutants: the default week kept for a missing week: 1 red; kept on a failed read: 1 red; the prior-week invitation restored: 1 red.
touched_layers_checked:
  - { tier: 1, name: client_code, status: not_applicable, evidence: "no app code change (the report card already hides the tiles for a missing summary)." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "no Hive read or write changes." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no column or table changes." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no data is migrated or rewritten." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "weekly-report, ai-proxy (it bundles the coach tool whose loader moved): deployed 2026-12-17 21:40 IST from merge 62af7ebc1 as weekly-report v60 and ai-proxy v145; live bytes read back equal to that commit (37 of 37; ai-proxy 98 of 99, the known empty type-only file), anon-bearer POST answered each module's own 401. Rollback source: v59_6a9bab1.json and v144_6a9bab1.json." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "weekly-report is called by the app, not a cron; weekly-recap-ready does not import it." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no table access changes." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret involved." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "no external service call changes." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the adherence fixture holds the app's rule and the port equal; the response shape is additive-by-omission and the app's reader was read." }
impact_analysis: >
  The report's session count and its tone follow the app's adherence; a user with nothing stored reads 'not set' instead of invented numbers; a failed read reads as unavailable instead of a zero week. No app change.
---

# Weekly report: the app's adherence, and no invented number

See the front matter.
