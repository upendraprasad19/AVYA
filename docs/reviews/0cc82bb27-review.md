---
reviewed_at: 2027-01-02T10:24:15+05:30
staged_against: 0cc82bb272e2b72e1f1f2231587229848c77de7c
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [every_button_old_against_new, disabled_and_double_taps, real_fonts_at_320_px_and_three_text_sizes, haptics, screen_reader_words, registry_rows, what_the_new_test_proves, merge_with_the_open_branches]
findings_count: 6
verdict: accepted
---

# Code review: every gold button is the standard button, PR 787

Verdict of the seat: no P0, no P1. All 24 buttons do what they did and close when they did.

1. **P2, ANALYSE & LOG could not be read at twice the text size** on a 320 px phone: the usage chip left it 102 px. **Fixed:** with large text the chip stands below the button. A test at three sizes.
2. **P3, DISPATCH TO INSTAGRAM / WHATSAPP is one line of about 9 px at 320 px.** Before, letters of 10 px. Kept.
3. **P3, at twice the text size the two buttons of a pair differ by 3 to 11 px in height.** At normal and 1.3 they are equal. Kept; the test's name now says so.
4. **P3, SAVE MEAL felt twice,** at the tap and when saved. **Fixed:** only when saved, as before.
5. **P3, four notes named the old words or letters.** **Fixed.**
6. **P3, a closed ANALYSE is a little less dim; REJECT's edge is fainter.** The standard button. Kept; REJECT is on the picture the founder has.

Used in a browser with the other parts: the first three sign-up steps, the install card, the targets box.

## Breaks

Three, one test red each: a closed button that acts, the touch turned round, the chip always beside the button.

## Tuning entry

- **2027-01-02** - blast-radius account - 6 findings; 0 false_alarm; tuning: a label that shrinks to fit never overflows, so no test complains: measure how small it gets beside its neighbours with large text.
