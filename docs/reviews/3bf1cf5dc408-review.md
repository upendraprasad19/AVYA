---
reviewed_at: 2026-12-16T22:42:19+05:30
staged_against: 3bf1cf5dc408
blast_radius: catastrophic
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 2
verdict: accepted
verdict_note: accepted by the author under the founder's 2026-12-16 delegation ("after the B pass, can you not take that decision"); both findings fixed in this staged tree and the seat's surviving mutant re-run red.
---

# Code Review: coach-one-rule-b1b (OI-608, one promo-price rule), staged B-pass

One fresh Sonnet seat with no conversation context reviewed the staged change. It applied the staged patch (24 files)
on `ea449d01e` in its own isolated worktree and ran 10 mutants against the three payment functions, the port, and the
paywall. It found no P0, P1 or P2, and two P3. Both are fixed in this staged tree, which the file name's hash binds.

## Finding 1 — P3 — guard_without_its_mirror (pin-regex)
- **file:line:** test/contracts/promo_price_parity_test.dart, the "prices a promo only through the port" tests
- **claim:** the "no hand copy" pins were spacing-sensitive (`(100 -`, `* (100`, `/ 100)`). The mutant
  `const extraCopy = Math.round(fullPrice*(100-pct)/100); void extraCopy;` beside the webhook's real call kept the call
  count at 3, so this test stayed green. `server_constants_parity_test.dart` caught the same mutant (3 red, via
  `kUseLines` / `kUseNames`), so the pins together held, but this test on its own did not.
- **verification:** add the line after `const discountedPrice = ...` in `razorpay-webhook/index.ts`, then run
  `TZ=Asia/Kolkata flutter test test/contracts/promo_price_parity_test.dart`
- **suggested-fix:** a whitespace-tolerant regex.
- **status:** accepted (fixed).
  - One regex `_handCopy` = `\(\s*100\s*-` (the formula's term, in any spacing) replaces the three substring checks on
    the paywall and the three payment files.
  - The author narrowed the seat's suggestion: `/\s*100\s*\)` also matched the paywall's legitimate paise-to-rupee
    division `(_discountedPaise(basePrice) / 100).round()`, which is a unit change, not the formula.
  - A self-test feeds the pattern four spellings plus the real call (no match).
  - The seat's mutant now reddens this test (1 of 39) and was restored.

## Finding 2 — P3 — guard_without_its_mirror / blast_radius_mismatch
- **file:line:** `_shared/promo_price_test.ts` and `test/contracts/promo_price_parity_test.dart` (range guards);
  `docs/blast_radius.yaml`
- **claim:** (a) The range guards compare the port with a copy of the identical expression. They are regression
  guards; the cross-language proof is the fixture. (b) `_shared/testdata/promo_price_fixture.json` was platform tier,
  under `_shared/**`, so a fixture-only edit would skip hermes.
- **verification:** `grep -n "promo_price\|_shared/\*\*" docs/blast_radius.yaml`
- **suggested-fix:** optionally make the fixture catastrophic.
- **status:** accepted.
  - (a) No change. The plan v3 and the diagnose doc already state that the range tests are guards and not the proof.
    The fixture's values come from the OLD expression, not the port.
  - (b) Fixed: `{ glob: "supabase/functions/_shared/testdata/promo_price_fixture.json", tier: catastrophic }` sits above
    `_shared/**`. `blast_radius_from_diff.dart` classifies the fixture as catastrophic.

## Lenses that returned clean (seat's evidence)
- **writer_reader_drift:**
  - The three `index.ts` diffs are only the import plus the 7 lines.
  - Names, the order of checks and every other line are unchanged.
  - Every call site's base and pct are right, argument order `(base, pct)`.
  - The paywall keeps its short-circuit.
  - Every `docs/sot_registry.yaml` cite of the four files and of `blast_radius.yaml` was mapped through the hunks:
    none is missed or off by one.
- **function_exception_swallow / secrets_in_tree / unawaited_no_error_sink:** clean. The change is a pure call with no
  I/O, log, catch or env access.
- **blast_radius_mismatch:** `promo_price*.ts` (catastrophic) sits above `_shared/**`, and the Dart rule (platform)
  sits above `lib/core/**`.
- **missing_input:** every path read exists. Green suites:
  - Dart: promo_price_parity, server_constants_parity, coach_one_rule_registry (98), payment_log_safety,
    promo_usable_rule.
  - Deno: promo_price_test 32, create-razorpay-order 52, verify-payment 108, razorpay-webhook 91.
- **asserted_fixture_value:** the 32 fixture cases pass on both sides, and the 15 % cases 29665 / 254915 / 29666 are
  exercised by the handler tests. The author computed the fixture values from the old expression with `deno eval`.

## Mutants run (seat)
- The 9 call-site, port and paywall mutants all went RED. They include:
  - the strict-door pct (as `100 - pct`);
  - the tolerant-door argument swap;
  - webhook `computeExpectedAmount` `pct + 1`;
  - both bases swapped in the webhook and in verify;
  - paywall `+ 1`;
  - port `Math.floor`.
- 1 survivor (Finding 1), now red.

## After the review
The seat reviewed staged tree `2db661fb0745`. The name `3bf1cf5dc408` is the hash of the final commit, which adds only
documentation after the review:
- the hermes report;
- plan step 7's runbook text;
- the `payment.md` sentence fix.

It leaves out the plan-review record, which lands in its own commit. No code or test file changed after the review.

## Founder triage notes
The founder delegated the accept decision to the author in chat on 2026-12-16. Both findings are terminal, so the
verdict is accepted.

## Tuning entry
- **2026-12-16** - blast-radius catastrophic - 2 findings; 0 false_alarm; tuning: none to the lenses. Lesson: a "no hand copy" source pin must be whitespace-insensitive and matched to the formula's own term, not to a generic `/ 100)` that a unit conversion also writes.
