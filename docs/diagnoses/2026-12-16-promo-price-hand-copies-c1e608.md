---
bug_id: c1e608
date: 2026-12-16
batch: coach-one-rule-b1b
tier: l_fix
status: fixed
blast_radius: catastrophic
symptom: >
  No wrong price today. The promo price was written by hand in eight places: seven in the three payment functions
  (create-razorpay-order x2, verify-payment x2, razorpay-webhook x3) and one in the paywall. No fixture was shared between
  them, so a change to any one copy (the paywall's display, or one writer's accepted amounts) would let the price shown,
  the price charged and the price accepted drift apart without a red test.
concept: >
  Rule 25 (coach and app use one rule), OI-608 from the OI-538 4f inventory: a server function stated a number the app
  shows through its own second copy of the rule.
sot_registry_entry: promo_price_rule
writers:
  - { file: supabase/functions/_shared/promo_price.ts, method: "discountedPaise, the port", line: 13 }
  - { file: supabase/functions/create-razorpay-order/index.ts, method: "handler: the order amount, strict and tolerant doors", line: 292 }
readers:
  - { file: lib/core/utils/promo_price.dart, method_or_widget: "discountedPaise, the app's one rule", line: 10 }
  - { file: lib/shared/widgets/paywall_sheet.dart, method_or_widget: "_discountedPaise delegates (keeps its no-promo short-circuit)", line: 321 }
  - { file: supabase/functions/verify-payment/index.ts, method_or_widget: "derivePlanFromAmount: discountedMonthly / discountedYearly", line: 128 }
  - { file: supabase/functions/razorpay-webhook/index.ts, method_or_widget: "derivePlanFromAmount and computeExpectedAmount", line: 150 }
hive_key_prefix: none
hive_key_formula: "none (no Hive key is read or written)"
sync_methods: [none]
restore_methods: [none]
cloud_table: promo_codes
cloud_columns: [discount_pct]
contract_test_path: test/contracts/promo_price_parity_test.dart
related_bugs: [c1e597, c1e598, c1e594, c1e616]
recurrence: >
  Recurrence of the rule-25 class (a second copy of an app rule on the server, from the OI-538 4f inventory). Batch 1 of
  the same programme fixed four instances (c1e597, c1e598, c1e594, c1e616). Known-good fix applied: a _shared/ port pinned
  by one fixture that both sides' tests read.
ist_handling: "Not applicable: no date is read or written; the rule is arithmetic on paise and a percentage."
cross_account_guard: not_applicable (a pure function; no per-user state).
provider_invalidations: none (pure function; the paywall's state is unchanged).
telemetry_op_types: "unchanged (no log line in the three payment functions changes)."
forbidden_patterns_checked: >
  The comment-stripped source of each payment function has no `(100 -`, no `* (100` and no `/ 100)`. Each imports
  discountedPaise from ../_shared/promo_price.ts and calls it exactly 2 / 2 / 3 times. The paywall keeps no formula of its
  own (test/contracts/promo_price_parity_test.dart). server_constants_parity_test.dart pins every changed line plus the
  port's two lines (kPromoPrice).
proposed_fix: >
  One rule, the expression unchanged: Math.round(base * (100 - pct) / 100) in paise. App: lib/core/utils/promo_price.dart
  discountedPaise (the paywall's _discountedPaise delegates). Server port: supabase/functions/_shared/promo_price.ts
  discountedPaise, called at the seven sites with the variable names kept. Founder 2026-12-16 (D1): no kill switch. That
  waives §4.6 points 1-2 for this batch, because a switch would keep the seven hand copies beside the port. The proof is
  three facts: the expression is character-identical; discount_pct is 1..90 by the promo_codes CHECK (migration 160) and
  the base is positive, so JS Math.round and Dart round() never meet a negative half; and plan review #1 ran 300 M cases
  (base 1..3,000,000 x pct 0..100) with zero differences. The blast_radius.yaml rows make the port catastrophic and the
  app rule platform.
regression_test_planned: >
  Tests:
  - test/contracts/promo_price_parity_test.dart: the fixture (30 cases, values from the OLD server expression, not the
    port), a range guard (pct 0..100 x both prices, pct 1..90 x base 1..20000), half-paise cases, and comment-stripped
    source pins for the paywall and the three functions.
  - supabase/functions/_shared/promo_price_test.ts: the fixture and the range guard.
  - 15 % wiring cases in the three payment suites, each compared with the frozen origin module: order amount 29665 /
    254915 on both doors; verify-payment and razorpay-webhook record a monthly / yearly row and refuse 29666.
  - server_constants_parity_test.dart: 7 kUseLines repointed, kPromoPrice added, 3 mutants repointed.

  MUTATION PROOF (self-attested; each applied once, match count 1, restored from a saved copy):
  - port / 100 -> / 50: port test 28 red, verify suite 52 red;
  - webhook discountedMonthly from YEARLY_PAISE: 17 red;
  - webhook computeExpectedAmount pct -> 50: 3 red;
  - verify discountedYearly from MONTHLY_PAISE: 1 red;
  - order tolerant door arguments swapped: 3 red;
  - order strict door pct -> 50: 2 red;
  - app rule .round() -> .floor(): 5 Dart red;
  - paywall hand copy restored: 1 Dart red;
  - a hand copy restored in verify-payment: 1 Dart red.

  B-pass (2026-12-16, staged review): the hand-copy pins now match the formula's `(100 - pct)` term in any spacing;
  the seat's surviving mutant `Math.round(fullPrice*(100-pct)/100)` in the webhook reddened promo_price_parity_test
  (1 of 39), and was restored. The fixture is now catastrophic in docs/blast_radius.yaml too.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "paywall _discountedPaise delegates to the new pure rule; dart analyze clean; parity test green." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "no Hive read or write." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "promo_codes_discount_pct_check CHECK (discount_pct BETWEEN 1 AND 90), migration 160 lines 455-457; no later migration redefines it (plan review #1 grepped every migration)." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no data is read differently or rewritten; the stored percentages are inputs only." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: verified, evidence: "Founder go 2026-12-17; deployed from a clone pinned to the merge bf257f0bb, webhook last: verify-payment v36->v37, create-razorpay-order v23->v24, razorpay-webhook v39->v40. Live multipart /body equals bf257f0bb file for file (5/5, 7/7, 5/5). Boot: verify-payment anon Bearer 401 Invalid or expired token; create-razorpay-order 401 Missing authorization header; razorpay-webhook 400 Missing x-razorpay-signature header. Rollback sources: verify-payment v36 = 12efca99a (4/4), the other two = 1a2f72e9d (6/6, 4/4)." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "no cron involved." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no table access changes." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret involved." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "the Razorpay order and capture calls are unchanged; the amount sent is the same integer." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "one fixture drives the app rule and the port; 15 % wiring cases show the order, verify and webhook paths agree with the frozen origin modules." }
impact_analysis: >
  None visible: every price shown, charged and accepted is the same integer as before for every stored discount. Future
  changes to the promo price must go through one rule and its fixture.
---

# One promo-price rule for the paywall and the payment functions

See the front matter. The paywall, the order, and both payment writers now compute a promo price through
`discountedPaise`. The fixture is `supabase/functions/_shared/testdata/promo_price_fixture.json`.
