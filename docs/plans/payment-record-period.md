# The kept payment record: how long, and counted from when

Founder's go in chat 2027-01-02: the sentence, the live database change, then the merge. Tier L, catastrophic (SECURITY DEFINER). Execution: inline.

## 1. What is wrong (diagnose `c8d15e`)
- `private.keep_payment_record()` (migration 242) keeps a record 8 years from `GREATEST(start_date, created_at)`. `upsert_play_subscription` leaves `start_date` of a running Play plan at its FIRST purchase, so after three years of renewals the newest payment is kept for five.
- The business is a company (founder 2027-01-02). Companies Act 2013 s.128(5) asks for the books of the eight financial years before the current one: a payment of 1 April 2026 stays until 31 March 2035, almost nine years.

## 2. The change
One `CREATE OR REPLACE FUNCTION` and a table comment: `supabase/local/drafts/payment_record_period.sql`.
- Last payment: web = `GREATEST(start_date, created_at)`, one row a payment. Play = the later of that and `COALESCE(store_expires_at, end_date)` less one month or one year, and never later than today: an absurd end date neither keeps a record for ever nor stops the deletion.
- `keep_until` = 31 March that ends the last payment's financial year, in India's time, plus eight years.
- The app's sentence: "If you ever paid: a record of your payments, without your name, for up to 9 years. Indian law requires it."
Unchanged: what is copied, for whom, the clean-up, the rights, the trigger itself.

## 3. Known limits
- Older payments of a Play plan that ended and was bought again are not in the row; the order id finds them at Google. As before.
- Days of grace move only `end_date`, never `store_expires_at` (`revenuecat_mirror.ts`), so they do not count. When no expiry is known the end of the plan is read, and a few days of grace can then keep a record a year longer at the turn of a financial year. Never shorter.
- A record past its time is thrown away by the next deletion of a paying account (242), not on the day. Unchanged.
- The record holds no amount: the amounts are in the monthly reports of Google and Razorpay, which the founder keeps.

## 4. Existing code checked
Reused: the trigger, the table and the clean-up of 242; the rehearsal script (extended, not copied). No helper for a financial year exists in `lib/`, `supabase/` or `scripts/` (searched `financial`, `fiscal`, `3 months`); one expression in one function needs none. Read for the dates: migrations 161 and 187, `razorpay-webhook`, `verify-payment`, `revenuecat_mirror.ts`.

## 5. Steps
Rehearse locally with breaks → PR, CI → two plan reviews, code review, Hermes → reserve the number (`scripts/mint_migration.sh`) → count the kept records live (one there is corrected first) → apply live, read back → move the draft to `supabase/migrations/` byte for byte, delete the draft, ledger; a tripwire entry only if that test turns red → merge. After the merge the founder changes the website's privacy page from 8 to 9 years (not in this repository; told 2027-01-02). Rollback: a new migration with the function and the table comment of 242; records written meanwhile only stay longer. No row exists yet, so none has to be corrected (read live 2027-01-02: 0).

## 6. Found by GitHub's first run
The check for a leftover draft (`restore_bundle_one_statement_test.dart`) took a new version of a live function for a forgotten draft. A draft now names the migration it replaces (`-- Replaces:`); beside anything later it is still red. It must name the newest migration that makes the same thing. Breaks, all noticed: its own migration there, no such line, a file that does not exist, an older one named, two of one number.

## 7. The tests
`test/sql/account_delete_billing_local.sh` by hand, 22 breaks, all noticed. GitHub, on every pull request and a real database: `scripts/ci/delete_account_check.py` deletes an account with a payment on the web and a Google Play plan that renewed, and reads how long both records stay; red with the function of 242.
