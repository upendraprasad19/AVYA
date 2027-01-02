# The kept payment record: how long, and counted from when

Founder's go in chat 2027-01-02: the sentence, the live database change, then the merge. Tier L, catastrophic (SECURITY DEFINER). Execution: inline.

## 1. What is wrong (diagnose `c8d15e`)
- `private.keep_payment_record()` (migration 242) keeps a record 8 years from `GREATEST(start_date, created_at)`. `upsert_play_subscription` leaves `start_date` of a running Play plan at its FIRST purchase, so after three years of renewals the newest payment is kept for five.
- The business is a company (founder 2027-01-02). Companies Act 2013 s.128(5) asks for the books of the eight financial years before the current one: a payment of 1 April 2026 stays until 31 March 2035, almost nine years.

## 2. The change
One `CREATE OR REPLACE FUNCTION` and a table comment: `supabase/local/drafts/payment_record_period.sql`.
- Last payment: web = `GREATEST(start_date, created_at)`, one row a payment. Play = the later of that and `COALESCE(store_expires_at, end_date)` less one month or one year.
- `keep_until` = 31 March that ends the last payment's financial year, in India's time, plus eight years.
- The app's sentence: "If you ever paid: a record of your payments, without your name, for up to 9 years. Indian law requires it."
Unchanged: what is copied, for whom, the clean-up, the rights, the trigger itself.

## 3. Known limits
- Older payments of a Play plan that ended and was bought again are not in the row; the order id finds them at Google. As before.
- A grace period moves `store_expires_at` on, so a record may be kept a year longer at the turn of a financial year. Never shorter.
- The record holds no amount: the amounts are in the monthly reports of Google and Razorpay, which the founder keeps.

## 4. Existing code checked
Reused: the trigger, the table and the clean-up of 242; the rehearsal script (extended, not copied). No helper for a financial year exists in `supabase/` (searched `financial`, `fiscal`, `3 months`); one expression in one function needs none.

## 5. Steps
Rehearse locally with breaks → PR, CI → two plan reviews, code review, Hermes → apply live, read back → move the draft to `supabase/migrations/`, ledger, tripwire → merge. Rollback: run the function of 242 again. No row exists yet, so none has to be corrected (read live 2027-01-02: 0).

## 6. Found by GitHub's first run
The check for a leftover draft (`restore_bundle_one_statement_test.dart`) took a new version of a live function for a forgotten draft. A draft now names the migration it replaces (`-- Replaces:`); beside anything later it is still red. Three breaks, all noticed: its own migration there, no such line, a file that does not exist.
