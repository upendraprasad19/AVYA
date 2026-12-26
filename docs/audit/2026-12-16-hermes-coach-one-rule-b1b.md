---
hermes_pass_id: 2026-12-16-hermes-coach-one-rule-b1b
ran_at: 2026-12-16T23:05:00+05:30
batch_scope: staged tree on ea449d01e after the staged B-pass fixes (docs/reviews/, OI-608 one promo-price rule)
lens_set: [L1, L2, L21, L22, L23, L29, L40]
agents_dispatched: 4
findings_total: 6
findings_by_severity: { P0: 0, P1: 2, P2: 2, P3: 0, false_alarm: 0 }
verdict: accepted
verdict_note: accepted by the author under the founder's 2026-12-16 delegation of review acceptance; every finding is terminal (plan or doc fixed in this staged tree).
---

# Hermes Pass: coach-one-rule-b1b (OI-608, one promo-price rule)

## How it ran

The payment / auth lens set: L1, L2, L21, L22, L23, L29, L40. It ran in 4 **Sonnet** seats, all in one wave. Running on
Sonnet instead of Opus is a recorded deviation from this skill's Opus default, under the founder's standing Sonnet-only
rule (the precedent is `2026-10-20-hermes-oi341-piece-b-door.md`).

The seats ran AFTER the staged B-pass fixes, on the post-fix staged patch. Three seats applied that patch on `ea449d01e`
in their own worktrees. The runbook seat read the plan and the deploy tools, read only.

Each code seat was handed whole functions, not the diff (skill lesson 2026-09-13). One seat had the twin writers side by
side (lesson 2026-10-25), one was an abuse seat, and one had the live runbook (lesson 2026-10-21).

| Seat | Subject | Lenses | Findings |
|---|---|---|---|
| 1 | `create-razorpay-order` (both doors) + the paywall | L1, L21 | 0 |
| 2 | `verify-payment` + `razorpay-webhook`, twins | L1, L21, L22 | 0 (1 stale-doc note, below) |
| 3 | abuse: can a buyer pay less | L23, L29, L40, L2 | 0 |
| 4 | the deploy runbook (plan step 7, skill, deploy tools) | live sequence | 5 (2 P1, 2 P2, 1 clean) |

## Summary

- **0 P0, 2 P1, 2 P2, 0 false alarm.** No code defect. Every finding concerns the live runbook or a doc, and each one is
  fixed in this staged tree.
- **Ship-blockers:** none.

## Findings

### Runbook seat (live sequence)

1. **P1: a boot check cannot prove the price arithmetic (PARTIAL).**
   - Every early exit (no auth, no signature, the deploy smoke) answers before `discountedPaise` runs.
   - **Fixed in plan step 7:** the plan states this. The arithmetic is proven by the fixture and the 15 % handler tests
     in the CI-green merge, and CI must be green on the merge sha before the first deploy.
2. **P2: payload output path and rollback file names.**
   - `emit_payload.js` writes to a fixed path and overwrites earlier output. A rollback payload is named by sha, not by
     version.
   - **Fixed in plan step 7:**
     - copy every forward and rollback payload out of `.claude/` at once;
     - check each forward payload's FILE COUNT equals the live count + 1;
     - record the live version numbers.
3. **P1: `--rollback` without `--dry-run` deploys with `verify_jwt=true`** (skill 6.13). That would put a gateway JWT
   check in front of Razorpay's webhook during an incident.
   - **Fixed in plan step 7:** the exact rollback command for each function is written out with an explicit flag:
     create-razorpay-order `false`, razorpay-webhook `false`, verify-payment `true`.
   - Live `verify_jwt` is read with `GET /functions/<fn>` before the deploy.
4. **P2: the boot-check strings, and the verify-payment smoke is gateway-masked.**
   - **Fixed in plan step 7:** each check names the string that proves the module answered:
     - `Missing authorization header` (401);
     - `Missing x-razorpay-signature header` (400);
     - `Invalid or expired token` (401, with an anon-key Bearer for verify-payment).
5. **Clean: deploy order and the pinned tree.**
   - Webhook-last is right: Razorpay retries non-200 for up to 24 h, inside the 24 h + 10 min replay window, and the
     idempotent writers absorb the retries.
   - The plan now pins the merge sha in the clone, so main moving between the merge and the deploy cannot ship other
     `_shared` changes.
   - Only these three functions import the port.

### Twin-writers seat (stale doc)

6. **Note: `docs/architecture/payment.md` rule 1 implied both writers run `computeExpectedAmount`.** Only
   `razorpay-webhook` does; verify-payment has no such step (`grep` count 0).
   - **Fixed:** the sentence now says "In `razorpay-webhook` only".

## Clean, with evidence

- **Seat 1:**
  - Both order doors compute the same expression.
  - The static import of a pure module has no load-order effect.
  - The paywall's readers take an `int`.
  - A failed re-validate clears `_promoDiscountPct` (`paywall_sheet.dart:265-266`), so there is no stale discount.
  - `razorpay_service.dart` does no price math.
  - Tests green: 52 Deno, 39 parity, and 246 across the 21 test files that name the paywall.
- **Seat 2:**
  - The two `derivePlanFromAmount` bodies are line-for-line equal apart from their log prefixes.
  - The derive order is unchanged.
  - `deno eval` over pct 1..90 found no collision: no discounted amount equals a full price, no two plans meet at the
    same pct, and none meet across different pcts.
  - `discountPct`, `originalPaise` and `discount_applied` pass through unchanged.
  - Tests green: 108 verify, 91 webhook, 56 parity.
- **Seat 3:**
  - Nothing the client controls reaches the base or the pct. The base is a server constant; pct is the stored
    `discount_pct`, `int NOT NULL CHECK 1..90`, returned as a JSON number.
  - A body `discount_pct` is never read.
  - Odd inputs behave exactly as the old inline code did, and none is reachable.
  - No auth, rate-limit or log line is touched; `payment_log_safety_writer_to_reader_test.dart` is green.
- **Pre-existing, not this batch (seat 1):** a promo deactivated after apply is a known case.
  - On the strict door the order is refused (400 `promo_invalid`, "reopen the upgrade screen").
  - Only on the tolerant door (kill-switch path, OI-366) does a full-price order differ from the displayed discount.
  - The diff does not touch that design: verified_clean for this batch.

## Action items

- [x] Runbook findings 1-4: fixed in `docs/plans/coach-one-rule-batch1b.md` step 7 (this staged tree).
- [x] Finding 6: fixed in `docs/architecture/payment.md`.
- [x] Finding 5 and the tolerant-door note: verified_clean, with the reason above.

## Self-evolution

- **2026-12-16:** 7 lenses in 4 Sonnet seats, one wave, about 3 min wall clock. Signal by subject: runbook seat 4/5 real
  (all plan text); code seats 0 (a mechanical refactor whose expression is character-identical); abuse seat 0.
- **Lesson:** for a byte-for-byte refactor of a payment expression, the risk is in the LIVE sequence. That covers the
  rollback flag, the payload a deploy actually ships, and the tree it ships from. The code itself carries little risk
  here, so keep the runbook seat even when the code seats are expected to come back clean.
