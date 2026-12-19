---
branch: usage-counter-daily-reset
date: 2026-12-18
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
---

# Plan review - usage-counter-daily-reset

Free-tier daily usage counters (`ai_text_log_count_today`, `scan_meal_count_today`,
`cart_auditor_count_today`, stamp `last_daily_reset`) never reset for an account: the pre-session
boot call stamped today into the shared `configBox`, and the in-session call read that stamp through
`MigratedKey`'s configBox fallback and skipped. The fix reads the stamp from the user's own box only,
returns with no session, re-checks the owner inside the reset lock, stamps a new account's first use,
and runs the reset from the CONTINUE escape. Tier is `account` (`blast_radius_from_diff.dart` over
the 7 changed paths printed `Blast-radius: account`); `bpass:` is not required below `platform`.

## Rounds

| Round | Outcome |
|---|---|
| 1 - independent, context-blind seat | **PASS.** No P0/P1. P2-a: the CONTINUE reset left the three remaining-count display providers stale (fixed: `resetUsageCountersInSession` invalidates them). P2-b: a new account had no stamp until its first rollover, so its first dated resume handed back that day's usage (fixed: `increment` stamps today when the counter is 0 and the own stamp is absent, never on a stale count above 0). P2-c: a throwing `userBox.put` makes the reset run every rollover (accepted: that state already breaks every user-box key, server caps are the authority; untested). Nits: R10 source-pin regex was a no-op and unbounded (fixed), stale configBox stamp left on devices (verified_clean), profile usage meter not reactive (pre-existing). The earlier B-pass (`docs/reviews/82a8b35e6-review.md`) F1 to F4 were folded in the same way. |
| 2 - independent, context-blind seat, on the post-round-1 code | **PASS, converged.** No P0, P1 or open P2. Every round-1 and B-pass fix is present in the code and each fix's mutant turns its test red (see Ground truth). Three nits, no change required: the boot-call comment in `lib/main.dart` ("Reset stale usage counters (daily/monthly)") and the class doc "Call checkAndResetCounters on app launch" still read as if the boot call does the reset; the doc comment above `healAfterRestoreWhenSucceeded` and the CONTINUE row in `lib/features/auth/CLAUDE.md` (line 87) describe only the heal, not the new counter reset; the B-pass file `docs/reviews/82a8b35e6-review.md` still carries `verdict: pending` with founder triage pending (not gating at account tier). |

## Ground truth

Read against the worktree at head 5f5b35bca: `usage_counter_service.dart` in full,
`day_rollover_service.dart` (`resetUsageCountersInSession`, `_doRolloverWithRef`, `init`, `dispose`,
`runRolloverNow`), `heal_after_restore.dart`, `restoring_screen.dart` `_onContinueAnyway` and both
`runRolloverNow` call sites, `migrated_key.dart`, `user_config_migrator.dart`, `main.dart` boot order.
`grep` for the three counter keys and `last_daily_reset` over `lib/` finds only the service and the
migrator, so no reader bypasses `MigratedKey`. Ran (TZ=Asia/Kolkata): the 10 test files matching
restoring_screen / usage_counter / heal_after_restore (76 tests, all passed; the one edge-function RLS
file is skipped by its own env guard), plus `day_rollover_no_session_behavioral_test.dart` and
`config_to_user_migration_test.dart` (10 passed), plus the two files that call
`healAfterRestoreWhenSucceeded` (71 passed). `check_god_screen_max_lines.dart` OK (restoring_screen
is exactly 800 lines), `validate_diagnose_doc.dart` passes, `flutter analyze --no-fatal-infos` printed
no `warning` or `error` line (583 infos), `check_sot_registry_citations.dart` and
`check_sot_registry_parity.dart` PASS. Mutants applied one at a time to the real files with a backup
and restored byte-exact (`git diff --stat` identical before and after): invalidations removed (refresh
test red, expected [2,2,2] got [1,1,1]); first-use stamp removed (1 red); stamp also on a stale count
(1 red); owner re-check removed (2 red); heal reset call removed (1 red); CONTINUE attach removed
(R10 red); no-session return removed (1 red); stamp read via `MigratedKey.read` (1 red). Reasoned and
not mutation-tested: the first-use stamp cannot mask a stale count (a configBox fallback count above 0
is `current > 0`, no stamp); a PRO user stamps the same way; the reset holds the outer lock and writes
the stamp last, and a concurrent first `increment` waits on the per-key lock, so no increment is lost;
`resetUsageCountersInSession` wraps the `_ref` invalidations in try/catch, `_ref` is null-checked and
is the app-root ref from `app.dart`; a second account's keys are in its own user box, so its missing
stamp resets once.

## Residual risk

No real device or web build was run; the web path (`kIsWeb`) was reasoned from the shared Hive code
only. The CONTINUE reset is unawaited and attached after `context.go`, so a user can see a stale
number for a moment before the invalidation lands. P2-c (throwing `userBox.put`) stays accepted and
untested. The founder device check (log one AI meal, relaunch after midnight IST, expect 0/10) is
still owed. Mutant results are self-run on a single worktree, not by a second seat.
