---
reviewed_at: 2026-12-02T17:05:00+05:30
staged_against: 73f58c57 (three-dot diff origin/main...73f58c57, PR #395); fix round b5c393a2, its own fresh seat; follow-up 83f73d59
blast_radius: platform
reviewer: claude-sonnet-via-skill (two fresh seats on the branch, then a third fresh seat on the fix commit; context-blind, read-only, mutations restored)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 18
verdict: accepted
verdict_note: no P0 or P1 in any seat; every finding fixed with a test and a red mutant where it is behaviour, or stated in the diagnose; the founder was not asked to triage (standing authorisation for this programme)
---

# Code Review (B-pass) - OI-538 Landing 4d-ii, PR #395

**Seat A** reviewed the server port: `_shared/plateau_scan.ts`, its reads, `weekly-report`'s tone, and the library.
**Seat B** reviewed the parity: the fixture, `set_rows.ts`, `dart_datetime.ts`, and the Dart test that runs the app's
own restore and scan. **Seat C** (fresh) reviewed the fix commit `b5c393a2` alone.

No seat found a case where the server calls a plateau the app would not. The findings were about evidence (a guard no
test reached), a community-name case and diagnosability.

## Seat A (server)

### A1 - P2 - guard_without_its_mirror
- **file:line:** `_shared/plateau_scan.ts` summaries cut, readiness cut, `loadActiveLibrary`
- **claim:** only the sets cut was pinned; mutants on the summaries cut, the readiness cut and the `is_active` filter survived.
- **status:** fixed (`b5c393a2`): a test per cut, `loadActiveLibrary` tests; all three mutants red.

### A2 - P2 - missing_input / writer_reader_drift
- **file:line:** `plateau_scan.ts` `isCompoundByExactName`; `exercise_repository.dart:51-65`; `sync_community.dart:524-535`
- **claim:** the app's exercise box also holds approved community rows (no type), and its key-ordered lookup can read one before the bundled row, so a lift can be not compound in the app and compound on the server.
- **status:** fixed (`b5c393a2`): the server reads approved community names; such a name is never compound (equal or quieter). Fixture case F proves the app's behaviour; a unit test with v5-shaped ids proves the rule.

### A3 - P2 - asserted pin is presence-only (tone precedence)
- **status:** fixed (`b5c393a2`): `toneInstructionFor`, its order tested; texts byte-identical to `origin/main`.

### A4 - P2 - function_exception_swallow (diagnosability)
- **status:** fixed (`b5c393a2`, `83f73d59`): a failed read logs its label only, checked against the real paged-fetch errors.

### A5 - P3 - an empty library answered "ok"
- **status:** fixed (`b5c393a2`): unavailable.

### A6 - P3 - the scan ran when its answer could not be used
- **status:** fixed (`b5c393a2`): the scan runs only when neither CEREMONIAL nor MIRROR applies.

### A7 - P3 - small drifts, none reachable with current data
- **status:** stated in the diagnose (each is unreachable with today's column types or makes the server quieter).

## Seat B (parity)

### B1 - P2 - the fixture never reached the rank cut or the unknown count
- **status:** fixed (`b5c393a2`): case F (a gapped set list with more rows than the count, a count of 0, a null exercise id). The first fixture still had exactly `count` rows, so the cut returned early and the mutant survived again; a fifth, heavier set fixed it. Both mutants red.

### B2 - P2 - no row on today-63
- **status:** fixed (`b5c393a2`): Boundary Lift starts on today-63 and is evaluated only if that day is in the window.

### B3 - P2 - no code-unit versus locale pair
- **status:** fixed (`b5c393a2`): `Zercher Squat Z` and `chin Row Z`, same span, in the app's own order.

### B4 - P3 - blast_radius_mismatch
- **status:** fixed (`b5c393a2`): the diagnose says platform, as the classifier does.

### B5 - P3 - writer_reader_drift (pre-existing prose cite)
- **status:** fixed (`b5c393a2`): `weekly-report/index.ts:106-115`.

### B6 - P3 - the zone-less fixture row needs an IST host
- **status:** fixed (`b5c393a2`): the Dart test asserts the zone first; under `TZ=UTC` it fails with "run this file with TZ=Asia/Kolkata".

## Seat C (the fix commit b5c393a2)

### C1 - P2 - the tone's inputs had only string pins
- **claim:** `hadRankPromotion == null` and `adherencePct: 100` in `index.ts` left every test green.
- **status:** fixed (`83f73d59`): the two definitions and the shorthand hand-over pinned; four mutants red.

### C2 - P3 - a throw in the scan aborted the whole report
- **status:** fixed (`83f73d59`): the default tone; tested.

### C3 - P3 - the label test used hand-written messages only
- **status:** fixed (`83f73d59`): the real paged-fetch error of each read.

### C4 - P3 - "equal or quieter" misses a row the device keeps after un-approval
- **status:** stated in the diagnose (the one louder case; rare, not reproducible from the cloud).

### C5 - P3 - registry cite one line short
- **status:** fixed (`83f73d59`).

## Mutants
18 in the final run, all red (the B-pass list plus the seat C survivors); the log is in the diagnose's mutation table.

## Founder triage notes
Not triaged by the founder: the standing authorisation for the OI-538 programme covers it, and no finding changes a
founder ruling.

## Tuning entry
- **2026-12-02** - blast-radius platform - 18 findings; 0 false_alarm; tuning: none to the skill text. Two first-run survivors after the fix came from fixtures that never reached the guarded line (a set list exactly at the bound; a community id that sorted first), and a third fresh seat on the fix commit found the tone wiring pinned by name only. The skill's "give every fix to a guard its own fresh seat" rule caught it; the lesson is in feedback_test_passes_for_wrong_reason_check_observability.md.
