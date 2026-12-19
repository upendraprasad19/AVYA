---
reviewed_at: 2026-11-30T23:33:00+05:30
branch: oi526-teardown-gap
review_type: b-pass
staged_against: f48f0aa2
blast_radius: platform
reviewer: claude-sonnet-via-agent (two fresh context-blind seats, one after the other)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 9
verdict: accepted
verdict_note: no P0/P1; three P2 and six P3, all fixed; the fixes for seat 2 were checked by tests, mutations and the rebuilt app, not by a further seat; accepted by the coordinator, the merge itself waits for the founder
---

# B-pass review - OI-526 piece 1 (web sign-out empties the stores; the other tab reloads)

Scope: PR #371. Seat 1 reviewed the whole branch diff. It led to commit `f48f0aa2` (the reload starts through the
splash). That commit held a new mechanism, so seat 2 reviewed only `c6df6c5b..f48f0aa2`, dispatched after CI was green
on the merged head `8b41d42c` (`result: ci-green`, sweeps ran). `f48f0aa2..8b41d42c` is the merge of `origin/main`;
it did not touch this batch's sign-out or reload code.

Seat 2 was limited to reading files, read-only git and search commands. Seat 1's brief also allowed `flutter test` on
two named test files and `dart analyze` on the diff's Dart files. After each seat no stray file was found in the
primary folder.

## Findings, seat 1

1. **P2 - guard_without_its_mirror.** A reload keeps the route, so go_router skipped the splash and the reloaded tab
   never started Supabase. Reproduced on the built app (`#/restoring` to `#/sign-in`). The earlier browser run had
   only counted reloads. **Status: fixed** (`reload_url.dart`, `f48f0aa2`).
2. **P2 - writer_reader_drift.** The records, two older comments, a commit message and the PR body said account
   deletion uses the changed teardown. It calls neither teardown. **Status: fixed** (finished under finding 5; the
   earlier commit message stays wrong and `f48f0aa2`'s message says so).
3. **P3 - records.** Stale line cites, a fourth `deleteBoxFromDisk` site unlisted, one overstated evidence sentence.
   **Status: fixed.**
4. **P3 - test gap.** No test showed the listener forwards `isWeb`. **Status: fixed** (T11 case, mutation red).

## Findings, seat 2

5. **P2 - writer_reader_drift.** The correction of finding 2 was incomplete: the registry's delete-account reader note,
   the `_closeAllLocked` note and two comments in `subscription_service.dart`. Confirmed by a caller search.
   **Status: fixed.**
6. **P3 - guard_without_its_mirror.** `replaceState` ran before `reload()` unguarded, so a throw would cancel the
   reload. **Status: fixed** (`try` / `finally`).
7. **P3 - test gap.** T12 pinned only part of the web file, which CI never compiles; swapped or misspelled bindings
   stayed green. T13 missed address shapes. **Status: fixed** (whole-file pin; T13 extended).
8. **P3 - records.** The `reload_url.dart` comment named a route that was not the reproduced one and said "failed on
   every attempt". **Status: fixed.**
9. **P3 - guard_without_its_mirror.** `#/confirm` with no token kept its address although its screen then starts no
   client. **Status: fixed** (kept only when `ConfirmLinkDetector` finds a token on that route).

## Checks after the fixes

- Nine mutations on the final reload code, each reddening one of the 24 tests, none by compile error: the two JS
  bindings swapped; one misspelled; `pathname` bound to `href`; no `finally`; any confirm-looking route kept; token not
  required; route not required; route OR token; no exception at all.
- Whole-project `flutter analyze --no-fatal-infos`: 0 warnings, 0 errors. Release web build succeeded.
- Rebuilt app, backend unreachable, fabricated saved sign-in, screens after the other page's sign-out message: inner
  screen to `#/splash` to `#/sign-in`; sign-in saved again 150 ms later to `#/splash` to `#/restoring`; confirmation
  link with a token kept its address; a running tab moved to `#/confirm` without a token to `#/splash` to `#/sign-in`.

## Seen on the way (predates this change)

Seat 2 suspected that a plain refresh on an inner screen also skips the splash. Reproduced on the built app (a saved
sign-in loaded at `/#/home` landed on `#/sign-in`); the router, `main.dart` and the splash are untouched here. Filed
as OI-545.

## Not covered

Two really signed-in tabs on the deployed fix; iOS Safari; any browser run in CI; whether the 28 November iPhone hang
had this cause.

## Tuning entry
- **2026-11-30** - blast-radius platform - 9 findings; 0 false_alarm; tuning: when a change reloads or restarts something, tell the seat to list every address it can happen at and to name the screen reached and what starts afterwards (a count of reloads passed while the tab had no client). For a file CI never compiles (a conditional web import), ask which wrong version of the whole file stays green. A record saying "X and Y use this" gets a caller search by the seat AND a second search for every other place the same sentence was written.
