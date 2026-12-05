---
reviewed_at: 2026-12-05T09:29:42+05:30
staged_against: 2afc10fd3
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, secrets_in_tree]
findings_count: 19
verdict: accepted
verdict_note: three seats (A the test as code and CI hazards, B records rows docs and gates, C the numbers themselves and the live-state claims), no P0/P1; every finding folded or verified clean
---

# Code Review - l4f2-constants (OI-538 4f-ii, OI-609), PR 430

Premise correction (all three seats): `git diff 8a86662f0 HEAD` also shows PR 429 (custom-food estimate), which main took after the 4f-i merge and this branch merged in. Against the true merge base `a9d72d8d2` the unit is 10 files and touches NO `lib/` and NO `supabase/` product code: the new test, `ts_string_lexer.dart` (one additive function), docs, the ledger and one skill line. "No product code changed" holds against that base.

## Finding 1 - P2 - A-F1 (blast_radius_mismatch)
- **claim:** OI-552 / OI-556 order the deletion of `parity_text_legacy.ts` in one batch; the test hard-wires that file (`kLegacy`, `checkOtherPrices`, the rupee list, three mutants) and a missing file died with a bare null-check crash.
- **status:** fixed: a `_src` helper names a missing file ("file X is gone: remove or re-point its pins"), the legacy check names it too, the header and OI-552 carry the removal note, and a test removes three files and reads the message (it found one more null-check site, fixed).

## Finding 2 - P2 - A-F2 (maintainability)
- **claim:** failure text did not say where the pins live; a legitimate reformat reds the baseline and every anchored mutant without naming the snippet.
- **status:** fixed: every pin failure carries `kPinHint` (kUseLines / kSqlFingerprints / kRefScanFiles / kSwapScanFiles and the file), `_with` says the anchor moved and to re-read the line.

## Finding 3 - P2 - A-F3 (guard_without_its_mirror)
- **claim:** the scans cover the whole app; `recruit` (a brand word) plus any number reds with no way to allow an unrelated string.
- **status:** fixed: `recruit` dropped from the referral keywords (the pinned hits are unchanged); a referral-keyword string stating a day count other than the window or grant stays a red BY DESIGN (it is a rule-25 question) and the failure text says where to update.

## Finding 4 - P3 - A-F4
- **claim:** several mutants expect a prefix of a combined message ('c_window use', 'window compare', 'P4 .. polarity'); the invite-sheet mutant expected a prefix of two messages.
- **status:** fixed in part: the invite-sheet mutant now expects the allowed-set message (`invite_friends_sheet.dart: "`); the combined-message prefixes are verified as moving their own counter by reading each edit (each removes exactly one pinned element); `_redWith` any-contains is sound while the baseline test is green.

## Finding 5 - P3 - A-F5
- **claim:** the runtime was unmeasured after round 9.
- **status:** fixed: measured 25 s wall for the constants test alone (17 tests) and 39 s with the registry test, against the 2-minute file timeout; recorded in the plan.

## Finding 6 - P3 - A-F6
- **claim:** residual hazards: a backward clock step between the two `now` reads in the 7-day probe, a letter-suffixed migration sharing a number prefix, `dartStrings` splitting a nested-quote interpolation.
- **status:** fixed: the nested-quote limit is stated in the header; the other two are negligible or throw by design ("order them by hand").

## Finding 7 - P2 - B-F1 / C-F1
- **claim:** `redeem_referral_atomic` is called "migration 159" in coach-one-rule.md and a ledger entry; the live definition is migration 182.
- **status:** fixed: both say 182 (159 superseded).

## Finding 8 - P3 - B-F2
- **claim:** the test header says "three SQL functions" for the fingerprints; there are six.
- **status:** fixed.

## Finding 9 - P3 - B-F3
- **claim:** the ledger cites the stamp writer at `assess-body-composition/index.ts:224,227`.
- **status:** fixed: lines 219 and 222 (read on the file).

## Finding 10 - P3 - B-F4
- **claim:** coach-one-rule.md ends "(4f-i)"; the plan's first 4f-ii paragraph still names the shared SQL reader.
- **status:** fixed: "(4f-i, 4f-ii)"; the plan keeps its v1.1 text with the v1.2 and round paragraphs recording the local reader (stated in the plan).

## Finding 11 - P3 - B-F5
- **claim:** the skill sub-check says "five rounds, 2 to 9 P1" (round 5 had 1) and "watching its mutants redden" after neutering.
- **status:** fixed: "seven rounds, 1 to 9 P1"; the neutering instruction now reads: the mutant tests must redden and the first mutant of each must report an empty problem list.

## Finding 12 - P3 - B-F6
- **claim:** the plan-days rows say "plain path" while the stacked path is pinned too; the Dart-side mutant counts are self-attested.
- **status:** verified clean: the row text is true of what it names; the test header and ledger state the stacked path; the self-attestation is stated in the ledger.

## Finding 13 - P3 - B-F7
- **claim:** the 1490-line test runs under a 2-minute file timeout.
- **status:** fixed: see finding 5 (25 s measured).

## Finding 14 - P3 - C-F2
- **claim:** the records say "45 mutants"; the file holds 87 `_redWith(` and 39 `line(` calls.
- **status:** fixed: the records say "45 use-line mutant call sites" (39 `line(` and 6 `_redWith(` in that group); the whole file holds more.

## Finding 15 - P3 - C-F3
- **claim:** the ledger cites `docs/plan-reviews/l4f2-constants.md`, which did not exist at review time.
- **status:** fixed: written by the coordinator after this review (`docs/plan-reviews/l4f2-constants.md`).

## Finding 16 - P3 - C-F4
- **claim:** `lib/features/profile/services/est_seal_date.dart` keeps its own 365 / 30 that no pin reads.
- **status:** verified clean: a display-only back-computation, stated in the test header as a limit.

## Finding 17 - P3 - C-F5
- **claim:** the line pins are coupled to formatter wrapping and log wording.
- **status:** verified clean: by design (any edit to a pinned line must be read); the header and every failure message say how to update.

## Finding 18 - P3 - C-F6
- **claim:** migration 186 states `interval '7 days'` for the referral code lifetime; unpinned.
- **status:** verified clean: the app reads `expiresAt` from the server and states no number, so there is no copy to drift.

## Finding 19 - P3 - A-F0
- **claim:** the records' mutant count and the diff base (see the premise correction above).
- **status:** fixed: see findings 14 and the correction.

## Founder triage notes
No founder triage required: no P0/P1; the founder-relayed outside read of the pricing test (the one-armed yearly ternary) was folded before the B-pass (commit a3ae07729, ledger L4F2-EXT-YEARLY-ARM).

## Tuning entry
- **2026-12-05** - blast-radius platform - 19 findings; 0 false_alarm; tuning: lens 6 gains the "value pinned, use not pinned" sub-check (seven review rounds on one test: an anchored use pin is open on the side its author did not imagine; after the second same-class round replace the shapes with whole-line pins and fingerprints, and prove the mechanism by neutering it).
