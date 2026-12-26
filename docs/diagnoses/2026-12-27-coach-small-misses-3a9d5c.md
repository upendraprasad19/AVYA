---
bug_id: 3a9d5c
date: 2026-12-27
batch: coach-small-misses (OI-767)
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  The coach gives its own advice while the app's suggestion on that very thing is open, does not name the Captain's Log after NOT NOW, answers a plain "ok forget it" with "I cannot delete", and opens the injury card when asked to forget a knee pain. Seen live on 2026-12-26 with throwaway accounts.
concept: What the coach's texts about the open suggestion, about forgetting and about the injury tool say, OI-767.
sot_registry_entry: "not_applicable: a rule for the text of a reply, no stored value (as d765a1)."
writers:
  - { file: supabase/functions/_shared/captains_log_prompt.ts, method: "OPEN_SUGGESTION_ADDENDUM", line: 80 }
  - { file: supabase/functions/_shared/captains_log_prompt.ts, method: "NO_OPEN_SUGGESTION_ADDENDUM", line: 94 }
  - { file: supabase/functions/_shared/forget_rule.ts, method: "FORGET_RULE", line: 10 }
  - { file: supabase/functions/_shared/tools/workout/modifyWorkoutForInjury.ts, method: "description", line: 39 }
  - { file: supabase/functions/_shared/crisis_line.ts, method: "ABOUT_WHAT_WAS_SAID", line: 86 }
readers:
  - { file: supabase/functions/ai-proxy/index.ts, method_or_widget: "systemPrompt += forgetRule()", line: 1465 }
hive_key_prefix: null
hive_key_formula: null
sync_methods: []
restore_methods: []
cloud_table: null
cloud_columns: []
contract_test_path: supabase/functions/_shared/forget_rule_test.ts
related_bugs: [d765a1, b83d17]
recurrence: >
  d765a1 rewrote the same two texts the day before; these four are what its own second round left. b83d17 changed the injury tool's text on which exercises it swaps, not on when it is used.
ist_handling: "not_applicable (no date)."
cross_account_guard: "not_applicable (one prompt)."
provider_invalidations: none.
telemetry_op_types: none.
forbidden_patterns_checked: >
  No tool is taken away and no code decides which tool is called: a new injury opens the tool as before. Only the safety net goes by words, and it only adds a helpline.
proposed_fix: >
  Four sentences, and the safety net knows the new ways of a plain no: the question after NOT NOW, the question on the very thing the card is about, how to tell a plain "forget it", and when the injury tool is not meant.
regression_test_planned: >
  supabase/functions/_shared/forget_rule_test.ts, captains_log_prompt_test.ts, parity_text_rules_test.ts; the model itself live, ten times each before and after the deploy.
touched_layers_checked:
  - { tier: 1, name: client_code, status: not_applicable, evidence: "no app code changes." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "none involved." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "none involved." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no row is changed." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "in the code; live with the next deploy of ai-proxy, which needs the founder's go." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none involved." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none involved." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no new switch; the three that exist still take the texts away (the injury sentence only together with the other tool texts); the net's new words go only with the whole net or with the version before." }
  - { tier: 11, name: external_services, status: verified, evidence: "44 answers of the live model read on 2026-12-26 (the fault). Whether the new texts hold is read after the deploy; OI-767 stays open until then." }
  - { tier: 12, name: client_to_server_contract, status: not_applicable, evidence: "request and reply keep their shape." }
impact_analysis: >
  Every user of the text chat; nobody was told anything false or harmful.
---

# The coach's smaller misses

See the front matter and `docs/plans/coach-small-misses.md`.

## Breaks after the second plan review

On a copy, over `crisis_line_test.ts` and `forget_rule_test.ts` (20 tests, green without a break); each turned one test red: `nvm` unknown; the polite Latin forms unknown; `nhi` and `nai` unknown; "skip it" anywhere in a sentence; "leave it" only at the end of a message; the Hindi words inside others; the polite Hindi forms unknown; the line for training or food only (a wording that round 2 took back); what else is asked is not answered.

## Breaks after the code review

The same two files (20 tests, green without a break), ten breaks, each one test red: the Hindi full stop counts as a letter (after "rahne do", after "chhodo"); no look at the next letter; a picture is no end of "leave it", or of "delete that"; blanks as they are written; a bare word about harm needs "forget" itself; `rahne`, `chhodie` and `bhai` unknown.
