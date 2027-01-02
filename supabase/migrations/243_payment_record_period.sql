-- Intent: A deleted account's payment record is kept until eight financial years after the one of the LAST payment have ended (Companies Act 2013, s.128(5)), not eight years after the first purchase of a Google Play plan that renewed.
-- Destructive?: no   -- replaces one trigger function; no row, table, grant or policy changes
-- Rollback strategy: inline   -- a new migration with the function and the table comment of 242; records written meanwhile only stay longer
-- Linked diagnose-doc: c8d15e   -- docs/diagnoses/2027-01-02-payment-record-kept-too-short-c8d15e.md
-- Replaces: 242_account_delete_billing.sql
--
-- start_date of a running Play plan stays the FIRST purchase (upsert_play_subscription), so the last payment is read from
-- the end of the paid period, less one period. A web payment has one row each: its own date stands.
-- Only monthly and yearly exist (upsert_play_subscription refuses others): a longer plan needs its own period here.
-- Records kept before this are not corrected: the table was empty when it was applied.

CREATE OR REPLACE FUNCTION private.keep_payment_record()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_last_paid timestamp;  -- in India
  v_period    interval := CASE WHEN OLD.plan = 'yearly' THEN interval '1 year' ELSE interval '1 month' END;
BEGIN
  -- Only what was paid: not free days, and not a tester's purchase at Google.
  IF OLD.razorpay_payment_id IS NULL AND NOT (OLD.store IS NOT DISTINCT FROM 'play' AND OLD.store_environment IS NOT DISTINCT FROM 'PRODUCTION') THEN
    RETURN NULL;
  END IF;
  v_last_paid := GREATEST(OLD.start_date, OLD.created_at) AT TIME ZONE 'Asia/Kolkata';
  IF OLD.store IS NOT DISTINCT FROM 'play' THEN
    -- Nobody has paid in the future: an absurd end date neither keeps a record for ever nor stops the deletion.
    v_last_paid := GREATEST(v_last_paid,
      (LEAST(COALESCE(OLD.store_expires_at, OLD.end_date), now() + v_period) AT TIME ZONE 'Asia/Kolkata') - v_period);
  END IF;
  INSERT INTO public.payment_records_kept (subscription_id, plan, start_date, end_date, paid_at, razorpay_order_id,
      razorpay_payment_id, razorpay_subscription_id, store, store_product_id, store_transaction_id, keep_until)
  VALUES (OLD.id, OLD.plan, OLD.start_date, OLD.end_date, OLD.created_at, OLD.razorpay_order_id,
      OLD.razorpay_payment_id, OLD.razorpay_subscription_id, OLD.store, OLD.store_product_id, OLD.store_original_transaction_id,
      -- 31 March that ends the financial year (April to March) of the last payment, and eight more years.
      (date_trunc('year', v_last_paid - interval '3 months') + interval '9 years 3 months' - interval '1 day')::date)
  ON CONFLICT (subscription_id) DO NOTHING;
  -- What is past its time goes with the next deletion; the table is small and needs no job of its own.
  DELETE FROM public.payment_records_kept WHERE keep_until < (now() AT TIME ZONE 'Asia/Kolkata')::date;
  RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION private.keep_payment_record() FROM PUBLIC, anon, authenticated;

COMMENT ON TABLE public.payment_records_kept IS
  'Payments of deleted accounts, kept until eight financial years after the one of the last payment have ended (Companies Act s.128(5)). No user id, name or email, but not anonymous: the payment id leads to the person at Razorpay or Google.';
