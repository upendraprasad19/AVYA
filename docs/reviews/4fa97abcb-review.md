---
reviewed_at: 2027-01-01T01:20:00+05:30
staged_against: 4fa97abcb09c8b2b1662be42dfd0121bf4be45ba
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, function_exception_swallow, unawaited_no_error_sink, blast_radius_mismatch, secrets_in_tree]
findings_count: 7
verdict: accepted
---

# Code Review — 4fa97abcb (web-update-bar)

Fresh reviewer, no context, the whole diff against main. No P0 or P1.

## Finding 1 — P2 — a failed check does not rest
`lib/core/services/web_update.dart` `check`: only an answer set the rest. Offline, every sheet that opens or closes asks again, up to 10 s each; after a rollback to a build without the marker each one loads the HTML page.
**Verdict: confirmed.** Fixed: one minute of rest after a failure; test changed to pin it.

## Finding 2 — P2 — no test builds the real shell
`test/widgets/web_update_bar_test.dart` drew its own copy; a swapped or full-height Column in the router would stay green.
**Verdict: confirmed.** Fixed: the shell is `MainShell`, the tests build it, and one measures that without news the tabs and the page have their old place.

## Finding 3 — P3 — conditions that tell nobody when they end
`PushTap.typing` and the payment record are read only when the bar builds.
**Verdict: confirmed.** `PushTap.typing` is no longer asked: Edit Profile is a page on its tab, which the open-page rule sees. The payment record: the bar comes back at the next thing that happens; a delay, accepted.

## Finding 4 — P3 — a latch in `TabActivity` can stay set between tests
**Verdict: confirmed.** Latch removed; two notices in one frame are harmless.

## Finding 5 — P3 — a refresh does not wait for writes of the last instant
**Verdict: accepted as is.** The same as the browser's own reload; what is owed to the cloud is marked in Hive and sent after the start.

## Finding 6 — P3 — after a rollback the bar offers an older version
**Verdict: accepted as is.** It is the version that is live.

## Finding 7 — P3 — a comment under `lib/` changes the id
**Verdict: accepted in the plan.**

## Founder triage notes
Accepted by the author under the founder's delegation (2026-12-16); each finding read against the code. The reviewer's list of breaks went into the mutation run.

## Tuning entry
- **2027-01-01** - blast-radius account - 7 findings; 0 false_alarm; tuning: none.
