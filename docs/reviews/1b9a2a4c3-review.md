---
reviewed_at: 2027-01-02T08:04:33+05:30
staged_against: 1b9a2a4c33e96285acd0289ec2ce9e2daeb6023b
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [every_call_old_against_new_by_script, tone_by_code_path, helpers_with_a_default, lost_comments, payment_untouched, large_text_on_a_small_phone, repointed_tests, registry_rows, merge_with_the_open_branches]
findings_count: 10
verdict: accepted
---

# Code review: one look for every message, PR 783

Verdict of the seat: converges after 1 and 2, with a decision on 5. No P0 or P1. By script: text, duration, floating, action, key and messenger are the same on all 125.

1. **P2, SHARE AS PDF in gold on green, contrast 1.2.** The caller asks for gold. **Fixed:** on green and red the action is dark whoever asks; a test with an explicit gold.
2. **P2, the microphone's failures were plain.** **Fixed.**
3. **P3, doubtful tones.** **Fixed** where something was refused: both daily limits, "That meal changed", the expired suggestion, no camera on web, a target or plan that changed meanwhile. Kept plain: a move that is partly done, a newer value kept, a picture not chosen, an exercise already there. Nothing failed.
4. **P3, two helpers were green unless told.** **Fixed:** they must be told.
5. **P2, three messages outside the paywall speak of PRO.** Kept: the payment PR is the paywall and the payment service (7 messages), which are untouched; the words of these three are unchanged.
6. **P3, coloured borders, bold and the blue notice are gone.** As approved on the page.
7. **P3, the key sits on the bar, not on its text.** Kept, the test follows.
8. **P3, comments.** The reason for `persist: false` is in the shared piece. Kept.
9. **P2, merge.** PR 780 touches the same registry rows, PR 782 the same line of `delete_account_screen.dart`. **At the sync with main:** rows mapped again and compared by text.
10. **P3, the tone test saw only literal texts.** **Fixed:** constants and the helpers too.

The seat also reported an overflow of SHARE AS PDF at 320 px with large letters. Not real: the test font's letters are squares. With DM Sans it fits at 1, 1.5 and 2 times, now a test.

## Breaks

Six, one test red each: small text, pale text on colour, a gold action by default, a caller's gold kept, a literal failure on the plain bar, a failure from a constant on the plain bar.

## Tuning entry

- **2027-01-02** - blast-radius account - 10 findings; 1 false_alarm; tuning: when a shared piece picks colours, test it with a caller that passes its own; measure widths with the app's font, never with the test font.
