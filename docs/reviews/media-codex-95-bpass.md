---
reviewed_at: 2026-12-02T23:30:00+05:30
staged_against: b080d62c35b419abc67659261f609c7fc7f6e7db
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, secrets_in_tree, asserted_fixture_value, gate8_windows_path]
findings_count: 5
verdict: accepted
verdict_note: all five triaged; four fixed in the follow-up commit, one accepted as is because it reverses a recorded decision
---

# Code Review - media-codex-95 (library v31, 95 Codex animations), PR 401, head b080d62c

One fresh context-blind Sonnet reviewer on the committed three-dot diff, read-only commands only. CI on the head was green before dispatch.
No P0 or P1 findings. Recomputed from the data and found clean: the 95 ids and slugs, 872 rows, 860/859 table counts, 859 stills, the
sha256 literal (from the raw text, not Dart's `jsonEncode`), the plate_flags figures 642 / 72 / 146, the four re-cited SoT ranges, Gate 8's
`replaceAll` (a no-op on Linux), no secrets or metadata in the 95 stills.

## Finding 1 - P2 - writer_reader_drift
- **file:line:** docs/reference/exercise-library.md:16-17
- **claim:** still said "765 rows ... 623 new ... 142 old E rows"; only line 9 was updated.
- **verification:** `grep -nE "765 rows|623 new" docs/reference/exercise-library.md`
- **status:** fixed (860 / 642 / 2 / 218; heading "95 in v31").

## Finding 2 - P2 - writer_reader_drift
- **file:line:** docs/operations/EXERCISE_MEDIA.md:134
- **claim:** "held pairs (9 since seed 29 ...) and the 10 removal-slated" is stale (held is 1, removal-slated 0) and P4 is not mentioned.
- **verification:** `node -e 'const j=require("./docs/audit/library-old-rows-media-input.json");console.log(j.held.length,j.removal_slated.length)'`
- **status:** fixed (counts and one sentence on rule P4).

## Finding 3 - P3 - guard_without_its_mirror
- **file:line:** test/helpers/library_old_rows_input_checks.dart:136-137
- **claim:** the comment says "no entry has it" but the code now allows it with a non-blank `released_by`.
- **status:** fixed (comment reworded).

## Finding 4 - P3 - guard_without_its_mirror
- **file:line:** test/contracts/library_media_table_test.dart (P4 mirror group)
- **claim:** nothing pins the set of shaped entries to the eight rows; a ninth with any non-blank `released_by` would pass silently.
- **verification:** the new test computes the shaped entries from the real data and compares them with the eight ids (passes: 148 tests across the table and blast-radius files).
- **status:** fixed (new test).

## Finding 5 - P3 - blast_radius_mismatch
- **file:line:** docs/blast_radius.yaml
- **claim:** `scripts/data/library_batch_c_source.json` and `library_batch_c_media_map.json` are `feature` tier though they decide which rows and animations exist.
- **status:** false_alarm / accepted as is. `test/contracts/blast_radius_library_data_account_test.dart` ("3. mirrors") pins the media map as `feature` on purpose ("the builder, the map and a sibling tool stay feature"); adding the globs reddened that test, so the change was reverted. This PR is still `platform` through the library, the media table and `seed_service.dart`.

## Founder triage notes
Triaged by the author in session; the founder gave the go for upload and merge in chat on 2026-12-02.

## Tuning entry
- **2026-12-02** - blast-radius platform - 5 findings; 1 false_alarm (a recorded decision); tuning: none (the blast_radius lens should read the test that pins a tier before proposing a new glob).
