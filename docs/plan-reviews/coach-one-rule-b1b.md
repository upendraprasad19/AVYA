---
branch: coach-one-rule-b1b
date: 2026-12-16
blast_radius: catastrophic
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/3bf1cf5dc408-review.md
hermes: accepted
hermes_report: docs/audit/2026-12-16-hermes-coach-one-rule-b1b.md
---

# Plan-review record: coach one-rule Batch 1b (OI-608, one promo-price rule)

Plan: `docs/plans/coach-one-rule-batch1b.md` (v3). Rule 25 (coach and app use one rule). Execution mode: inline, one
worktree, one PR. Catastrophic tier: it touches `create-razorpay-order`, `verify-payment` and `razorpay-webhook`. The
gates are two plan-review rounds, a staged B-pass before the commit, a hermes pass, a local full suite, and a founder go
for each deploy.

## Founder decision (chat, 2026-12-16)

- **D1, no kill switch.** §4.6 points 1-2 (payment changes behind a gate, with the old path kept) are waived for this
  batch. A switch would keep the seven hand copies next to the port, which is the second copy that rule 25 forbids. The
  safety rests on three things:
  - the port's expression is character-identical to the server copies;
  - JS `Math.round` and Dart `round()` agree on non-negative inputs (discount 1..90 by the migration-160 CHECK, base > 0);
  - a pinned rollback payload for each function.

## Round 1 (context-blind Sonnet seat, draft v1)

No P0. Two P1 and four P2, all folded into v2.

- **P1-1:** the port must be catastrophic in `docs/blast_radius.yaml`. Its sibling `promo_rules*.ts` is; alone, the port
  would be platform and skip hermes.
- **P1-2:** `server_constants_parity_test.dart` constraints.
  - `checkPrices` needs the `discountedMonthly` / `discountedYearly` names, so the variable names stay.
  - `kPaiseShapes` stays unchanged.
  - The three files' `kUseNames` are not widened, because the import line would become pinned.
  - A new `kPromoPrice` key pins the port.
  - The seven `kUseLines` and three mutant lines are listed.
- **P2-1:** boot checks per `verify_jwt`. Create-order and the webhook are false, verify-payment is true. The webhook
  deploys last.
- **P2-2:** wiring tests at pct 15. Every golden uses 50.
- **P2-3:** the context-artifact budget row.
- **P2-4:** the paywall pin is comment-stripped. The validate-promo row grammar.

Ground truth the seat verified includes:
- 7 server copies and 1 app copy, and no other copy anywhere: lib, functions, scripts, migrations, integration tests.
- CHECK 1..90 and no later change.
- An exhaustive experiment of 300 M cases (base 1..3,000,000 x pct 0..100) with zero JS/Dart differences.
- The frozen golden modules have no relative imports.
- The smoke map already holds all three slugs.

## Round 2 (fresh context-blind Sonnet seat, draft v2)

No P0. One P1 and six P2, all implementation-level and folded into v3. None changes the design.

- **P1-1:** `kUseLines[kPromoPrice]` must hold BOTH the signature and the return line, in order.
- **P2-1:** the port-divisor mutant is anchored on the whole return statement with `_once`, because a bare `/ 100` would
  hit a comment.
- **P2-2:** glob placements above the catch-alls (first match wins).
- **P2-3:** the exact Dart import string for registry T3, and the T3c count of 2.
- **P2-4:** the range tests are regression guards, not the proof. The fixture values come from the OLD expression via
  `deno eval`.
- **P2-5:** the registry grammar for the `none:` row.
- **P2-6:** the tier's `feature_flag` requirement is metadata, so D1 is cited.

The seat verified:
- every test-line number the plan cites (the complete `(100 - ` set);
- the pct-15 helpers in all three Deno suites;
- that no other pin breaks on the import line;
- the `verify_jwt` values.

## Verdict

Converged after round 2: the second round found only implementation precision, no design issue.

## B-pass

A fresh Sonnet seat reviewed the staged tree and found 2 P3. Both are fixed in the staged tree:
- a spacing-sensitive no-copy pin;
- the fixture's blast-radius tier.

The seat's surviving mutant was re-run and turned red. The author accepted the review under the founder's 2026-12-16
delegation. The review file is `docs/reviews/3bf1cf5dc408-review.md` (named by the hash of the final staged diff). It is
cited in a separate commit that holds only this record (code-review skill step 3: a record citing the review in the same commit would move
the hash).

## Hermes

Report: `docs/audit/2026-12-16-hermes-coach-one-rule-b1b.md`. Seven lenses ran in 4 Sonnet seats after the B-pass fixes.
- 0 code findings.
- 4 runbook findings (2 P1, 2 P2), folded into plan step 7.
- 1 doc fix, in `payment.md`.

Accepted under the same delegation.
