#!/bin/sh
# Local proof of the account_delete_billing migration: the payment record that stays when an account goes, and who may see
# the two tables. Its payments are of 2023 to 2026: move them on before April 2031, when the first record is past its time. LOCAL ONLY: it creates and drops one database inside ONE docker container, never the live project.
#
#   sh test/sql/account_delete_billing_local.sh [file]        (then it breaks the file and expects to fail)
set -eu
CONTAINER=adb-pgtest
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
MIG=$(ls "$ROOT"/supabase/migrations/*_account_delete_billing.sql 2>/dev/null | head -1 || true)
PERIOD=$(ls "$ROOT"/supabase/migrations/*_payment_record_period.sql 2>/dev/null | head -1 || true)
WORK=$(mktemp -d)
# The function of 242 is replaced by 243: both are applied, in their order.
cat "$MIG" "${PERIOD:-$ROOT/supabase/local/drafts/payment_record_period.sql}" >"$WORK/both.sql"
FILE="${1:-$WORK/both.sql}"
trap 'rm -rf "$WORK"' EXIT
if ! docker ps --format '{{.Names}}' | grep -qx "$CONTAINER"; then
  docker start "$CONTAINER" >/dev/null 2>&1 ||
    docker run -d --name "$CONTAINER" -e POSTGRES_PASSWORD=adblocal public.ecr.aws/supabase/postgres:17.6.1.084 >/dev/null
  for _ in $(seq 1 60); do docker exec "$CONTAINER" pg_isready -U postgres -h 127.0.0.1 >/dev/null 2>&1 && break; sleep 2; done
  sleep 5
fi
as() { who=$1; db=$2; shift 2; docker exec -i -e PGPASSWORD=adblocal -e PGOPTIONS=--client-min-messages=warning "$CONTAINER" psql -U "$who" -h 127.0.0.1 -q -At -v ON_ERROR_STOP=1 -d "$db" "$@"; }

checks() {  # checks <file>
  as postgres postgres -c "drop database if exists adb" -c "create database adb" >/dev/null
  as supabase_admin adb >/dev/null <<'SQL'
GRANT ALL ON SCHEMA public TO postgres;
CREATE SCHEMA app_auth AUTHORIZATION supabase_auth_admin;
CREATE TABLE app_auth.users (id uuid PRIMARY KEY);
ALTER TABLE app_auth.users OWNER TO supabase_auth_admin;
GRANT USAGE ON SCHEMA app_auth TO postgres; GRANT SELECT, INSERT, REFERENCES ON app_auth.users TO postgres;
CREATE SCHEMA private AUTHORIZATION postgres;
SQL
  as postgres adb >/dev/null <<'SQL'
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON TABLES TO anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA private GRANT EXECUTE ON FUNCTIONS TO anon, authenticated, service_role;
GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;
CREATE TABLE public.users (id uuid PRIMARY KEY REFERENCES app_auth.users ON DELETE CASCADE);
CREATE TABLE public.subscriptions (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid NOT NULL REFERENCES public.users ON DELETE CASCADE,
  plan text NOT NULL, status text, start_date timestamptz NOT NULL, end_date timestamptz NOT NULL, created_at timestamptz DEFAULT now(),
  razorpay_order_id text, razorpay_payment_id text, razorpay_subscription_id text, store text, store_product_id text,
  store_original_transaction_id text, store_environment text, store_expires_at timestamptz);
INSERT INTO app_auth.users SELECT ('00000000-0000-4000-8000-00000000000' || n)::uuid FROM generate_series(1, 3) n;
INSERT INTO public.users SELECT id FROM app_auth.users;
SQL
  for n in 1 2; do as postgres adb --single-transaction <"$1" >"$WORK/out" 2>&1 || { echo "apply $n: $(tail -2 "$WORK/out")"; return 1; }; done
  is() { got=$(as "$4" adb -c "$3" 2>&1 | tail -1); [ "$got" = "$2" ] || { echo "$1: got [$got], expected [$2]"; return 1; }; }
  U=00000000-0000-4000-8000-00000000000
  as postgres adb >/dev/null <<SQL
INSERT INTO public.subscriptions (user_id, plan, start_date, end_date, created_at, razorpay_payment_id, store, store_product_id, store_original_transaction_id, store_environment, store_expires_at) VALUES
 ('${U}1', 'monthly', '2023-03-31 20:00+00', '2023-04-30', '2023-03-31 20:00+00', 'pay_web', NULL, NULL, NULL, NULL, NULL),
 ('${U}1', 'monthly', '2023-03-31 18:00+00', '2023-04-30', '2023-03-31 18:00+00', 'pay_march', NULL, NULL, NULL, NULL, NULL),
 ('${U}1', 'monthly', '2024-03-31 06:00+00', '2024-04-30', '2024-03-31 06:00+00', 'pay_leap', NULL, NULL, NULL, NULL, NULL),
 ('${U}1', 'monthly', '2024-03-30', '2024-04-30', '2024-04-02', 'pay_late', NULL, NULL, NULL, NULL, NULL),
 ('${U}1', 'monthly', '2023-05-01', '2026-05-01 03:00+00', '2023-05-01', NULL, 'play', 'avya_pro', 'GPA.renewed', 'PRODUCTION', '2026-05-01'),
 ('${U}1', 'monthly', '2023-05-01', '2026-06-01', '2023-05-01', NULL, 'play', 'avya_pro', 'GPA.no_expiry', 'PRODUCTION', NULL),
 ('${U}1', 'monthly', '2024-01-01', '2025-05-02', '2024-01-01', NULL, 'play', 'avya_pro', 'GPA.grace', 'PRODUCTION', '2025-04-15'),
 ('${U}1', 'monthly', '2024-01-01', '2025-04-30 22:00+00', '2024-01-01', NULL, 'play', 'avya_pro', 'GPA.night', 'PRODUCTION', '2025-04-30 19:00+00'),
 ('${U}1', 'monthly', '2024-04-01 10:00+00', '2024-04-20', '2024-04-01 10:00+00', NULL, 'play', 'avya_pro', 'GPA.short', 'PRODUCTION', '2024-04-20'),
 ('${U}1', 'yearly', '2023-05-01', '2024-05-01', '2023-05-01', NULL, 'play', 'avya_pro', 'GPA.real', 'PRODUCTION', '2024-05-01'),
 ('${U}1', 'yearly', '2023-05-01', '294276-01-01', '2023-05-01', NULL, 'play', 'avya_pro', 'GPA.absurd', 'PRODUCTION', NULL),
 ('${U}1', 'monthly', '2023-05-01', '2023-06-01', '2023-05-01', NULL, 'play', 'avya_pro', 'GPA.test', 'SANDBOX', '2023-06-01'),
 ('${U}1', 'monthly', '2023-05-01', '2023-06-01', '2023-05-01', NULL, 'play', 'avya_pro', 'GPA.unknown', NULL, '2023-06-01'),
 ('${U}1', 'referral_trial', '2023-05-01', '2023-05-08', '2023-05-01', NULL, NULL, NULL, NULL, NULL, NULL),
 ('${U}2', 'monthly', '2023-05-01', '2023-06-01', '2023-05-01', 'pay_other', NULL, NULL, NULL, NULL, NULL);
UPDATE public.subscriptions SET razorpay_order_id = 'order_late', razorpay_subscription_id = 'sub_late' WHERE razorpay_payment_id = 'pay_late';
INSERT INTO public.payment_records_kept (subscription_id, plan, start_date, end_date, keep_until) VALUES
 (gen_random_uuid(), 'past its time', now(), now(), current_date - 2), (gen_random_uuid(), 'in its time', now(), now(), current_date + 2),
 (gen_random_uuid(), 'today, in its time', now(), now(), (now() AT TIME ZONE 'Asia/Kolkata')::date);
SQL
  # The way the sign-in service does it: its own role, over the cascade.
  is 'the account goes' gone "DELETE FROM app_auth.users WHERE id = '${U}1'; SELECT 'gone'" supabase_auth_admin || return 1
  is 'nothing of theirs is left' 0 "SELECT count(*) FROM public.subscriptions WHERE user_id = '${U}1'" postgres || return 1
  is 'what was paid stays, and nothing else' 'GPA.absurd,GPA.grace,GPA.night,GPA.no_expiry,GPA.real,GPA.renewed,GPA.short,pay_late,pay_leap,pay_march,pay_web' "SELECT string_agg(coalesce(razorpay_payment_id, store_transaction_id), ',' ORDER BY coalesce(razorpay_payment_id, store_transaction_id) COLLATE \"C\") FROM public.payment_records_kept WHERE plan NOT LIKE '% time'" postgres || return 1
  is 'paid on 1 April in India: eight years after that financial year' 2032-03-31 "SELECT keep_until FROM public.payment_records_kept WHERE razorpay_payment_id = 'pay_web'" postgres || return 1
  is 'paid on 31 March in India: the financial year before' 2031-03-31 "SELECT keep_until FROM public.payment_records_kept WHERE razorpay_payment_id = 'pay_march'" postgres || return 1
  is 'the same in a leap year' 2032-03-31 "SELECT keep_until FROM public.payment_records_kept WHERE razorpay_payment_id = 'pay_leap'" postgres || return 1
  is 'two dates: the later one' 2033-03-31 "SELECT keep_until FROM public.payment_records_kept WHERE razorpay_payment_id = 'pay_late'" postgres || return 1
  is 'a plan that renewed counts from its last payment' 2035-03-31 "SELECT keep_until FROM public.payment_records_kept WHERE store_transaction_id = 'GPA.renewed'" postgres || return 1
  is 'a yearly plan counts from its payment, not from its end' 2032-03-31 "SELECT keep_until FROM public.payment_records_kept WHERE store_transaction_id = 'GPA.real'" postgres || return 1
  is 'no expiry known: the end of the plan is read' 2035-03-31 "SELECT keep_until FROM public.payment_records_kept WHERE store_transaction_id = 'GPA.no_expiry'" postgres || return 1
  is 'days of grace are not a payment; paid in March' 2033-03-31 "SELECT keep_until FROM public.payment_records_kept WHERE store_transaction_id = 'GPA.grace'" postgres || return 1
  is 'renewed after midnight of 1 April in India' 2034-03-31 "SELECT keep_until FROM public.payment_records_kept WHERE store_transaction_id = 'GPA.night'" postgres || return 1
  is 'a first period shorter than a month counts from its purchase' 2033-03-31 "SELECT keep_until FROM public.payment_records_kept WHERE store_transaction_id = 'GPA.short'" postgres || return 1
  is 'an absurd end is taken for a payment of today' t "SELECT keep_until <= (now() + interval '9 years')::date FROM public.payment_records_kept WHERE store_transaction_id = 'GPA.absurd'" postgres || return 1
  is 'each column holds its own' 'order_late|sub_late|2024-03-30|2024-04-02|2024-04-30' "SELECT concat_ws('|', razorpay_order_id, razorpay_subscription_id, start_date::date, paid_at::date, end_date::date) FROM public.payment_records_kept WHERE razorpay_payment_id = 'pay_late'" postgres || return 1
  is 'the function has no search path to play with' '{"search_path=\"\""}' "SELECT proconfig FROM pg_proc WHERE proname = 'keep_payment_record'" postgres || return 1
  is 'without the person' 0 "SELECT count(*) FROM public.payment_records_kept k WHERE k::text LIKE '%${U}1%'" postgres || return 1
  is 'what is past its time goes, the rest stays' 'in its time;today, in its time' "SELECT string_agg(plan, ';' ORDER BY plan) FROM public.payment_records_kept WHERE plan LIKE '% time'" postgres || return 1
  is 'an account without a payment goes too' gone "DELETE FROM app_auth.users WHERE id = '${U}3'; SELECT 'gone'" supabase_auth_admin || return 1
  is 'somebody else has lost nothing' 1 "SELECT count(*) FROM public.subscriptions" postgres || return 1
  for t in billing_stop_jobs payment_records_kept; do
    is "$t: rows are guarded" t "SELECT relrowsecurity FROM pg_class WHERE oid = 'public.$t'::regclass" postgres || return 1
    for r in anon authenticated; do
      is "$t: nothing for $r" f "SELECT has_table_privilege('$r', 'public.$t', 'SELECT') OR has_table_privilege('$r', 'public.$t', 'INSERT') OR has_table_privilege('$r', 'public.$t', 'DELETE')" postgres || return 1
    done
  done
  is 'nobody calls the function' f "SELECT has_function_privilege('authenticated', 'private.keep_payment_record()', 'EXECUTE') OR has_function_privilege('anon', 'private.keep_payment_record()', 'EXECUTE')" postgres || return 1
}

checks "$FILE" && echo "ok: $(basename "$FILE")" || exit 1
[ $# -eq 0 ] || exit 0
broken() {  # broken <what> <sed>
  sed "$2" "$FILE" >"$WORK/broken.sql"
  cmp -s "$FILE" "$WORK/broken.sql" && { echo "the break did not apply: $1"; exit 1; }
  if said=$(checks "$WORK/broken.sql"); then echo "NOT noticed: $1"; exit 1; fi
  echo "noticed: $1 ($said)"
}
broken 'the caller'"'"'s rights' 's/^SECURITY DEFINER$/SECURITY INVOKER/'
broken 'testers are kept too' "s/ AND OLD.store_environment IS NOT DISTINCT FROM 'PRODUCTION'//"
broken 'free days are kept too' 's/^    RETURN NULL;$/    NULL;/'
broken 'a year short' "s/interval '9 years 3 months'/interval '8 years 3 months'/"
broken 'the calendar year' "s/v_last_paid - interval '3 months'/v_last_paid/"
broken 'renewals are not seen' "s/^  IF OLD.store IS NOT DISTINCT FROM 'play' THEN/  IF false THEN/"
broken 'a yearly plan taken for a monthly one' "s/OLD.plan = 'yearly'/false/"
broken 'ninety days for three months' "s/v_last_paid - interval '3 months'/v_last_paid - interval '90 days'/"
broken 'the earlier of two dates' 's/GREATEST(OLD.start_date, OLD.created_at) AT/LEAST(OLD.start_date, OLD.created_at) AT/'
broken 'an absurd end' 's/LEAST(COALESCE(OLD.store_expires_at, OLD.end_date), now() + v_period)/COALESCE(OLD.store_expires_at, OLD.end_date)/'
broken 'a day too early thrown away' 's/keep_until < (now/keep_until <= (now/'
broken 'an environment nobody knows' "s/OLD.store_environment IS NOT DISTINCT FROM 'PRODUCTION'/OLD.store_environment IS DISTINCT FROM 'SANDBOX'/"
broken 'the wrong id' 's/OLD.razorpay_payment_id, OLD.razorpay_subscription_id/OLD.razorpay_payment_id, OLD.razorpay_order_id/'
broken 'the wrong date of payment' 's/OLD.end_date, OLD.created_at, OLD.razorpay/OLD.end_date, OLD.start_date, OLD.razorpay/'
broken 'an open search path' "/^SET search_path = ''$/d"
broken 'no expiry known' 's/COALESCE(OLD.store_expires_at, OLD.end_date)/COALESCE(OLD.store_expires_at, OLD.start_date)/'
broken 'grace is taken for a payment' 's/COALESCE(OLD.store_expires_at, OLD.end_date)/OLD.end_date/'
broken 'the purchase itself is not looked at' 's/v_last_paid := GREATEST(v_last_paid,$/v_last_paid := GREATEST(/'
broken 'a renewal by the day in London' "s/now() + v_period) AT TIME ZONE 'Asia\/Kolkata')/now() + v_period) AT TIME ZONE 'UTC')/"
broken 'the day in London' "s/OLD.created_at) AT TIME ZONE 'Asia\/Kolkata';/OLD.created_at) AT TIME ZONE 'UTC';/"
broken 'nothing is ever thrown away' '/DELETE FROM public.payment_records_kept/d'
broken 'no row security' 's/^ALTER TABLE public.payment_records_kept ENABLE.*$//'
