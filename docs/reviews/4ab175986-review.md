---
reviewed_at: 2026-12-29T20:50:00+05:30
staged_against: 4ab17598623c9b0c82be38bdf83321a6915ada77
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 9
verdict: accepted
---

# Code review: first month 6, who comes back

The SQL was read by a context-blind Sonnet seat before it went live; round 1 on e8cec8e5f and round 2 on 4ab175986, one
seat each. No P0, no P1.

## Finding 1 — P2 — an older app that was updated later counted as "did not come back"
- **file:line:** supabase/migrations/235_founder_first_month_counts.sql `next_unknown`
- **status:** fixed (judged for each person: no recorded day up to the day after joining)

## Finding 2 — P2 — nobody was told that the list of test accounts is empty
- **status:** fixed ("No test account is marked: testers are counted too.")

## Finding 3 — P2 (round 2) — no test held "opened on the day of joining only" apart from "older app"
- **file:line:** test/sql/founder_first_month_counts_local.sh
- **status:** fixed (the broken comparison now goes red)

## Finding 4 — P2 (round 2) — does the block push the end of the digest over Telegram's limit?
- **file:line:** supabase/functions/_shared/founder_digest_content.ts
- **status:** no_change_needed (measured: 958 characters without anything to report, 1,528 with a full block, limit 4,096; what fills it is a day with ten long alerts, as before)

## Finding 5 — P3 — deleted people were in the missed counts
- **status:** fixed

## Finding 6 — P3 — an account whose first-week marks never reached the server is called "older app"
- **status:** no_change_needed

## Finding 7 — P3 — rows without entries count as meals
- **status:** no_change_needed (rows of older apps; an emptied meal does not count)

## Finding 8 — P3 — "last week" is 8 to 2 days ago
- **status:** no_change_needed (agreed; in the plan)

## Finding 9 — P3 (round 2) — the first recorded day is taken over all accounts, test accounts too
- **status:** no_change_needed (it only decides when the two numbers appear; whoever is not known is said beside them)

## Tuning entry
- **2026-12-29** - blast-radius platform - 9 findings; 0 false_alarm; tuning: none.
