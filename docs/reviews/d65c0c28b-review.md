---
reviewed_at: 2026-12-30T07:50:00+05:30
staged_against: d65c0c28b526e41f1586da54effed541852a0eb1
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 11
verdict: accepted
---

# Code review: PR 748, one free body fat estimate

Three passes by one context-blind reviewer: the branch at `c072cad6`, the fix
commit `0cf39d15`, then `d65c0c28`. No P0. The one P1 was in a fix and is fixed.

## First pass (`c072cad6`)

1. **P2** A new PRO user who had spent the free estimate waited 30 days. **Fixed:** founder rule 2026-12-30, PRO is up to 3 a day (migration 238).
2. **P2** A free account at its 15 tries was told "try again tomorrow". **Fixed:** "later".
3. **P2** No test of the function's refusals. **Fixed:** `refusalBeforeScan` / `refusalFor` with tests.
4. **P3** A failed profile read, or no date of birth, said "for adults". **Fixed:** 5xx, and "add your date of birth".
5. **P3** A result the database refused held the reservation for 5 minutes. **Fixed.**
6. **P3** A web PNG over 2.25 MB was refused. **Fixed:** 8,000,000 characters.
7. **P3** A lapsed PRO was not offered the free estimate. **Fixed** (see the delta pass).
8. **P3** The used-up message sat behind the paywall, and every tap asked for a photo again. **Fixed:** a dialog, and the phone remembers.
9. **P3** A comment in migration 237 says the app reads its row. **Recorded** in the SoT entry; an applied file is not edited.

## Delta pass (`0cf39d15`)

10. **P1** The offer of finding 7 never ran (`return` before it). **Fixed** in `d65c0c28`, with a test.
11. **P2** The phone marked the free estimate spent after any scan it asked for. **Fixed:** only on `free_used` or the server's `free_spent`.

## Third pass (`d65c0c28`)

No P0, P1 or P2; migration 238 safe to apply over 237 (it was applied after this
report). P3 notes: the 5 daily tries include failures, so three failed photos
leave 2 estimates that day (accepted); a rollback must roll the function back
with the two SQL functions (plan); two out-of-date comments (**fixed**).

## Tuning entry
- **2026-12-30** - blast-radius platform - 11 findings; 0 false_alarm; tuning: lens 6 gains the return-before-the-follow-up sub-check.
