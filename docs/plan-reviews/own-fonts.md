---
branch: own-fonts
date: 2026-12-27
plan: docs/plans/own-fonts.md
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/68d399e42-review.md
---

# Plan-review record: the app's fonts are in the app

**Ground truth.** Read at eaafe3596: `typography.dart`, `app_theme.dart`, the `google_fonts` 8.1.0 package (how it names a family, how it fetches), every `fontFamily` and `FontWeight` in `lib/`, the pickers' own style. The network log of the web app with a new account showed the fetches.

## Round 1 (2026-12-27, a context-blind seat on 0c31c7d62): needs-changes, 3 P2, 4 P3

| Finding | Answer |
|---|---|
| 1 (P2): six breaks stay green | Five have their test now; the sixth, an extra hundredth of a point of width, was not needed (2,196 widths measured with the real letters) and is gone. The licences are a function of their own (`app_licences.dart`), and the test reads what it gives the licence page. |
| 2 (P2): the picker test's check of the fallback list can never fail | Right: it looked for a pattern in a list. It looks at each name now. |
| 3 (P2): statements that still say the fonts are fetched | Corrected in CLAUDE.md, the pitfalls, the design rules, the directory list, a comment and the plan. The register's sentence tells what the audit of May 2026 found; it stays as history, and its last lines say what holds now. |
| 4 (P3): a centred title is not centred | Right; the box's least width is kept when nothing shrinks. |
| 5 (P3): mono 900 shows as 800, DM Sans has no italic file | Said in `typography.dart`. |
| 6 (P3): two tight places | Both hold: the week's row has its other layout from the text size at which two lines would not fit, and "Wed 23" takes two lines without a cut. Left. |
| 7 (P3): the gate reads `lib/` only | On purpose: tests and the device tests may name the package. |

## Round 2 (2026-12-27, another context-blind seat on 6b1228470): needs-changes, 9 P3

It checked all 21 files against the package's own checksums, drew 39,000 cases of the shrinking title with the real letters without a broken word, and rendered five screens at 360 wide.

| Finding | Answer |
|---|---|
| 1, 2, 7, 9: numbers and sentences (test files, Roboto on the web, the first picture, two places that get their family now) | Corrected in the plan, the diagnosis and the type file. The files are kept thirty days by the browser (`vercel.json`). |
| 3: the test never reached the width at which the shrinking begins, nor the layout before the layout | Both are tested. |
| 4: a word of fifty letters is drawn out of sight | Half its size is the least. |
| 5: no file has digits of one width | True, and so it was; the comment says it. |
| 6: no rupee sign in JetBrains Mono | As before; said in the plan. |
| 8: "FULL BODY + CORE" is cut on Home's card | Three lines, with a test that draws the real letters. |
