---
staged_against: stale-tab-freeze-spend
reviewed_at: 2026-12-11T22:45:00+05:30
blast_radius: catastrophic
verdict: accepted
verdict_note: no P0 or P1 left open; every finding is fixed on the branch, read clean, or waits on one founder action (the live apply of the guard migration draft)
reviewer: sonnet seats (founder rule: never Opus), context-blind, read-only
lens_set: [L1, L11, L14, L15, L16, L22, L23, L35, L37, L39]
findings_count: 26
---

# Hermes cross-lens review: streak freeze, the server decides (OI-674, PR 501)

Run after migration 207 was applied live (2026-12-11 21:54 IST), because the merge gate grades the
branch catastrophic by content (SECURITY DEFINER in `supabase/migrations/207_streak_settle.sql`).
Eight lens seats in two waves, then two delta seats on the fix round. Every seat was read-only; a
seat that mutated SQL did so on a scratch copy in its own container.

Subject: head `944f0078f` (the apply record) for the lens seats; the working tree of the fix round
for the delta seats.

## Verdict: accepted

No finding lets one account read or change another's data, and none spends, credits or refunds a
freeze wrongly in the server function. Three groups of real defects were found and fixed:

1. **A direct client write could still change the freeze columns** (H-01 to H-03, H-23, H-25).
   Fixed by a guard trigger, drafted and proven locally. It is NOT live: the live apply needs the
   founder's own go. Until then the exposure is a signed-in user (or an older build) changing the
   freezes of their OWN row; no other account is reachable, and every account today is a testing
   account.
2. **The device could act on the server's answer at the wrong moment around a restore** (H-06 to
   H-08, H-17, H-19, H-21). Fixed on the branch.
3. **Two restore writes had no account-change check after an await** (H-04, H-05, H-20). Fixed on
   the branch.

## Findings

Severity is the seat's, corrected where the verification changed it.

### Server: direct writes (lenses L22, L23, L37, L14; delta seat G)

| id | sev | finding | outcome |
|---|---|---|---|
| H-01 | P2 | An older build upserts `streak_freezes_first_pro_grant_done = true` itself (`sync_restore_completeness.dart:111`). On a server-owned row that would stop the server's first-PRO grant for good. | guard: the stored flag is kept on an owned row (G4) |
| H-02 | P2 | RLS `user_progress_update_own` lets the owner PATCH the count, the ledger, the weekly stamp, the ownership flag and the gap date. | guard (G3, G6, G7, G8) |
| H-03 | P3 | A direct write of `streak_progress_version` at the bigint maximum makes every later settle fail at `version + 1`. The seat's second half (the count overflowing) is false: the live CHECK holds the count in 0..3. | guard: an UPDATE keeps the stored version, an INSERT is held in 0..1e12 (G5, G5b, G7, G7b) |
| H-23 | P2 | Delta seat: delete the own row, insert it again with a chosen ledger, stamp and flag; the row is unowned again and the next settle adopts it. | guard: a direct DELETE of an owned row is refused while the switch is on (G13, G13b, G13c, G13d) |
| H-24 | P3 | Delta seat: case G10's label read as "the guard allows this"; the guard does not fire inside a SECURITY DEFINER function. | label corrected |
| H-25 | P3 | Delta seat: a direct write could LOWER the version on an owned row. | guard keeps the stored version (G5b) |
| H-26 | P3 | The owner can still delete a row that is not server-owned, and write its other columns. | read clean: unchanged from before this PR, own row only |

The guard is `test/sql/streak_freeze_guard_draft.sql`: one BEFORE INSERT OR UPDATE OR DELETE trigger
on `user_progress` that fires only for a statement run as `authenticated` or `anon` (the WHEN clause
reads `current_user`), so the SECURITY DEFINER functions and the service role are untouched. Proof:
`test/sql/streak_settle_local.sh` cases G0 to G13 (20 checks; G0 shows the door open without the
guard), 21 mutants of the guard, all red. No number is minted and nothing is applied.

### Device: answers around a restore (lenses L39, L11; delta seat D)

| id | sev | finding | outcome |
|---|---|---|---|
| H-06 | P1 | An answer adopted before the restore wrote any progress went through `updateProgress`, which invents `current_phase: 1` and pushes the whole progress map: the cloud's phase could be overwritten on a reinstall. | `adoptServerRow` writes through the new `UserRepository.patchProgressLocal` (no defaults, no push). Test W7; mutants m1, m5 |
| H-19 | P3 | Delta seat: the freeze-only map that H-06's fix leaves let `_syncUserProgress` run, which sends the week of a defaulted phase 1. | `_syncUserProgress` pushes nothing while the map holds no phase. W7 (with a positive control); mutant d2 |
| H-07 | P2 | A restore writes the cloud freeze row as it was when FETCHED; a newer answer adopted during the fetch was overwritten and nothing asked again for up to 15 minutes. | new always-run trigger `restore`: asked by `_restoreFreezes` after a replace that changed the cache, by both `mergeCloudProgress` sites through `StreakSettle.requestIfRestoreReplaced`, and by `reckonAndNotifyAfterRestore`. Tests W8, W9, W10, R04; mutants m2, m3, m4, d4, d5, d6 |
| H-08 | P2 | A call sent before the restore settled (no day judged, no weekly credit) could be stored as a fresh `ok` after the restore settled: the Monday credit came up to 15 minutes late. | the same `restore` request (it arrives during the run, so one more run follows) |
| H-17 | P2 | Delta seat: a `restore` request waiting for a run to end was replaced by a later ordinary request, which is not due on the fresh answer. | an always-run trigger that is waiting is kept. Test D6b; mutants d1, d8 |
| H-21 | P3 | Delta seat: the two `mergeCloudProgress` sites replaced the freeze keys without asking again on a restore that does not end in the post-restore step. | covered by H-07's helper; R04 pins every site |
| H-18 | P3 | Delta seat: a restore that replaced the cache sends one call before the restore has settled and one after. | read clean: at most one extra request per launch, harmless (an unready call judges nothing), and it is the only repair when the restore does not settle |

### Device: account change during a restore (lens L15; delta seat D)

| id | sev | finding | outcome |
|---|---|---|---|
| H-04 | P2 | `_restoreFreezes` (server mode) replaced the cache with no owner check after its awaited fetch. A REPLACE of another account's row is worse than the old merge was. | owner check (live account AND Hive owner) before the put. Tests W4b, W4c; mutants d3, d7 and the first round's |
| H-05 | P3 | `_restoreScheduleCompletions` wrote `wlog_<date>` after an awaited put with no re-check. | re-check before it. Test W6 |
| H-20 | P3 | Delta seat: the loop's checks compared the live account only, not the Hive owner. | both checks use the pair |
| H-16 | P3 | A notice owed by a call that was out when the account changed is lost. | read clean: the new session is another account's; nothing to announce |

### Rule and tests (lenses L1, L14, L22)

| id | sev | finding | outcome |
|---|---|---|---|
| H-09 | P3 | `lostSpends` can count a date another device spent between the lost call and the answer. | the doc comment now says so; the count of stock is never affected |
| H-10 | P3 | A refund is paid when the day was completed at any time, not only inside a window. | read clean: by design (harness S12c) |
| H-11 | P3 | A completion row with a null `completed_at`. | read clean: the column is NOT NULL live; the readers tolerate the day-row fallback |
| H-12 | P2 | "The device never stamps the version". | false: `replaceFreezeKeysFromCloud` stamps it; pinned by W1 |
| H-13 | P3 | A refund followed by a gap reset loses the refunded freeze. | read clean: the gap reset zeroes the stock on purpose |
| H-14 | P3 | An older build shows its own freeze count once the account is server-owned. | read clean: a stated behaviour change (PR body); every account is a testing account |
| H-15 | P3 | A FULL rollback (dropping the function) leaves new devices asking a function that is gone. | recorded: the switch `streak_settle_config.enabled` is the rollback (answer `disabled`, old bodies); the full rollback in the migration's footer is for a release that no longer ships the settle |
| H-22 | P3 | Delta seat: W4b did not pin the Hive-owner term; W9's reason claimed an ordering it does not pin. | W4c added; the reason corrected |

Lenses L16 and L35 and the L11 half of the last seat reported no finding.

## Proof run on the final tree

- `test/sql/streak_settle_local.sh`: 136 checks (116 of the function, 20 of the guard), all pass.
- Guard mutants: 21, all red. Function mutants: unchanged (82, 81 red, 1 equivalent); the migration
  file is byte-identical.
- Device mutants of this round: 7 (first fixes) + 8 (delta fixes), all red.
- `streak_settle_wire_test.dart` 15, `streak_settle_behavioral_test.dart` 80,
  `streak_settle_wiring_test.dart` 13; whole-project analyze clean of warnings.

## Action items

- Live apply of the guard (`test/sql/streak_freeze_guard_draft.sql`): founder go, then
  `scripts/mint_migration.sh`, the staged review of the apply commit, ledger and column snapshot.
- Founder: web deploy, APK and the two-device check (unchanged from the code review).

## Tuning entry
- **2026-12-11** - blast-radius catastrophic - 26 findings; 8 read clean or false; tuning: a lens
  seat on a "the server decides" change must be given the table's RLS policies and grants and asked
  for every DIRECT client write; the restore round-trip seat (L39) found the only P1 by asking what
  the first answer does on a device with no local row yet.

## Update 2026-12-12: the guard is live

The founder gave the apply go on 2026-12-12. The draft became `supabase/migrations/208_streak_freeze_guard.sql` (the reviewed text plus the
four-tag header), was rehearsed on that exact file (136 checks) and applied at 18:44 IST. Post-apply read: the trigger and its role condition,
the function SECURITY DEFINER with an empty search path and no EXECUTE for `anon` or `authenticated`. The draft file is removed. Findings H-01,
H-02, H-03, H-23 and H-25 are closed live. The parts added after delta seat G's read (the delete refusal, the version kept on UPDATE) got
their own review with the apply commit.
