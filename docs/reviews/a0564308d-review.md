---
reviewed_at: 2026-12-24T03:05:00+05:30
staged_against: a0564308d
blast_radius: platform
reviewer: claude-sonnet-via-skill (one context-blind seat)
lens_set: [stale_cache, guard_without_its_mirror, swallowed_error_counts_as_success, asserted_fixture_value]
findings_count: 6
verdict: accepted
verdict_note: triaged by the author; no P0 or P1; both P2 fixed with tests, one P3 got a test, three P3 kept with the reason below; app only, no migration, no deploy
---

# Code review: ask the server once per app start (PR 625, a0564308d)

One seat, read-only. The commit had two red tests on CI: `ask_once_test.dart` closed the boxes while a local downgrade nobody waits for was still running. Fixed in the tests (a paying user by default, the one "none" case waits for its end); the app was right.

- **1 (P2):** the rank counted as confirmed although the account had no profile row on the server yet, so the write that changed nothing was never repeated. Fixed: confirmed only with a row. Test added.
- **2 (P2):** a subscription answer that could not be stored on the phone still counted as answered for 2 minutes. Fixed: an error takes the word back. Test added.
- **3 (P3):** the answer is not reset at a sign-out. Kept: it carries the user id, and a sign-in asks directly.
- **4 (P3):** a failed launch pull of the meals holds back the first resume pull for up to 2 minutes. Kept: the resume pull itself works the same way.
- **5 (P3):** a restore that ends during a sign-out can write the logo mark again; the only effect is a 1-second logo before the sign-in screen. Kept. A test now shows that a sign-out clears the mark.
- **6 (P3):** with a 1-second logo the background steps start beside `/restoring` instead of 1 to 2 s before it. Kept: a slow start already did that, and since step 4a-2 the sync waits for the reload anyway. To be seen on a phone.

Also added: the end of the single call, not only of the single reads. Checked and sound: every other caller of the subscription refresh asks as before, the payment grace windows, both switches, the fades (0.8 and 1.2 s).

20 harmful changes, one by one: all noticed. The invite summary was built and taken out before this review: an existing test says that Home is never throttled.

## Founder triage notes

None. The founder approved building and merging steps 4a-2 and 4b for this night once CI is green and the review accepted (2026-12-23 23:30 IST).

## Tuning entry

- **2026-12-24** - blast-radius platform - 6 findings; 0 false_alarm; tuning: none.
