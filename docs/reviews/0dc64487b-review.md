---
reviewed_at: 2026-12-30T13:30:00+05:30
staged_against: 0dc64487b
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 5
verdict: accepted
---

# Code Review — body-fat-reminder (the Home body fat card)

## Finding 1 — P2 — guard_without_its_mirror
- **claim:** after an account switch the next account could see a card built from
  the previous account's server answer while its own read ran.
- **status:** fixed: the answer carries its owner. Test "the next account is not
  shown a card from the previous account's answer".

## Finding 2 — P2 — guard_without_its_mirror
- **claim:** the tape card was shown where no estimate is possible (a woman told
  to take only waist and neck; no sex or no height).
- **status:** fixed: needs sex and height; a woman's words name hips.

## Finding 3 — P3 — guard_without_its_mirror
- **claim:** the tape card returned right after the sizes had been measured.
- **status:** fixed: quiet while every needed size is under 30 days old.

## Finding 4 — P3 — guard_without_its_mirror
- **claim:** a minor, or no date of birth, never gets any card.
- **status:** kept on purpose (the photo is refused to them); recorded in the
  plan, v5 item 16.

## Finding 5 — P3 — writer_reader_drift
- **claim:** the card offered a photo the server would refuse after five tries in
  a day.
- **status:** fixed: `attempt_day` and `attempts` are read.

## Founder triage notes
Accepted under the standing merge approval of 2026-12-30.

## Tuning entry
- **2026-12-30** - blast-radius platform - 5 findings; 0 false_alarm; tuning: none.
