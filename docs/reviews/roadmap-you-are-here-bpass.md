---
reviewed_at: 2026-12-11T14:30:00+05:30
staged_against: 86517617b
blast_radius: feature
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, unawaited_no_error_sink, guard_without_its_mirror, asserted_fixture_value]
findings_count: 4
verdict: accepted
verdict_note: one fresh read-only reviewer on the pushed head 86517617b (PR 503). No P0 or P1. All four P2 findings fixed on the branch; the coordinator re-ran the affected tests and the mutations listed below.
---

# Code Review: roadmap-you-are-here (PR 503)

Plan `docs/plans/roadmap-marker-follows-rank.md` (two plan reviews, converged). Diagnose `c7d5a1`. Decisions the reviewer was told not to re-open: the marker follows the rank held, SD2 above SD1, the tag wording, shown always.

## Finding 1 — P2 — guard_without_its_mirror / test teeth
- **file:line:** phase_roadmap_screen.dart `_kRowCodes` and the `_ladder` rows; the widget tests.
- **claim:** two hand-kept lists (marker slots, rendered rows) were not proven equal: only 5 of 11 ranks had a widget test, and `roadmapNextRowCode` was asserted at 6 ordinals.
- **verification:** `phase_roadmap_deployment_test.dart` "every rank renders exactly one marker, and the tag sits on the next rank row" and the loop over `kRankLadder` for `roadmapNextRowCode`.
- **status:** accepted, fixed.

## Finding 2 — P2 — guard semantics
- **file:line:** `roadmapSafeNextTag` and its call in `build`.
- **claim:** `getNextRank()` is null at the top rank, and `getNextRank()?.daysUntilEligible` turned that into `NEXT RANK` (no next rank conflated with gates met); harmless only while no row follows Capt.
- **verification:** pure test `roadmapSafeNextTag(() => null)` is null; the guard now takes `RankInfo?`.
- **status:** accepted, fixed. Mutation M9 (null read mapped to NEXT RANK): red.

## Finding 3 — P2 — writer_reader_drift (reactivity)
- **file:line:** `build`.
- **claim:** the rank is read imperatively, so a promotion that lands while the screen is open is not shown until it is reopened.
- **verification:** a `userProfileProvider` watch was added and tested: a corrupt stored profile makes that provider rethrow, and the screen's pre-existing `weekIdentityProvider` fails first on the same data, so the watch cannot be tested alone and adds a red-screen path.
- **status:** accepted, resolved by removing the watch and stating the limitation (plan section 6), the same as the screen's other reads.

## Finding 4 — P2 — test teeth
- **file:line:** phase_roadmap_shell_test.dart, the pin test.
- **claim:** nothing proved the guard is wired at the screen: the shell test never made `getNextRank` throw, and the pin is presence-only.
- **verification:** shell test "getNextRank throws (a non-numeric deployments_complete)": asserts the premise (the service throws), then marker at LS, no tag, no exception.
- **status:** accepted, fixed. Mutation M8b (guard bypassed in `build`): the shell test is red as well as the pin.

## Checked and clean
Registry cites for the screen (all mapped through the diff); every rank code against `kRankLadder` (11 ordinals, 10 rows, SD2 none); `roadmapNextRowCode` equals `getNextRank` for every ordinal; one marker at most (slots are mutually exclusive, the const key cannot collide); a failed `getCurrentRank` shows SD2 and the tag lands on SD1 (stated); the year band sits after the marker for PO/MCPO/SubLt holders (coherent); hold week, free user and phase 1 do not move the marker; no references to the deleted helpers remain; strings inline match the file's convention.

## Founder triage notes
None: no finding was a product decision.

## Tuning entry
- **2026-12-11** - blast-radius feature - 4 findings; 0 false_alarm; tuning: none to the lens set. Worth keeping in lens 6: a guard over a nullable read must say what null MEANS (no next rank versus gates met), and an extra provider watch added "for reactivity" is a new failure path to test, not a free improvement.
