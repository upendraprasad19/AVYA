---
reviewed_at: 2026-12-12T19:20:00+05:30
staged_against: 454bac685fd0
blast_radius: catastrophic
reviewer: claude-sonnet-via-skill (seat H, context-blind, read-only, own container)
lens_set: [writer_reader_drift, blast_radius_mismatch, guard_without_its_mirror]
findings_count: 5
verdict: accepted
verdict_note: no defect in the applied migration; three harness gaps closed in this commit; the TRUNCATE note is the open OI-627
---

# Code review - 454bac685fd0 (the staged apply commit of migration 208)

The same review as `docs/reviews/streak-freeze-guard-208-review.md` (the name the plan-review record cites: this file is named for the
staging hash, which the record itself is part of).

Subject: `supabase/migrations/208_streak_freeze_guard.sql`, applied live 2026-12-12 18:44 IST on the founder's go, and the harness cases
G0 to G13 of `test/sql/streak_settle_local.sh`. The draft was reviewed on 2026-12-11 (delta seat G of
`docs/audit/2026-12-11-hermes-streak-freeze-server-settle.md`); this seat read the applied file, with the parts added after that review
first: the delete refusal, the version kept on UPDATE, the INSERT-only clamp.

## Finding 1 - P2 - blast_radius_mismatch
- **file:line:** supabase/migrations/208_streak_freeze_guard.sql (the DELETE branch)
- **claim:** a row trigger does not fire on TRUNCATE, and `authenticated` / `anon` hold the platform default TRUNCATE grant on
  `user_progress` (live read 2026-12-11).
- **verification:** the grants row of the live read; PostgREST exposes no truncate, and no function callable by a client truncates.
- **status:** blocked_on_user - the same default grant as OI-627, parked by the founder on 2026-12-07 until before the store launch;
  `user_progress` is now named in OI-627.

## Finding 2 - P3 - guard_without_its_mirror
- **claim:** cases G5 and G5b tested the kept version on a server-owned row only; a mutant that keeps it only when owned survived.
- **status:** fixed - case G8b (a row that is not owned yet); the mutant is red (G8b, G9, G9b, G10).

## Finding 3 - P3 - guard_without_its_mirror
- **claim:** case G13 read the message, not the error code; a mutant with ERRCODE P0001 survived.
- **status:** fixed - G13 reads `ERROR:  42501: ...` in verbose mode; the mutant is red.

## Finding 4 - P3 - guard_without_its_mirror
- **claim:** no case ran without a switch row; a mutant that refuses the delete when the table is empty survived.
- **status:** fixed - case G13e (no switch row reads as switch off); the mutant is red.

## Finding 5 - P3 - guard_without_its_mirror
- **claim:** the `anon` half of the role condition is pinned by the catalog check G12 only.
- **status:** no_change_needed - `anon` has no `auth.uid()`, so RLS gives it no row; a behavioural case cannot tell the mutant apart.

## Read clean
- Byte compare with the reviewed draft: one hunk, the four-tag header and the first comment lines; every line of code identical.
- Deleters of `user_progress`: none in `lib/`; `delete-account` deletes the auth user as the service role; an FK cascade started by an
  `authenticated` delete of the parent row was run in the harness and is NOT blocked (the cascade's query runs as the table owner).
- Direct client writers: two upserts (`onesignal_player_id`; the first-PRO flag), neither carries the version. The three SECURITY DEFINER
  writers are not touched by the trigger (G9b, G10).
- PL/pgSQL: the DELETE branch returns OLD on every path and never assigns NEW; an empty search path with qualified names; the trigger still
  fires after EXECUTE was revoked from the caller (G3, G13 with G12).

## Founder triage notes
The go for the live apply was given on 2026-12-12 ("go granted for guard trigger and minting OIs"). OI-627 stays the founder's decision.

## Tuning entry
- **2026-12-12** - blast-radius catastrophic - 5 findings; 1 no_change_needed; tuning: when a review round's fixes add NEW branches to a
  migration draft (here the delete refusal), the apply-time seat must be told which lines no reviewer has read; it found three mutants the
  author's 21 did not cover, all on those lines.
