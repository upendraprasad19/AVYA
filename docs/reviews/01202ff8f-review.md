---
reviewed_at: 2026-12-31T08:40:36+05:30
staged_against: 01202ff8f
blast_radius: platform
reviewer: two fresh claude-sonnet seats (server half, app half)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, user_facing_words]
findings_count: 14
verdict: accepted
---

# Code review: six sections under the Progress Review (OI-793)

No P0, no P1. Each finding was checked against the code before it was folded or refused.

## The server half

1. **P2, a free review written without sections in the days of the rollout.** Refused: an app that knows no sections gets exactly today's review, and the other order has the same gap (a new app on the old server writes one without them). Server first, merge right after it; before the store launch there are testing accounts only.
2. **P2, with `DISABLE_REVIEW_SECTIONS` on, a PRO user's review of the month is stored without sections.** Kept on purpose (plan D12): a switch that stops PRO reviews from being kept would cost more than the sections.
3. **P3, "furthest behind" with more done than planned.** Fixed: such a line is left out. Test in `sections_test.ts`.
4. **P3, lines were sent and not one could be read: "nothing to count yet" was stored for good.** Fixed: no sections then, and the one free review is shown and not stored. Test in `index_test.ts`. The rule file says it.
5. **P3, the body limit of 20,000 characters is wider than needed.** Kept: names in other scripts and later lines need room, and a body is read only after a valid login.
6. **P3, one line of telemetry when a new app meets the old server.** Refused: with the server first it does not happen.

## The app half

1. **P2, a red test** (`day 1: ...`): the lifts row has its line now. Test corrected.
2. **P2, the list of all reviews never asked for the photo list, and "not on this phone any more" was untrue there.** Fixed: it asks as the review's own screen does; the words are "This photo is not on this phone." Test.
3. **P3, a tap on the button looked dead while the photo list was on its way.** Fixed: the button says ONE MOMENT and is off. Test.
4. **P3, "Your first photo" is not the first with more than 400 photos.** Fixed in the words: "Your photos, then and now".
5. **P3, the old step card is hidden although the new section has no step.** Refused: both come from the same lines and both are cut at three, so a review with old steps always has new ones.
6. **P3, words.** Fixed: counts that read badly with 1, the sets the app cannot count, what a full day of food is, "Keep going as you are" taken out, "can be filled today". Kept: "Furthest behind your plan", a fact with the way out beside it.
7. **P3, an average of 800 to 1,199 kcal is shown beside the target.** Kept as planned (D10): under two thirds of the floor the food section is cut and the review is flagged.
8. **P3, the sections are worked out in one go when the screen opens, and an unreadable tape box fails the review.** Kept: the log on the same screen reads the same boxes, no delay was seen in the browser with 8 weeks of data (years of data: not measured), and a failed review can be tried again while a stored one with a hole cannot. The plan (D19) says it now.

## The second look (server seat, at 987f881b7)

No new fault. The refusal of app finding 5 was run: 48 reviews with old steps, each with a real new step. Two sentences still read badly with 1 ("1 of 1 workouts were not done", "0 of 1 sets a week"); the app never sends them with 1 (a slipping day and a muscle behind need several planned). The reason for keeping the 20,000 character limit is a judgement: the largest request the seat could build has 4,671.

## Breaks

Server, in a copy: the four new guards, each removed once, 1 or 2 tests red each. App: the button state and the list screen's request, each removed once, 1 test red each. The break that survived on GitHub before ("every lift") has a test that catches it.

## Tuning entry
- **2026-12-31** - blast-radius platform - 14 findings; 4 false_alarm; tuning: ask the seat to fill every new sentence with 1 and with a real name; that found six of the words.
