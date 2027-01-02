---
branch: referral-universal-link
blast_radius: account
review_rounds: 3
ground_truth_verified: true
verdict: converged
---

# Plan review — referral-universal-link (OI-686: invite message with a bold code, code fields accept the whole message)

Plan `docs/plans/referral-invite-message-paste.md`. `feat`. Client only. The branch also
carries the PARKED plan `docs/plans/referral-universal-link.md` (OI-682, built after the iOS
launch): documentation only, nothing of it is built here, and its one review round is not
counted in this record.

## Review rounds (context-blind, each verified against the code before folding)

- **Round 1 -> harden.** 12 findings. P1: moving the message out of the sheet would break
  `server_constants_parity_test` (the `[7, 7]` pin and the line-1057 mutation) -> the text
  stays in the sheet file; a growth threshold plus first-match mishandled a paste into a
  field holding text -> rule rewritten around the inserted part; the Welcome-stash-lost-on-web
  premise was FALSE (Welcome is shown only after sign-in, `app_router.dart:800-803`) -> the
  persistence unit was removed, the evidence recorded; a device-level stash would hand one
  person's code to the next account -> not built; `referral_unit_c_surfaces_test.dart:286`
  breaks -> repointed. P2: composing range, Safari lookbehind, test list.
- **Round 2 (on the post-round-1 plan) -> not converged.** P1: the whole-text fallback
  swallowed a space typed after a code and wiped other text on a backspace or composing
  commit -> fallback removed, only inserted text is ever reduced. P2: prefix-first diff
  missed a code pasted in front of a code -> a suffix-first reading added; process section,
  final copy, registry range.
- **Round 3 (on the post-round-2 plan, with a simulation of the rule) -> converged.** No
  P0 / P1. P2: the registry range moves by one line (re-cited); a paste over a selection
  sharing characters with its neighbours stayed untouched -> the old-selection reading was
  added at build time and pinned (plan 2.1 (i)); two unreachable shapes left as stated.

## Ground truth

Every cited file:line was re-read by the coordinator before folding (router redirect,
`clearAllData`, the parity test's scanner and pins, the four fields' formatters and limits,
`redeem-referral`'s format check). Build evidence and the 12 mutations: plan section 8.

## Owed before merge

PR CI green; the B-pass (`/code-review`), self-initiated at tier account; the founder's go
for the merge (it deploys the web build).
