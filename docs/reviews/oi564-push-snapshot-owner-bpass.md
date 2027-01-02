---
reviewed_at: 2026-12-03T17:30:00+05:30
staged_against: 2e4d8120bc7baa41bb2f8b07f8708106f9058aaf
blast_radius: platform
reviewer: claude-sonnet-via-skill (two fresh seats)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, asserted_fixture_value]
findings_count: 11
verdict: accepted
verdict_note: no P0/P1; every finding fixed in the fold commit or answered below
---

# Code Review — OI-564 owner token pin (PR #409, branch `oi564-push-snapshot-owner`)

Diff `origin/main...2e4d8120` (11 files). Seat A: lenses 1-5 and 8, the ledger and the board. Seat B: lens 6 (guard mirrors), the package sources, and four mutants of its own (copy, edit, run, restore; `git status --porcelain` empty afterwards). Both briefs quoted the recorded decisions (design Y over X, no stamp guard, the founder's scope).

## Finding A1 — P2 — writer_reader_drift
- **file:line:** docs/sot_registry.yaml, bare cites `line: 1221` (compileDailySnapshot) and `line: 838` (_restoreUserProfile)
- **claim:** the diff shifted both files; bare `line:` cites are not moved by a range shifter.
- **verification:** `grep -n "Map<String, dynamic> compileDailySnapshot" lib/core/services/sync_service.dart`
- **status:** accepted — re-pointed in the fold commit.

## Finding A2 — P2 — writer_reader_drift
- **file:line:** docs/sot_registry.yaml: owner_token_pin `780-795` overshoots; `395-441` (schedPayloadFingerprint / _schedHashSkipDisabled) was stale before the diff and was bumped, not re-pointed; `_restoreUserPreferences` inline range stale by 10 before the diff.
- **verification:** `grep -n "bool get _schedHashSkipDisabled\|static String schedPayloadFingerprint" lib/core/services/sync_service.dart`
- **status:** accepted — all three re-pointed to the methods.

## Finding A3 — P2 — function_exception_swallow
- **file:line:** lib/core/services/sync/sync_profile.dart `_syncUserPreferences` catch
- **claim:** the RPC leg's failures (now including the pin's StateError) are reported as `upsert_user_preferences`; no test covered the prefs expiry path.
- **status:** accepted (test P5 added); the label is pre-existing and kept: a new opType literal needs its own push/not-swept decision in `SyncRetryController`, and the reported error text names the cause. Ledger `P-PREFS-OPTYPE-LABEL`.

## Finding A4 — P2 — function_exception_swallow (residue) / Finding B3 — P2 — guard mirror
- **claim (both seats):** the pin is reused for every cold-start re-send (~20 s); a token pinned after a failed refresh with under ~20 s left goes out dead on a re-send (401), where the SDK used to re-read (and refresh) per send. Not stated anywhere for that case.
- **status:** accepted — fixed, not only documented: the rule now requires 60 s of remaining life (`_kOwnerPinMinTokenLife`: gotrue's 30 s `expiryMargin`, inside which `SupabaseClient._getAccessToken` refreshes on every send and REthrows when that fails, so the SDK aborted those sends anyway, + the backoff + slack). This reverses plan review round 2's "no margin" decision, which assumed tokens inside the margin "still work"; supabase 2.16.0 `supabase_client.dart` `_getAccessToken` shows they do not when the refresh fails. Tests T11a/T11b.

## Finding A5 — P2 — ledger
- **claim:** `OI-575-SERVER-BINDING` was `upstream_blocked` on a founder action (deploy go); `P-EXPIRED-HARD-REFRESH-DELTA` was `verified_clean` for a real behaviour change.
- **status:** accepted — `blocked_on_user` with `reason:`; the delta is `closed_in_commit` with its tests.

## Finding A6 — P2 — process
- **claim:** `docs/plan-reviews/oi564-push-snapshot-owner.md` absent.
- **status:** accepted — lands as its own commit after this review (code-review skill §3 step 3, hash-fixed-point note).

## Finding A7 — P2 — blast_radius_mismatch
- **claim:** plan and diagnose said catastrophic; `docs/blast_radius.yaml` classifies both files `platform`.
- **status:** accepted — diagnose `blast_radius: platform`, plan header corrected. Consequence: B-pass required, hermes not.

## Finding A8 — P2 — asserted_fixture_value
- **claim:** T1/P1 are baselines (pass with the feature absent); exact `events == [...]` lists; no T6; `expiresAt == null` branch untested.
- **status:** answered — baselines are intended (the mirror that the guard must not block the happy path), the swap tests discriminate and every guard has a killing mutant; exact event lists are deliberate (a second event on a skip path is a change to review); T6 was the dropped stamp-guard test; a JWT with no `exp` is not issued by Supabase Auth (null = "not expired", the same reading `ensureFreshToken` takes).

## Finding B1 — P2 — guard_without_its_mirror (test teeth)
- **claim:** `s.user.id != _liveUserId` (a natural "reuse the helper") compares the session with itself in production and survived all 13 tests, because the harness pinned the Hive-side uid at A.
- **verification (seat B mutant M-B):** 13/13 green.
- **status:** accepted — T10: the resolver follows the auth session as production does; mutant MB killed.

## Finding B2 — P2 — guard_without_its_mirror (test teeth)
- **claim:** a 30 s margin on the expiry check survived all 13 tests (T9 used a token 60 s past exp).
- **verification (seat B mutant M-A):** 13/13 green.
- **status:** accepted — superseded by A4's 60 s rule; T11a (45 s left: refused) and T11b (90 s left: sent) kill margins 0, 30 and 300 s.

## Checked clean (both seats)
Package truth quoted from the pub cache: functions_client 2.7.1 `functions_client.dart:145-146` merges `{..._headers, ...?headers}`; supabase 2.16.0 `auth_http_client.dart:27` `putIfAbsent`; postgrest 2.9.1 `setHeader` returns a copy and the builder's headers reach the request before `AuthHttpClient`; `SupabaseClient` never rewrites a per-request header. The RPC builder is lazy and awaited exactly once on every path (seat B mutant M-C `await rpc` killed by P3; M-E refresh removed killed by T2/T7a/T9). The kill-switch read fails safe (pin ON). `_ensureSessionOpen` returns the auth uid, so no legitimate Hive/auth divergence. The prefs skip still runs `pushCoachChatClearedAt` (self-guarded). `_syncUserPreferences` never throws, so the restore fan-out's streak-critical marker is unaffected. No secrets (only unsigned test JWTs, `stub-anon-key`). `dart analyze` clean on the three Dart files.

## Founder triage notes
All 11 findings fixed or answered in the fold commit; no finding reverses the founder's scope or design choices (A4/B3 reverses a plan-review-round-2 detail, with package-source evidence above).

## Tuning entry
- **2026-12-03** - blast-radius platform - 11 findings; 0 false_alarm; tuning: lens 6 mutation by a seat found two survivors after the author's own 8 mutants (a harness that pins the Hive-side uid hides any check against the live uid; a boundary value far from the threshold hides the threshold) — brief seats to mutate thresholds at the boundary and to vary every value the harness holds constant.
