---
reviewed_at: 2027-01-01T09:20:00+05:30
staged_against: 7f2ee4bb20afaaed5bbfab77b7e4087c76ef0fde
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, function_exception_swallow, unawaited_no_error_sink, blast_radius_mismatch, secrets_in_tree, rendering_and_access]
findings_count: 15
verdict: accepted
---

# Code Review: 7f2ee4bb2 (calm-coach-look)

Two fresh reviewers, no context: behaviour, and drawing with access and papers. No P0, no P1.

## Finding 1 — P2 — the upload half of the new guards had no test that could fail
Five guards taken out one by one left the suite green. **Confirmed.** Fixed: `test/ai_coach/coach_photo_waits_test.dart` runs the whole path (real screen, stand-in picker, loopback Storage); each of the five breaks is red there.

## Finding 2 — P2 — `drawVertices(..., BlendMode.dst)` could draw black on another renderer
**No defect.** The SDK says `dst` uses only the vertex colours, and the suggested `src` would use only the paint. Looked at in a release web build: gold.

## Finding 3 — P3 — "one photo at a time" began only after the system picker closed
**Confirmed.** Fixed: `_photoUnderWay`, from the tap to the end.

## Finding 4 — P3 — Retry, chips and NEXT RANK did nothing during an upload
**Confirmed.** Fixed: an upload counts as a turn for the whole screen, so they are away while it runs.

## Finding 5 — P3 — the repeated jump could fight a finger
**Confirmed.** Fixed: it stops when the list is being dragged; broken once, red. `keepBottomAfterChip` needs no repeat: it acts only within 16 dp of an end that is laid out.

## Finding 6 — P3 — the send arrow never faded
**Confirmed.** Fixed: the key stands on the outer child.

## Finding 7 — P3 — the picture stays soft with no messages; soft while the keyboard is open
**As designed.** No messages means no session, and the screen is left then. With the keyboard open the thread is longer than its room.

## Finding 8 — P3 — the error bubble was see-through over bright water
**Confirmed.** Fixed: opaque; tested.

## Finding 9 — P3 — the time of a bubble with more than words stood at the left
**Confirmed.** Fixed; the bubble stays as wide as its widest part (found in the second look).

## Finding 10 — P3 — a stale registry range
**Confirmed.** Fixed, with the lines in the two diagnose-docs.

## Finding 11 — P3 — a comment still named the paperclip
**Confirmed.** Fixed.

## Finding 12 — P3 — the plan said the days provider watches the auth token
**Confirmed.** Words fixed; the account is read at each ask.

## Finding 13 — P3 — a web window being resized decodes the picture at each width
**Confirmed.** Fixed: steps of 64 pixels.

## Finding 14 — P3 — small tap areas and no button for a screen reader; the header shrinks with very large text
**Confirmed** for RETRY, SAVE PHOTO, NO THANKS and PHOTO FAILED (older than this change). Fixed: 44 dp and told as buttons. The header shrinking is the plan's choice.

## Finding 15 — not checked by the reviewer — the + sheet with large text on a small phone
Checked: "workout" broke inside the word at 1.3. Fixed: two and two with large text; tested at 1.0, 1.3 and 2.0.

## Second look, on the fixes (2282a90a4)
One P3: the time's place stretched a short failed answer to full width (354 dp for "Hi"). Fixed and tested. Nothing else.

## After the reviews, from a red run on GitHub
The finger test depended on the hour (a day label among its rows). With fixed dates and an end checked from both sides it showed a real flaw: after a guess that was too long the list stood 328 px PAST its end, and the repeat looked only at "short of the end". Fixed; each part broken once, red.

## Tuning entry
- **2027-01-01** - blast-radius account - 15 findings; 1 false_alarm (finding 2); tuning: an end reached by a guess is checked from both sides (`closeTo`, never `lessThan`).
