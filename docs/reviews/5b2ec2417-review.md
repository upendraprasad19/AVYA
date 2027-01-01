---
reviewed_at: 2027-01-01T08:52:18+05:30
staged_against: 5b2ec24178f7a1e933bf3d97fcdb512dae56382e
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, function_exception_swallow, unawaited_no_error_sink, blast_radius_mismatch, secrets_in_tree]
findings_count: 7
verdict: accepted
---

# Code Review — 5b2ec2417 (play-update-prompt)

Fresh reviewer, no context, the whole diff against main. No P0, no P1.

## Finding 1 — P2 — nothing tests the places where the code meets the plugin and the app
Google's full-screen window instead of the quiet one, an empty stream, the default "in front", a swapped source of the bar: each would leave every test green.
**Verdict: confirmed.** Fixed: a test over the plugin's own channels, one of the default, one of the app's own bar.

## Finding 2 — P2 — the first harmless error hides a real one
**Verdict: confirmed.** Fixed: each step and code once per start; the event is now `play_update_failed` and names the step.

## Finding 3 — P3 — a start that fails by its answer is not reported
**Verdict: confirmed.** Fixed and tested.

## Finding 4 — P3 — an answer after `dispose`
**Verdict: no defect.** The one instance lives as long as the app.

## Finding 5 — P3 — no catch around `act` in the bar
**Verdict: no defect.** Every call to the plugin inside it is caught; `listen` on the plugin's stream does not throw.

## Finding 6 — P3 — a screen reader is not told that the line appeared
**Verdict: confirmed.** Fixed: a live region, for both platforms.

## Finding 7 — P3 — a download that ends in the background can wait ten minutes for its line
**Verdict: as designed.** Google's window itself sends the app away and back: a look at each return would take the download back before it began.

## Tuning entry
- **2027-01-01** - blast-radius platform - 7 findings; 2 false_alarm (findings 4, 5); tuning: none.
