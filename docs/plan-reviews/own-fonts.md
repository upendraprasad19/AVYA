---
branch: own-fonts
date: 2026-12-27
plan: docs/plans/own-fonts.md
blast_radius: account
review_rounds: 0
ground_truth_verified: true
verdict: in_review
---

# Plan-review record: the app's fonts are in the app

**Ground truth.** Read at eaafe3596: `typography.dart`, `app_theme.dart`, the `google_fonts` 8.1.0 package (how it names a family, how it fetches), every `fontFamily` and `FontWeight` in `lib/`, the pickers' own style. The network log of the web app with a new account showed the fetches.
