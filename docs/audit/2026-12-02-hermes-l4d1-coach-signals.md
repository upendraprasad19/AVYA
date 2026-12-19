---
staged_against: l4d1-coach-signals (B-pass fold head 42acfde0, hermes fold 45783f27, delta fold 7bdb6e5b)
blast_radius: catastrophic
reviewer: claude-sonnet-via-agent (two hermes seats on 42acfde0, then one delta seat on 45783f27, context-blind, in detached worktrees)
lens_set: [L1, L9, L21, L23, L27, L31, L35, L37, L41]
findings_count: 18
verdict: accepted
verdict_note: round 1 (HA, HB) found no P0 / P1, nine P2 and four P3, all folded in 45783f27 or recorded; the delta seat HD found three P2 and two P3; its two mechanism findings were closed by removing the mechanism (plateau-alert reads nothing; the renderer nulls the score on entry), folded in 7bdb6e5b. The staged review of the final commit is the next look.
---

# Hermes cross-lens review: coach/app one rule, Landing 4d-i (the old plateau score goes; coach signals on IST days)

Plan `docs/plans/2026-12-01-coach-parity-l4.md` (4d); diagnose `65d0a1` (sections "B-pass folds", "Hermes folds",
"Hermes delta folds"); B-pass `docs/reviews/l4d1-coach-signals-bpass.md`.

Each seat is a fresh Sonnet agent with no conversation context, in its own detached worktree. Every brief carried
`docs/agent_brief_preamble.md`, the recorded decisions, an exhaustive command list and its lenses. No seat touched the
live database, the network or a deploy; only HA and HD used the local docker rehearsal. Reports were read as they
arrived (not committed; every finding is in the tables below).

## Round 1: HA (the migration; L9, L23, L27, L31, L35) and HB (the readers and records; L1, L21, L37, L41) on `42acfde0`

| Seat | Sev | Finding | Outcome |
|---|---|---|---|
| HA | P2 | F1: the reset could write another column unseen (two seeded columns, C9 read one) | every column seeded, C9b; R1 KILLED |
| HA | P2 | F2: no row between 70 and 75 messages, so the `/ 7.0` divisor could move | M16 (71 messages); M1 KILLED |
| HA | P2 | F3: the missing-user checks read only the first row | row counts; P7 KILLED |
| HA | P2 | F4: the future weigh-in tested at +3 days only | clock cases K8, K9 |
| HA | P2 | F5: a nightly run with the old body could write a score back after the commit; plateau-alert still read it | apply outside 02:00-04:00 IST + counts-only checks after the apply and before 19:00 IST; then plateau-alert stopped reading (HD F2) |
| HA | P3 | F6: one future weigh-in clamped to today hides a real gap (same as B-pass A F7) | a weigh-in after IST today is left out; W10 / W11 KILLED |
| HA | P3 | F7: `SET LOCAL` versus a session `SET` visible only to the text pin | recorded presence-only (D-4) |
| HB | P2 | F1: plateau-alert's substring pins held with an extra `.or()` or a shadowed threshold | the chain pinned as one pattern; then the query removed (HD F2) |
| HB | P2 | F2: a plateau line behind another field passed a sweep over a sparse memory | sweep over a fully populated memory |
| HB | P2 | F3: the app sent a stale `plateau_risk_score` in the coach snapshot | `AiSnapshotBuilder.coachMemoryForContext` removes the key |
| HB | P3 | F4: tiers 5 and 6 read as done before the apply | reworded |
| HB | P3 | F5: the PRO "Plateau Check" switch controls a push that sends nothing | stated in the diagnose and COACH-19 |
| HB | P3 | F6: the comment stripper could eat code | whole-line comments only |

## Round 2: the delta seat HD on the hermes fold (`45783f27`)

| Sev | Finding | Outcome |
|---|---|---|
| P2 | F1: the renderer guard pinned read shapes; a read through a helper or a spread passed | the score is nulled on entry; m1 / m2 red |
| P2 | F2: plateau-alert still read `coach_memory`; any written-back score would push | the function is the auth gate, the telemetry row and `sent: 0`; no client, query or sender; m3 red |
| P2 | F5: a future-dated message drove the dropout score below 0 (CHECK 0..1 on the upsert) | floored at 0; K10; F1_no_floor KILLED |
| P3 | F3: another path by which the stored score reaches the model? | verified clean (one sender, one server reader) |
| P3 | F4: the B-pass table said 37 mutants; the log has 36 | corrected |

The fold also repointed `test/contracts/coach_extraction_locked_fields_writer_to_reader_test.dart` (the HB F3 helper
moved the `toJson()` it pinned; the pre-push contract sweep caught it): the pin now requires exactly one `.remove(`.

## Verdict
Accepted. No P0 / P1 in either round; every finding folded, recorded presence-only (HA F7) or verified clean (HD F3).
Ledger: `docs/audit/l4d1-coach-signals.closure.yaml` (27 findings across the B-pass and hermes rounds, all terminal).
