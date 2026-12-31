---
reviewed_at: 2027-01-01T01:26:45+05:30
staged_against: e9441186e0d316e34fb412fc4d99a7020079297b
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value, truth_of_sentences]
findings_count: 4
verdict: accepted
---

# Code Review — leaving the service (PR 768)

Reviewed on the committed head, CI green with the sweeps. No P0, no P1.

## Finding 1 — P2 — writer_reader_drift
- **file:line:** lib/features/profile/providers/leaving_facts_provider.dart:14
- **claim:** the open section keeps the facts alive while a workout is finished on another tab; the delete page then names the old count and rank.
- **verification:** `flutter test test/profile/leaving_section_test.dart` ("a workout finished while the section stood open") with the invalidate removed: 64 instead of 65.
- **fix:** the tap on "Delete account" asks again first; a promotion (it invalidates the profile) rebuilds the facts.
- **status:** accepted, fixed

## Finding 2 — P3 — writer_reader_drift (registry cites)
- **file:line:** docs/sot_registry.yaml:8727, 17436, 19947
- **claim:** ranges shifted by this diff.
- **verification:** every structured range of every changed file mapped through the diff: six moved (the seat listed three).
- **status:** accepted, fixed

## Finding 3 — P3 — truth of a sentence
- **file:line:** lib/features/profile/services/leaving_words.dart:82
- **claim:** a granted plan read "without a refund", as if it had been bought.
- **verification:** `leaving_words_test.dart` "given, not bought: the end alone".
- **status:** accepted, fixed (`kBoughtPlans`)

## Finding 4 — P3 — missing state
- **file:line:** lib/features/profile/services/leaving_words.dart:74
- **claim:** a purchase made during the free referral days and not confirmed yet is not mentioned.
- **verification:** `leaving_words_test.dart` "bought during the free days, not confirmed yet".
- **status:** accepted, fixed

## Breaks run
Nine, each red in a named test: body talk ignored; restore guard removed; an absent count read as 0; an unknown rank read as the first; referral as bought; the box for a free user; the subtitle gone while closed; unknown flags as none; the facts not asked again.

## Tuning entry
- **2027-01-01** - blast-radius platform - 4 findings; 0 false_alarm; tuning: none (a page opened from a section that stays alive on another tab: ask again at the tap, under writer_reader_drift).
