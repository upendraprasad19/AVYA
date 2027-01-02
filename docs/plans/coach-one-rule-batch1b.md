# Coach one-rule Batch 1b: one promo-price rule (OI-608)

Status: v3, converged after plan reviews #1 and #2, 2026-12-16. Blast radius: **catastrophic** (the three payment functions). Execution mode: inline (one
unit, one coordinator). Branch / worktree `coach-one-rule-b1b`, base `main` @ `76f15a832` + PR #542.

Rule 25 (root `CLAUDE.md` §4.4): a server function that states a number the app shows reuses the app's rule through a
`_shared/` port, pinned by one fixture a Deno test and a Dart test both read. OI-608 (board `docs/audit/open_issues.md`):
the discounted price of a promo code is computed by hand in seven server places and once in the paywall.

## Founder decision (2026-12-16, in chat)

- **D1: no kill switch.** This waives §4.6 point 1-2 for this batch by the founder's decision; the plan-review
  record and the diagnose doc cite it so later reviewers read it as decided (the catastrophic tier's `feature_flag`
  under `requires` in `docs/blast_radius.yaml` is metadata no gate reads; review #2 P2-6). §4.6 (payment changes behind a gate, old path kept) and rule 25 (never a second copy)
  conflict here: a switch would keep the seven hand copies beside the port until a later removal. The founder chose
  "no switch". The safety comes from the proof that the port returns the old expression's integer for every input
  the database allows (section "Equivalence"). Rollback is a redeploy of the previous live commit (section "Deploy").

## Re-verified on main (2026-12-16)

The formula `Math.round(<base> * (100 - <pct>) / 100)` appears at:

| file | line | base | pct |
|---|---|---|---|
| `supabase/functions/create-razorpay-order/index.ts` | 291 | `amountPaise` | `discountPct` (strict door) |
| `supabase/functions/create-razorpay-order/index.ts` | 327 | `amountPaise` | `discountPct` (tolerant door) |
| `supabase/functions/verify-payment/index.ts` | 127, 128 | `MONTHLY_PAISE`, `YEARLY_PAISE` | `pct` |
| `supabase/functions/razorpay-webhook/index.ts` | 149, 150 | `MONTHLY_PAISE`, `YEARLY_PAISE` | `pct` |
| `supabase/functions/razorpay-webhook/index.ts` | 214 | `fullPrice` | `pct` |

The app: `lib/shared/widgets/paywall_sheet.dart:317-321` `_discountedPaise`, returning `(basePaise * (100 - pct) / 100).round()`
after an app-only short-circuit (`!_promoApplied || _promoDiscountPct <= 0` returns `basePaise`). For pct 0 the formula
also returns `basePaise`; a negative pct cannot be stored (below).

`validate-promo` computes no price: it returns the stored `discount_pct` (`validate-promo/index.ts:140,192`).

Domain: `promo_codes_discount_pct_check CHECK (discount_pct BETWEEN 1 AND 90)` (migration 160, lines 455-457); every
base is a positive integer of paise (`MONTHLY_PAISE` 34900, `YEARLY_PAISE` 299900; the paywall passes rupees * 100).

## The change

1. **Port** `supabase/functions/_shared/promo_price.ts`: `export function discountedPaise(basePaise: number, pct: number): number`
   returning `Math.round(basePaise * (100 - pct) / 100)`, the server's exact expression (same operation order, so the
   same floating-point result). No clamping or validation: a behaviour change is out of scope (D1 rests on "same integer").
2. **App rule** `lib/core/utils/promo_price.dart`: `int discountedPaise(int basePaise, int pct)` returning
   `(basePaise * (100 - pct) / 100).round()`, the paywall's exact expression. `_discountedPaise` keeps its short-circuit
   and calls `discountedPaise(basePaise, _promoDiscountPct)`; doc comment repointed to the port.
3. **Seven call sites** replaced in place, one line each, with `discountedPaise(<base>, <pct>)`; each file imports
   `{ discountedPaise } from "../_shared/promo_price.ts"`. No other line in the three files changes (the import line
   shifts later lines by one). The variable names stay exactly (`discountedMonthly`, `discountedYearly`,
   `discountedPrice`, `amountPaise =`) and every `MONTHLY_PAISE` / `YEARLY_PAISE` mention stays, so
   `server_constants_parity_test.dart` `checkPrices` (its `returns` regex needs `=== discountedMonthly` /
   `=== discountedYearly`) and `kPaiseShapes` (order (1,0,4), webhook (1,4,12), verify (0,4,10)) hold UNCHANGED:
   `const discountedMonthly = discountedPaise(MONTHLY_PAISE, pct);`,
   `const discountedYearly = discountedPaise(YEARLY_PAISE, pct);`,
   `const discountedPrice = discountedPaise(fullPrice, pct);`,
   `amountPaise = discountedPaise(amountPaise, discountPct);` (x2).
4. **Blast radius** (review #1 P1-1): `docs/blast_radius.yaml` gains
   `{ glob: "supabase/functions/_shared/promo_price*.ts", tier: catastrophic }` beside `promo_rules*.ts` (it prices every
   order, verify and webhook; alone it would be platform via `_shared/**` and skip hermes), and
   `lib/core/utils/promo_price.dart` at platform (the paywall's displayed charge). First match wins (review #2 P2-2): the
   `_shared` glob goes beside `promo_rules*.ts` (above `supabase/functions/_shared/**`), the Dart file beside
   `unit_prefs_rule.dart` (above `lib/core/**`). Classified by
   `blast_radius_from_diff.dart` on the written files (it fails open on a path that does not exist yet, §4.9).
5. **Fixture** `supabase/functions/_shared/testdata/promo_price_fixture.json`: `{cases: [{base_paise, pct, paise, note}]}`.
   Cases: both plan prices at pct 1, 10, 15, 20, 25, 30, 33, 50, 67, 75, 90; the boundary pct 0 and 100; half-paise
   results (a base whose product ends in 50, e.g. 34901 @ 50 = 17450.5 -> 17451); and the comment's own example
   34900 @ 15 = 29665. Expected values computed independently with `deno eval` of the OLD expression (not the port; review #2 P2-4) and
   three checked by hand (34900 @ 15 = 29665, 34901 @ 50 = 17451, 299900 @ 15 = 254915).

## Equivalence (the proof behind D1)

- The proof itself (review #2 P2-4) is (1) the port's expression is character-identical to the seven server copies and
  the app helper's to the paywall's, and (2) for non-negative inputs JS `Math.round` and Dart `round()` agree (no
  negative half arises: pct 1..90, base > 0; review #1 ran 300 M cases with zero differences). The range tests below
  are regression guards (a later edit of the port reds them), not the proof.
- Deno `_shared/promo_price_test.ts`: (a) every fixture case; (b) for every integer pct 0..100 and every base in
  {34900, 299900} plus every base 1..20000 step 1 at pct 1..90, `discountedPaise(b, p) === Math.round(b * (100 - p) / 100)`
  (the old expression inlined in the test, written out so a port change reds it).
- Dart `test/contracts/promo_price_parity_test.dart`, its import line starting exactly
  `import 'package:icanbefitter/core/utils/promo_price.dart'` and naming `promo_price_fixture.json` in a string (registry
  T3; review #2 P2-3; the paywall call stays a code line `discountedPaise(` so T3c counts 2): (a) every fixture case through `discountedPaise`; (b) the same
  ranges against the paywall's old expression `(b * (100 - p) / 100).round()`; (c) for all pct 1..90 and both plan
  prices, Dart `round()` equals JS `Math.round` semantics (the inputs are non-negative, so half away from zero equals
  half up). (d) source pins, comment-stripped (its doc comment quotes the old formula and is repointed anyway): the paywall's
  `_discountedPaise` calls `discountedPaise(` and has no `(100 - ` of its own.
- Wiring at a non-50 pct (review #1 P2-2: every golden uses 50, where a swapped or monthly/yearly-mixed argument is
  caught only by luck): Deno handler cases at pct 15 for verify-payment (monthly and yearly amounts resolve to the
  promo plan; an amount off by one paise does not) and razorpay-webhook (same through the derive + expected-price
  paths), and create-razorpay-order (the order amount for both plans at 15 %), each through the existing test fakes.
- Source pins, comment-stripped (the B-pass lesson of Batch 1): each of the three payment files imports
  `discountedPaise` from `../_shared/promo_price.ts`, contains no `(100 - ` and no `* (100` in code, and calls
  `discountedPaise(` exactly 2 / 2 / 3 times (order / verify / webhook).
- The create-order golden (`create-razorpay-order/index_test.ts`, door SHUT against the frozen origin module) keeps
  running unchanged; it drives promo scenarios through both handlers.

## Pins that move (repoint, never loosen)

- `test/contracts/server_constants_parity_test.dart` (review #1 P1-2): the `kUseLines` entries for the seven lines
  (today at test lines 1263, 1265, 1281, 1282, 1292, 1335, 1336) take the new text. The three files' `kUseNames`
  regexes are NOT widened (every new call line already matches through `_PAISE|discounted*|amountPaise|discountPct`;
  adding `discountedPaise` would pin the import line too). A new `kPromoPrice` path constant with a
  `kUseNames[kPromoPrice]` entry (`\bpct\b|basePaise`) and its `kUseLines` entry pins BOTH lines that regex matches, in
  order (review #2 P1-1: the signature line matches too, and the comparison is an ordered list); the port has no other
  line naming `pct` or `basePaise`, and its doc comment names neither, so a
  port mutant reddens this test too (`loadRepo` already walks every `supabase/functions/**/*.ts`). The mutants at test
  lines 1126 (webhook monthly from the yearly price), 1127 (verify yearly divisor) and 1129 (order promo divisor)
  repoint: 1126 -> `discountedPaise(MONTHLY_PAISE, pct)` to `discountedPaise(YEARLY_PAISE, pct)` in the webhook;
  1127 -> the port's whole statement `return Math.round(basePaise * (100 - pct) / 100);` to `... / 50);` applied with
  `_once` (exactly one match; review #2 P2-1: a bare `/ 100` would hit a comment); 1129 -> the order's `discountedPaise(amountPaise, discountPct)` to
  `discountedPaise(amountPaise, discountPct * 2)`. `kPaiseShapes` unchanged.
- `docs/sot_registry.yaml` line cites of the three payment files and `paywall_sheet.dart`: remap every structured cite
  through the diff hunks against main's registry (script), before the review dispatch.
- `docs/architecture/coach-one-rule.md`: the three `fn:` rows `OI-608` -> `pinned` (App rule
  `lib/core/utils/promo_price.dart` `discountedPaise`, Port `supabase/functions/_shared/promo_price.ts` `discountedPaise`,
  Fixture `promo_price_fixture.json`). `fn:validate-promo`: it states no price; its ONLY row keeps States `the discounted price of a promo code`, Status
  `none: returns the stored discount_pct, a database value; the price is the pinned discountedPaise rule (OI-608)`
  (the grammar at `coach_one_rule_registry_test.dart:483-525` accepts it). All four rows change in the commit that closes
  OI-608 (T4/T7).
- Grep `test/` for every changed literal before editing (`Math.round(MONTHLY_PAISE * (100 - pct)`, `amountPaise = Math.round(`).

## Docs

Diagnose doc `docs/diagnoses/2026-12-16-promo-price-hand-copies-c1e608.md` (full template: payment tier; no recurrence
of a bug, recurrence of the rule-25 class with Batch 1); SoT concept `promo_price_rule` with `behavioral_test_path`;
`docs/naming_conventions.md` glossary row; the `docs/blast_radius.yaml` rows (change 4);
`dart run scripts/check_context_artifact_budget.dart` (and `--record` if the tracked-doc growth is intended, §5); `docs/architecture/payment.md` and `supabase/functions/CLAUDE.md` one line each;
OI-608 moved to `closed_issues.md` (registry T7 needs the rows and the closure in one commit).

## Process (catastrophic tier)

1. Plan review x2 (context-blind seats), record `docs/plan-reviews/coach-one-rule-b1b.md`.
2. Implement; mutate each new guard once (port divisor, a call site's base, the paywall delegate, a source pin) and
   record what reddened.
3. Gate loop: `flutter analyze --no-fatal-infos`, pre-commit gates on the staged tree, `deno check` of the three
   functions, the whole Deno tree, and `sh scripts/run_full_suite.sh` (local full suite, catastrophic).
4. Staged B-pass (`docs/reviews/<hash>-review.md`, `check_code_review_pass_exists.dart`) BEFORE the commit; the
   accept decision is the author's under the founder's 2026-12-16 delegation once every finding is terminal.
5. Hermes pass (the record needs `hermes: accepted` at catastrophic).
6. Commit, PR, CI, merge (`land_pr.sh`).
7. **Deploy (founder go per function):** create-razorpay-order, verify-payment, razorpay-webhook. Before it: find each
   live version's commit file for file (skill 6.16) and build its rollback payload (`--rollback <fn> <sha> --dry-run`),
   kept outside the clone; deploy from a throwaway clone of main with `--token-file` and `--yes`, `verify_jwt` as live.
   verify_jwt per `test/contracts/runbook_deploy_verify_jwt_test.dart`: create-razorpay-order false, razorpay-webhook
   false, verify-payment true. Boot checks (review #1 P2-1): create-razorpay-order and razorpay-webhook take an
   unauthenticated POST that reaches the module, whose own refusal (a body string grepped from its source, not a
   gateway message) proves boot; verify-payment takes an anon-key Bearer (skill 6.5) and must answer the module's own
   4xx. No auth logic changes, so the real-token smoke (skill 6.7) does not apply. Order: verify-payment, then
   create-razorpay-order, then razorpay-webhook LAST (a webhook boot failure loses deliveries until rollback; Razorpay
   retries), each rollback payload built and dry-run-verified first. After: live files equal the merge commit (6.16).
   No real payment is made to test.

   Deploy runbook (hermes runbook seat, 2026-12-16):
   - Pin the tree: clone the primary, `git checkout <merge-sha>` (never a moving `main`), record the sha; every
     deploy in this step ships exactly that sha.
   - Before any deploy, for each function: read the live version and `verify_jwt` with `GET /functions/<fn>` (live
     state, not the repo snapshot); find the live commit file for file (6.16; matched count = the payload FILE COUNT,
     every `user_fn_` part mapped, not only `/source/`); build `--rollback <fn> <live-sha> --dry-run` and COPY the
     `_payload_<fn>_rollback_<sha>.json` out of `.claude/` at once (each emit overwrites it).
   - Emit each forward payload with `emit_payload.js --auto` in the clone and check its FILE COUNT is the live
     bundle's count + 1 (the new `_shared/promo_price.ts`), then copy it out too.
   - Rollback commands, never `--rollback` without `--dry-run` (6.13: it would deploy with `verify_jwt=true`):
     `node .claude/deploy_via_api.js dedsavbjuwgarrhphgnl create-razorpay-order <saved rollback payload> false --yes --token-file <root token>`,
     the same for `razorpay-webhook` with `false`, and for `verify-payment` with `true`.
   - Boot checks prove the module loads, NOT that the promo arithmetic is right (every early exit answers before the
     price is computed). The arithmetic is proven by the fixture and the 15 % handler tests in the CI-green merge;
     confirm CI was green on the merge sha before the first deploy. Strings that prove the module answered:
     create-razorpay-order, POST with no Authorization: 401 `{"error":"Missing authorization header"}`;
     razorpay-webhook, POST with no signature: 400 `{"error":"Missing x-razorpay-signature header"}`;
     verify-payment, anon-key Bearer: 401 `{"error":"Invalid or expired token"}` (its headerless smoke 401 is the
     gateway and proves nothing; a 503 BOOT_ERROR means broken).
   - After each deploy: live files equal the merge sha file for file (6.16), and the new version number is recorded.
   - Only these three functions import `_shared/promo_price.ts`; no other function needs a redeploy.

## Out of scope

Any change to prices, discount bounds, rounding, the promo checks or the order of checks; `validate-promo` code.
