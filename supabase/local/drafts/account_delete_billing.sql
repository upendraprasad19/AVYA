-- Intent: Two tables for the deletion of an account that pays: billing_stop_jobs (renewals of a deleted account that could not be stopped yet, tried every hour) and payment_records_kept (what tax law makes us keep of a payment, without name or user id), filled by a trigger when a subscriptions row is deleted.
-- Destructive?: no   -- two new tables, one new function, one AFTER DELETE trigger; no existing row, grant or policy changes
-- Rollback strategy: inline   -- the block at the end
-- Linked diagnose-doc: 9be2d6   -- docs/diagnoses/2027-01-02-delete-leaves-billing-running-9be2d6.md

-- ---------------------------------------------------------------------
-- Plan docs/plans/delete-cancels-subscription.md.
--
-- Why a trigger and not a step of delete-account: the rows go by ON DELETE CASCADE from public.users, and an account can also
-- be deleted by hand in the dashboard. SECURITY DEFINER because the trigger of a cascaded row runs as supabase_auth_admin,
-- which may not write here: without it every account with a payment would be undeletable (OI-752, migration 225).
-- It is not caught on purpose: a payment record that cannot be kept stops the deletion, and that is heard of (OI-753).
-- ---------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.billing_stop_jobs (
  user_id                   uuid PRIMARY KEY,
  razorpay_subscription_ids text[] NOT NULL DEFAULT '{}',
  play                      boolean NOT NULL,
  play_txn                  text,
  reason                    text NOT NULL,
  attempts                  integer NOT NULL DEFAULT 0,
  created_at                timestamptz NOT NULL DEFAULT now(),
  last_tried_at             timestamptz
);
COMMENT ON TABLE public.billing_stop_jobs IS
  'Renewals of deleted accounts that could not be stopped. Written by delete-account, worked off and deleted by revenuecat-reconcile. user_id has no foreign key: the account is gone.';
ALTER TABLE public.billing_stop_jobs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.billing_stop_jobs FROM PUBLIC, anon, authenticated;

CREATE TABLE IF NOT EXISTS public.payment_records_kept (
  subscription_id         uuid PRIMARY KEY,
  plan                    text NOT NULL,
  start_date              timestamptz NOT NULL,
  end_date                timestamptz NOT NULL,
  paid_at                 timestamptz,
  razorpay_order_id       text,
  razorpay_payment_id     text,
  razorpay_subscription_id text,
  store                   text,
  store_product_id        text,
  store_transaction_id    text,
  kept_since              timestamptz NOT NULL DEFAULT now(),
  keep_until              date NOT NULL
);
COMMENT ON TABLE public.payment_records_kept IS
  'Payments of deleted accounts, kept for 8 years for tax law. No user id, name or email, but not anonymous: the payment id leads to the person at Razorpay or Google.';
ALTER TABLE public.payment_records_kept ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.payment_records_kept FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.keep_payment_record()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  -- Only what was paid: not free days, and not a tester's purchase at Google.
  IF OLD.razorpay_payment_id IS NULL AND NOT (OLD.store IS NOT DISTINCT FROM 'play' AND OLD.store_environment IS NOT DISTINCT FROM 'PRODUCTION') THEN
    RETURN NULL;
  END IF;
  INSERT INTO public.payment_records_kept (subscription_id, plan, start_date, end_date, paid_at, razorpay_order_id,
      razorpay_payment_id, razorpay_subscription_id, store, store_product_id, store_transaction_id, keep_until)
  VALUES (OLD.id, OLD.plan, OLD.start_date, OLD.end_date, OLD.created_at, OLD.razorpay_order_id,
      OLD.razorpay_payment_id, OLD.razorpay_subscription_id, OLD.store, OLD.store_product_id, OLD.store_original_transaction_id,
      ((GREATEST(OLD.start_date, OLD.created_at) AT TIME ZONE 'Asia/Kolkata') + interval '8 years')::date)
  ON CONFLICT (subscription_id) DO NOTHING;
  -- What is past its time goes with the next deletion; the table is small and needs no job of its own.
  DELETE FROM public.payment_records_kept WHERE keep_until < (now() AT TIME ZONE 'Asia/Kolkata')::date;
  RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION private.keep_payment_record() FROM PUBLIC, anon, authenticated;

-- The one statement that waits for a lock of a live table. In a DO block the limit holds however this file is applied.
DO $mig$
BEGIN
  SET LOCAL lock_timeout = '5s';
  CREATE OR REPLACE TRIGGER trg_keep_payment_record
    AFTER DELETE ON public.subscriptions
    FOR EACH ROW EXECUTE FUNCTION private.keep_payment_record();
END;
$mig$;

DO $$
BEGIN
  IF has_table_privilege('authenticated', 'public.billing_stop_jobs', 'SELECT')
     OR has_table_privilege('anon', 'public.payment_records_kept', 'SELECT')
     OR has_table_privilege('authenticated', 'public.payment_records_kept', 'SELECT')
     OR NOT has_table_privilege('service_role', 'public.billing_stop_jobs', 'INSERT, SELECT, UPDATE, DELETE') THEN
    RAISE EXCEPTION 'grants of the billing tables are wrong';
  END IF;
END;
$$;

-- ROLLBACK (the kept records are lost with the table: copy them first)
-- DROP TRIGGER IF EXISTS trg_keep_payment_record ON public.subscriptions;
-- DROP FUNCTION IF EXISTS private.keep_payment_record();
-- DROP TABLE IF EXISTS public.payment_records_kept;
-- DROP TABLE IF EXISTS public.billing_stop_jobs;
