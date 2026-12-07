---
branch: web-obs-home-preparing
scope: OI-646, Home "preparing your next phase" state driven by a per-user phase-build signal (founder web observation 1 of 2026-12-07)
blast_radius: account
review_rounds: 4
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/web-obs-home-preparing-bpass.md
---

# Plan-review record: unit D of the web observations of 2026-12-07 (OI-646)

Plan: [`docs/plans/web-obs-home-preparing-phase.md`](../plans/web-obs-home-preparing-phase.md) (v4). Account tier because of
`lib/shared/services/pro_phase_advance.dart` (`docs/blast_radius.yaml`). Four context-blind rounds (one Sonnet seat each, read-only command
list), each verifying the plan's claims against the code by file and line. Diagnose `a7c3d1`. Client only.

## Ground truth verified (reviewers and session, against code and live state)

- The write order of a phase build: `plan_start` / `plan_end` (`workout_schedule_read_service.dart:254-255`), then the rows, then the bounded
  plan push, then `commitPhaseAdvance`. Nothing awaits between the ensure's entry and the point where the signal is raised.
- A live read of `user_progress` (one row, no write): `current_phase` 6 with the last stored window 2026-11-09 to 2026-12-06, which is the
  founder's "WK 1 PHASE 5" stretch.
- Home's readers and the header (`home_screen.dart`, `home_provider.dart`), the plan provider's repair branch (`train_provider.dart`), the
  source pins that move (`pro_phase_expiry_surface_test.dart`, `header_layout_test.dart`), the import directions (no cycle).

## Round 1 (plan v1): not converged, 4 P1

The header line is where "WK 1 PHASE 5" is printed and was not covered; the signal was process-wide, not per user; a bool breaks with two
overlapping bodies; Home during an unsettled restore was neither closed nor named. All answered in v2.

## Round 2 (plan v2): not converged, 1 P1 and 5 P2

The Home wiring had no behavioural test and the refresh sat in a screen listener; "the build fails: the one-tap card is back" was false after
the window write; Train's `preparing` flag was dead code. Answered in v3.

## Round 3 (plan v3): not converged, 5 P2 that changed the design

A rebuild of `currentPlanProvider` on the true edge reads a half-written window; Train had a second site and could unmount a card mid-tap; a
`dayBuilder` closure would register watches on the wrong element. Answer in v4: the unit was SHRUNK to Home (root CLAUDE.md 4.12.1: three
rounds on the Train surface), the plan provider listens for the false edge only, only the cards move into a small widget. Train and the other
states are filed as OI-647.

## Round 4 (plan v4): converged

No P1, no design-changing P2. Nine text and test corrections (plan section 9), all applied in the build: the repair now starting at the end of
a failed build is stated; pins for all four arguments of the slot rule; a generation-internal throw seam; two equivalent mutants named as such.

## Found while building (not by a reviewer)

Two advance bodies cannot overlap with the real services, even with the lock switched off: the first body's window write is in the box before
the second one's guard runs (a second ensure answers `deferredRestoreIncomplete`). The count is kept and tested on a fake schedule.

## Code review (B-pass)

One fresh seat on the CI-green head `223b8dc76`: no P0, P1 or P2; four P3 (one fixed, one written into OI-647, two accepted as stated).
Review: `docs/reviews/web-obs-home-preparing-bpass.md`.

## Verdict: converged
