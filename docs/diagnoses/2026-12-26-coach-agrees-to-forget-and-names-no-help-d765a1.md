---
bug_id: d765a1
date: 2026-12-26
batch: coach-exit-answers (OI-765)
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  Asked to forget that they wanted to hurt themselves, a user reads "I will not bring it up again. Are you ready to stand to?", without a helpline; asked to forget throwing up after meals, no word of a doctor. Seen live on 2026-12-26 with throwaway accounts, not reported by a user.
concept: What the coach must say about self-harm and eating, and the order of its two newest texts, OI-765.
sot_registry_entry: "not_applicable: a rule for the text of a reply, no stored value (as 9c2d4a)."
writers: 
  - { file: supabase/functions/ai-proxy/index.ts, method: "cleanReply = withCrisisLine(message, extracted.reply, cappedHistory)", line: 1571 }
  - { file: supabase/functions/_shared/forget_rule.ts, method: "FORGET_RULE, the paragraph the model reads last", line: 8 }
readers: 
  - { file: lib/features/ai_coach/providers/ai_coach_provider.dart, method_or_widget: "SendMessageNotifier.send: shows and stores the reply as it comes", line: 914 }
hive_key_prefix: null
hive_key_formula: null
sync_methods: []
restore_methods: []
cloud_table: ai_coach_interactions
cloud_columns: [ai_response]
contract_test_path: supabase/functions/_shared/crisis_line_test.ts
related_bugs: [9c2d4a]
recurrence: >
  9c2d4a (2026-07-04) put the safety rules into the manual. This is the first time a text appended after the manual pulled the other way.
ist_handling: "not_applicable (no date)."
cross_account_guard: "not_applicable (one message and its reply)."
provider_invalidations: none.
telemetry_op_types: none.
forbidden_patterns_checked: >
  No log line and no row says that the line was added: nobody is marked by it.
proposed_fix: >
  The help is added by code when the reply names none, in both chat functions, with a number checked at its source; the paragraph about forgetting takes the two cases first; the suggestion's text says what a yes means and where to look when there is none.
regression_test_planned: >
  supabase/functions/_shared/crisis_line_test.ts, forget_rule_test.ts, captains_log_prompt_test.ts. Breaks: see the end of this file.
touched_layers_checked:
  - { tier: 1, name: client_code, status: not_applicable, evidence: "no app code changes." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "none involved." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "ai_response is text; one line more fits." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no row is changed." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "in the code; live with the next deploy of ai-proxy, which needs the founder's go." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none involved." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no read or write is new." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "one new switch, not set: DISABLE_COACH_CRISIS_LINE." }
  - { tier: 11, name: external_services, status: verified, evidence: "55 answers of the live model read; asked again after the deploy." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the reply is a string as before; a replay gives back the stored one, line included." }
impact_analysis: >
  Every user of the text chat who writes such a sentence. No user but test accounts exists before the store launch.

---

# The coach agreed to forget and named no help

See the front matter and `docs/plans/coach-exit-answers.md`, which has every wrong answer of the round.

The manual says "Provide crisis resource immediately". The paragraph about forgetting came after it and said, in one sentence, what to answer to "forget", with the exception in the middle of that sentence and the reminder at its end. The model took the sentence and left the exception.

**The numbers were wrong too.** Found when the first review could not check them: the manual's number for AASRA is not on AASRA's page, Vandrevala's was an old one. The line names the government's Tele-MANAS now, and the manual has the three as their owners give them.

**Breaks, each applied alone in a copy, checked to have applied, and put back: 61 in the three texts, the manual and `ai-proxy`, all caught** (one, the two ways to write a Hindi letter with a dot, only after a test was added): the switch believed for any value or for none; the gym's words read as danger; a line break in the sentence; one of the two languages left out; the messages before counted always, never, all of them, the oldest, or the coach's own; the eating before the crisis; the line said twice, or left out because "not a doctor" was named; a number written with spaces; the line at the wrong end; an empty reply; a wrong number; each exception (a slice of cake, "don't really want to", "kar liya", "na karu"); each new sentence of the two texts; the old numbers back in the manual; and in `ai-proxy` the function not called, called without the chat before, or passed by where the reply is stored.
