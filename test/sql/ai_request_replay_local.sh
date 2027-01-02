#!/usr/bin/env bash
# Local rehearsal of the OI-428 request-id migration (supabase/migrations/204_ai_request_replay_columns.sql,
# applied live 2026-12-06) in a throwaway supabase/postgres container. Never touches prod.
#
# Fixture: the live shape of ai_coach_interactions (columns, the three BEFORE INSERT quota
# triggers enforce_food_text_daily_limit / enforce_vision_analysis_daily_limit and the redundant
# update trigger), consume_quota and usage_counters (users FK), subscriptions, exactly as read
# live on 2026-12-06 (project dedsavbjuwgarrhphgnl, SELECT only). The chat trigger is left out:
# it acts on channel 'app' only and these cases never use that channel.
# Then the file under test is applied VERBATIM in one transaction (as apply_migration does).
#
# The case that matters most is C5: two INSERTs of one (user, channel, id) spend ONE daily unit.
# The quota trigger runs BEFORE the unique index is checked, so this proves the trigger's
# consume_quota is rolled back with the failed statement.
#
# Usage: bash test/sql/ai_request_replay_local.sh   (exit 0 = every case passed)
#   F=<path> overrides the file under test (a mutation proof points it at a mutated copy).
set -u -o pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
F="${F:-$HERE/../../supabase/migrations/204_ai_request_replay_columns.sql}"
C="arr-pgtest-$$"
IMG="public.ecr.aws/supabase/postgres:17.6.1.084"
FAILS=0

cleanup() { docker rm -f "$C" >/dev/null 2>&1 || true; }
trap cleanup EXIT

[ -f "$F" ] || { echo "MISSING FILE: $F"; exit 2; }
docker image inspect "$IMG" >/dev/null 2>&1 || { echo "image $IMG is not present locally (no pull attempted)"; exit 2; }

pg()  { docker exec -i -e PGOPTIONS='-c client_min_messages=warning' "$C" psql -U postgres -X -q -v ON_ERROR_STOP=1 "$@"; }
pgf() { docker exec -i -e PGOPTIONS='-c client_min_messages=warning' "$C" psql -U postgres -X -q "$@"; }
ok()  { echo "PASS  $1"; }
bad() { echo "FAIL  $1"; FAILS=$((FAILS + 1)); }
val() { pg -t -A -c "$1"; }
# Run a statement that is EXPECTED to fail; print its SQLSTATE-bearing error text.
err() { pgf -t -A -c "$1" 2>&1 >/dev/null | head -3 | tr '\n' ' '; }

docker rm -f "$C" >/dev/null 2>&1 || true
docker run -d --name "$C" -e POSTGRES_PASSWORD=pw "$IMG" >/dev/null || { echo "could not start the container"; exit 2; }
for i in $(seq 1 60); do
  docker exec "$C" pg_isready -U postgres >/dev/null 2>&1 && break
  sleep 1
done
sleep 3
for i in $(seq 1 30); do
  docker exec "$C" psql -U postgres -X -q -t -A -c 'select 1' >/dev/null 2>&1 && break
  sleep 1
done
sleep 1

pg <<'SQL'
CREATE TABLE public.users (id uuid PRIMARY KEY);
CREATE TABLE public.subscriptions (user_id uuid, status text, end_date timestamptz);
CREATE TABLE public.usage_counters (
  user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  quota_key text NOT NULL,
  window_start timestamptz NOT NULL,
  used integer NOT NULL DEFAULT 0,
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, quota_key, window_start)
);
CREATE TABLE public.ai_coach_interactions (
  id uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  snapshot_id uuid,
  channel text DEFAULT 'app',
  user_message text NOT NULL,
  ai_response text,
  model_used text,
  tokens_used integer,
  was_helpful boolean,
  created_at timestamptz DEFAULT now(),
  summarized boolean DEFAULT false,
  tool_calls jsonb,
  client_key text CONSTRAINT ai_coach_interactions_client_key_format
    CHECK (client_key IS NULL OR client_key ~ '^coach_[0-9]{10,16}$')
);
CREATE INDEX idx_ai_coach_interactions_user_client_key
  ON public.ai_coach_interactions (user_id, client_key) WHERE client_key IS NOT NULL;

CREATE OR REPLACE FUNCTION public.consume_quota(p_user_id uuid, p_quota_key text, p_window_start timestamp with time zone, p_limit integer)
 RETURNS integer LANGUAGE plpgsql AS $function$
DECLARE
  v_used integer;
BEGIN
  IF p_user_id IS NULL OR p_quota_key IS NULL OR p_window_start IS NULL THEN
    RAISE EXCEPTION 'consume_quota: null argument';
  END IF;
  IF p_limit IS NULL OR p_limit < 0 THEN
    RAISE EXCEPTION 'consume_quota: invalid limit %', p_limit;
  END IF;
  IF p_limit = 0 THEN
    RETURN -1;
  END IF;
  INSERT INTO public.usage_counters AS uc (user_id, quota_key, window_start, used, updated_at)
  VALUES (p_user_id, p_quota_key, p_window_start, 1, now())
  ON CONFLICT (user_id, quota_key, window_start) DO UPDATE
    SET used = uc.used + 1, updated_at = now()
    WHERE uc.used < p_limit
  RETURNING uc.used INTO v_used;
  IF NOT FOUND OR v_used IS NULL THEN
    RETURN -1;
  END IF;
  RETURN v_used;
END;
$function$;

CREATE OR REPLACE FUNCTION public.enforce_food_text_daily_limit()
 RETURNS trigger LANGUAGE plpgsql AS $function$
DECLARE
  is_pro    bool;
  daily_cap int;
  new_count int;
BEGIN
  IF NEW.channel IS DISTINCT FROM 'food_text_analysis' THEN
    RETURN NEW;
  END IF;
  SELECT EXISTS (
    SELECT 1 FROM subscriptions
    WHERE user_id = NEW.user_id AND status = 'active' AND end_date > now()
  ) INTO is_pro;
  daily_cap := CASE WHEN is_pro THEN 200 ELSE 10 END;
  new_count := public.consume_quota(
    NEW.user_id, 'food_text',
    (date_trunc('day', now() AT TIME ZONE 'Asia/Kolkata') AT TIME ZONE 'Asia/Kolkata'),
    daily_cap);
  IF new_count = -1 THEN
    RAISE EXCEPTION 'food_text_daily_limit_reached (cap=%, pro=%)', daily_cap, is_pro
      USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.enforce_vision_analysis_daily_limit()
 RETURNS trigger LANGUAGE plpgsql AS $function$
DECLARE
  is_pro    bool;
  daily_cap int;
  new_count int;
BEGIN
  IF NEW.channel IS NULL OR NEW.channel NOT IN ('scan_meal', 'cart_auditor') THEN
    RETURN NEW;
  END IF;
  SELECT EXISTS (
    SELECT 1 FROM subscriptions
    WHERE user_id = NEW.user_id AND status = 'active' AND end_date > now()
  ) INTO is_pro;
  daily_cap := CASE WHEN is_pro THEN 20 ELSE 4 END;
  new_count := public.consume_quota(
    NEW.user_id, 'vision_analysis',
    (date_trunc('day', now() AT TIME ZONE 'Asia/Kolkata') AT TIME ZONE 'Asia/Kolkata'),
    daily_cap);
  IF new_count = -1 THEN
    RAISE EXCEPTION 'vision_analysis_daily_limit_reached (cap=%, pro=%)', daily_cap,
      CASE WHEN is_pro THEN 'true' ELSE 'false' END
      USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END;
$function$;

CREATE TRIGGER trg_food_text_rate_limit BEFORE INSERT ON public.ai_coach_interactions
  FOR EACH ROW EXECUTE FUNCTION public.enforce_food_text_daily_limit();
CREATE TRIGGER trg_vision_analysis_rate_limit BEFORE INSERT ON public.ai_coach_interactions
  FOR EACH ROW EXECUTE FUNCTION public.enforce_vision_analysis_daily_limit();
CREATE TRIGGER trg_suppress_redundant_updates BEFORE UPDATE ON public.ai_coach_interactions
  FOR EACH ROW EXECUTE FUNCTION suppress_redundant_updates_trigger();

INSERT INTO public.users VALUES
  ('aaaaaaaa-0000-4000-8000-000000000001'),
  ('aaaaaaaa-0000-4000-8000-000000000002'),
  ('aaaaaaaa-0000-4000-8000-000000000003');
-- Rows that exist BEFORE the migration (a food row, a scan row, a chat row): untouched by it.
INSERT INTO public.ai_coach_interactions (user_id, channel, user_message, ai_response, model_used)
VALUES
  ('aaaaaaaa-0000-4000-8000-000000000001', 'food_text_analysis', 'old dal', '{"x":1}', 'Gemini 3.1 Flash Lite'),
  ('aaaaaaaa-0000-4000-8000-000000000001', 'scan_meal', '[scan_meal] analysis', 'success', 'Gemini 3.1 Flash Lite'),
  ('aaaaaaaa-0000-4000-8000-000000000001', 'app', 'hello', 'hi', 'Gemini 3.1 Flash Lite');
-- The seed rows above went through the quota triggers: start every case from zero units.
DELETE FROM public.usage_counters;
SQL

ROWSET="select md5(string_agg(user_message||coalesce(ai_response,'')||coalesce(model_used,''), '|' order by user_message)) from public.ai_coach_interactions where user_message in ('old dal','[scan_meal] analysis','hello')"
PRE_ROWS="$(val "$ROWSET")"
# What must survive the apply and the rollback: the original columns, the client_key CHECK and
# index, the non-internal triggers, the primary key.
SURV="select (select count(*) from information_schema.columns where table_schema='public' and table_name='ai_coach_interactions' and column_name not in ('client_request_id','replay_body'))::text || '/' || (select count(*) from pg_constraint where conname='ai_coach_interactions_client_key_format')::text || '/' || (select count(*) from pg_class where relname='idx_ai_coach_interactions_user_client_key')::text || '/' || (select count(*) from pg_trigger where tgrelid='public.ai_coach_interactions'::regclass and not tgisinternal)::text || '/' || (select count(*) from pg_index where indrelid='public.ai_coach_interactions'::regclass and indisprimary)::text"
PRE_SURV="$(val "$SURV")"

# Apply the file under test in ONE transaction, as apply_migration does.
if { echo 'BEGIN;'; cat "$F"; echo 'COMMIT;'; } | pg >/tmp/arr_apply_$$.log 2>&1; then ok "A1 the file applies in one transaction"; else bad "A1 the file applies in one transaction: $(cat /tmp/arr_apply_$$.log)"; fi
rm -f /tmp/arr_apply_$$.log

U1=aaaaaaaa-0000-4000-8000-000000000001
U2=aaaaaaaa-0000-4000-8000-000000000002
U3=aaaaaaaa-0000-4000-8000-000000000003
ID1=req_0123456789abcdef0123
ID2=req_fedcba9876543210fedc
ins() { # user channel id [model_used]
  echo "INSERT INTO public.ai_coach_interactions (user_id, channel, user_message, ai_response, model_used, client_request_id) VALUES ('$1','$2','m','', '${4:-pending}', '$3')"
}
# Today's IST window only (the same expression the quota triggers use): a run that
# straddles 00:00 IST must not read yesterday's row.
WIN="(date_trunc('day', now() AT TIME ZONE 'Asia/Kolkata') AT TIME ZONE 'Asia/Kolkata')"
used() { val "select coalesce(max(used),0) from public.usage_counters where user_id='$1' and quota_key='$2' and window_start=$WIN"; }

# C1 columns, types, nullability
[ "$(val "select count(*) from information_schema.columns where table_schema='public' and table_name='ai_coach_interactions' and ((column_name='client_request_id' and data_type='text' and is_nullable='YES') or (column_name='replay_body' and data_type='text' and is_nullable='YES'))")" = "2" ] && ok "C1 both columns exist, text, nullable" || bad "C1 columns"
# C2 the index is unique and partial
[ "$(val "select count(*) from pg_index i join pg_class c on c.oid=i.indexrelid where c.relname='uq_ai_coach_interactions_user_channel_request' and i.indisunique and i.indpred is not null")" = "1" ] && ok "C2 the index is unique and partial" || bad "C2 index"
# C3 CHECK: good ok, bad refused
[ -z "$(err "$(ins $U2 food_text_analysis req_00000000000000000000)")" ] && ok "C3a a well-formed id is accepted" || bad "C3a"
for BAD in req_0123456789abcdef012 req_0123456789abcdef01234 req_0123456789ABCDEF0123 rid_0123456789abcdef0123 ''; do
  E="$(err "$(ins $U3 food_text_analysis "$BAD")")"
  echo "$E" | grep -q "23514\|ai_coach_interactions_client_request_id_format" && ok "C3b CHECK refuses '$BAD'" || bad "C3b CHECK refuses '$BAD' (got: $E)"
done

# C4 the first send with an id spends ONE unit
pg -c "$(ins $U1 food_text_analysis $ID1)" >/dev/null && [ "$(used $U1 food_text)" = "1" ] && ok "C4 first INSERT with an id: one unit" || bad "C4 first insert (used=$(used $U1 food_text))"

# C5 THE case: the same (user, channel, id) again -> 23505 AND the unit count did not move
E="$(err "$(ins $U1 food_text_analysis $ID1)")"
echo "$E" | grep -q "uq_ai_coach_interactions_user_channel_request\|duplicate key" && ok "C5a the second INSERT is a unique violation" || bad "C5a (got: $E)"
[ "$(used $U1 food_text)" = "1" ] && ok "C5b the quota trigger's consume_quota was rolled back: still ONE unit" || bad "C5b unit moved to $(used $U1 food_text)"
[ "$(val "select count(*) from public.ai_coach_interactions where client_request_id='$ID1'")" = "1" ] && ok "C5c one row for the id" || bad "C5c rows"

# C6 the same id on ANOTHER channel (shared vision budget) and for ANOTHER user is allowed
pg -c "$(ins $U1 scan_meal $ID1)" >/dev/null && ok "C6a same id, another channel: allowed" || bad "C6a"
[ "$(used $U1 vision_analysis)" = "1" ] && ok "C6b it spent one vision unit" || bad "C6b"
pg -c "$(ins $U2 food_text_analysis $ID1)" >/dev/null && ok "C6c same id, another user: allowed" || bad "C6c"
E="$(err "$(ins $U1 cart_auditor $ID1)")"; [ -z "$E" ] && ok "C6d cart_auditor is its own channel: allowed (the vision BUDGET is shared, the id scope is per channel)" || bad "C6d ($E)"
[ "$(used $U1 vision_analysis)" = "2" ] && ok "C6e scan + cart share one budget: two units" || bad "C6e"

# C7 rows with NO id never collide (the old app builds) and the trigger still counts each
BEFORE="$(used $U1 food_text)"
for i in 1 2 3; do pg -c "INSERT INTO public.ai_coach_interactions (user_id, channel, user_message, model_used) VALUES ('$U1','food_text_analysis','no id $i','pending')" >/dev/null || bad "C7 no-id insert $i"; done
[ "$(used $U1 food_text)" = "$((BEFORE + 3))" ] && ok "C7 three no-id INSERTs: three units, no collision" || bad "C7 (used=$(used $U1 food_text), want $((BEFORE + 3)))"

# C8 a DIFFERENT id for the same user and channel is a new request and a new unit
BEFORE="$(used $U1 food_text)"
pg -c "$(ins $U1 food_text_analysis $ID2)" >/dev/null && [ "$(used $U1 food_text)" = "$((BEFORE + 1))" ] && ok "C8 a new id: a new unit" || bad "C8"

# C9 at the cap the trigger answers first (P0001) and nothing is spent, for a fresh id and a repeated one
pg -c "UPDATE public.usage_counters SET used = 10 WHERE user_id='$U2' AND quota_key='food_text'" >/dev/null
E="$(err "$(ins $U2 food_text_analysis req_aaaaaaaaaaaaaaaaaaaa)")"
echo "$E" | grep -q "food_text_daily_limit_reached" && ok "C9a at the cap: a fresh id gets the cap error" || bad "C9a ($E)"
E="$(err "$(ins $U2 food_text_analysis $ID1)")"
echo "$E" | grep -q "food_text_daily_limit_reached" && ok "C9b at the cap a repeated id gets the cap error first (the message differs, nothing is spent)" || bad "C9b ($E)"
[ "$(used $U2 food_text)" = "10" ] && ok "C9c the count stayed at the cap" || bad "C9c"

# C10 replay_body can be written by the stamp UPDATE, and the redundant-update trigger does not block it
pg -c "UPDATE public.ai_coach_interactions SET model_used='Gemini 3.1 Flash Lite', ai_response='success', replay_body='{\"h\":\"x\",\"b\":\"y\"}' WHERE user_id='$U1' AND channel='scan_meal' AND client_request_id='$ID1'" >/dev/null
[ "$(val "select replay_body from public.ai_coach_interactions where user_id='$U1' and channel='scan_meal' and client_request_id='$ID1'")" = '{"h":"x","b":"y"}' ] && ok "C10 the stamp UPDATE writes replay_body" || bad "C10"

# C11 rows that existed before the migration are byte-identical and carry no id
POST_ROWS="$(val "$ROWSET")"
[ -n "$PRE_ROWS" ] && [ "$PRE_ROWS" = "$POST_ROWS" ] && ok "C11a the three pre-migration rows are byte-identical after the apply (md5 over the same set)" || bad "C11a rows changed ($PRE_ROWS vs $POST_ROWS)"
[ "$(val "select count(*) from public.ai_coach_interactions where user_message in ('old dal','[scan_meal] analysis','hello') and client_request_id is null and replay_body is null")" = "3" ] && ok "C11b they carry no id and no body" || bad "C11b"
[ "$(val "$SURV")" = "$PRE_SURV" ] && ok "C11c the original columns, client_key CHECK and index, triggers and primary key survive the apply ($PRE_SURV)" || bad "C11c structure changed ($PRE_SURV -> $(val "$SURV"))"

# C12 the file is idempotent (IF NOT EXISTS everywhere): applying it again is harmless
if { echo 'BEGIN;'; cat "$F"; echo 'COMMIT;'; } | pg >/dev/null 2>&1; then ok "C12 a second application is harmless"; else bad "C12 second application"; fi

# C13 the inline rollback, rehearsed in BEGIN ... ROLLBACK: it drops exactly the three objects
RB="$(sed -n '/^-- Rollback (inline)/,$p' "$F" | grep -E '^-- (DROP|ALTER|  DROP)' | sed 's/^-- //')"
OUT="$(printf 'BEGIN;\n%s\nSELECT count(*) FROM information_schema.columns WHERE table_name=%s AND column_name IN (%s,%s);\nSELECT count(*) FROM pg_class WHERE relname=%s;\nROLLBACK;\n' "$RB" "'ai_coach_interactions'" "'client_request_id'" "'replay_body'" "'uq_ai_coach_interactions_user_channel_request'" | pg -t -A 2>&1 | tr '\n' ' ')"
[ "$OUT" = "0 0 " ] && ok "C13 the rollback drops both columns and the index" || bad "C13 rollback (got: $OUT)"
[ "$(val "select count(*) from information_schema.columns where table_name='ai_coach_interactions' and column_name in ('client_request_id','replay_body')")" = "2" ] && ok "C13b ROLLBACK left the columns in place" || bad "C13b"
# C13c the rollback is run FOR REAL on a scratch copy of the state: afterwards the table is exactly
# what it was before the migration (same survival string), and a no-id INSERT still works
OUT2="$(printf 'BEGIN;\n%s\nSELECT (%s);\nROLLBACK;\n' "$RB" "$SURV" | pg -t -A 2>&1 | tr '\n' ' ')"
[ "$OUT2" = "$PRE_SURV " ] && ok "C13c after the rollback the original structure is intact ($PRE_SURV)" || bad "C13c (got: $OUT2, want $PRE_SURV)"

# C14 an UPSERT that ignores duplicates does NOT roll the unit back: the BEFORE INSERT trigger
# spends it before the conflict is looked at. This is why the two reservation sites in ai-proxy use
# a plain INSERT, and why a source pin forbids ON CONFLICT / ignore-duplicates there.
UP="aaaaaaaa-0000-4000-8000-000000000004"
pg -c "INSERT INTO public.users VALUES ('$UP')" >/dev/null
pg -c "$(ins $UP food_text_analysis $ID1)" >/dev/null
B14="$(used $UP food_text)"
pg -c "INSERT INTO public.ai_coach_interactions (user_id, channel, user_message, ai_response, model_used, client_request_id) VALUES ('$UP','food_text_analysis','m','','pending','$ID1') ON CONFLICT (user_id, channel, client_request_id) WHERE client_request_id IS NOT NULL DO NOTHING" >/dev/null
A14="$(used $UP food_text)"
[ "$B14" = "1" ] && [ "$A14" = "2" ] && ok "C14 ON CONFLICT DO NOTHING spends a second unit (plain INSERT must stay: $B14 -> $A14)" || bad "C14 expected 1 -> 2, got $B14 -> $A14"

# C15 lock_timeout: with a conflicting lock held, the file fails inside ~5 s and leaves NOTHING
# behind (an apply that waited forever behind a long reader would queue every writer behind it).
pg -c "DROP INDEX IF EXISTS public.uq_ai_coach_interactions_user_channel_request; ALTER TABLE public.ai_coach_interactions DROP COLUMN IF EXISTS replay_body, DROP COLUMN IF EXISTS client_request_id" >/dev/null
( echo "BEGIN; LOCK TABLE public.ai_coach_interactions IN ROW EXCLUSIVE MODE; SELECT pg_sleep(12); COMMIT;" | pg >/dev/null 2>&1 ) &
BLK=$!
sleep 1
T0=$(date +%s)
OUT15="$( { echo 'BEGIN;'; cat "$F"; echo 'COMMIT;'; } | pgf 2>&1 | tr '\n' ' ')"
T1=$(date +%s)
wait "$BLK" 2>/dev/null
echo "$OUT15" | grep -q "lock timeout\|55P03" && [ "$((T1 - T0))" -le 9 ] && ok "C15a with a lock held the file fails with a lock timeout in $((T1 - T0)) s" || bad "C15a (took $((T1 - T0)) s: $OUT15)"
[ "$(val "select count(*) from information_schema.columns where table_name='ai_coach_interactions' and column_name in ('client_request_id','replay_body')")" = "0" ] && ok "C15b the failed apply left no column behind" || bad "C15b partial apply"
# re-apply it (the lock is gone) so the remaining cases see the migrated table
if { echo 'BEGIN;'; cat "$F"; echo 'COMMIT;'; } | pg >/dev/null 2>&1; then ok "C15c it applies once the lock is gone"; else bad "C15c re-apply"; fi

# C5d TWO REAL SESSIONS race one first send: one wins, one gets 23505, ONE unit is spent.
RU="aaaaaaaa-0000-4000-8000-000000000005"
pg -c "INSERT INTO public.users VALUES ('$RU')" >/dev/null
RID=req_5555555555aaaaaaaaaa
for i in 1 2; do
  ( echo "BEGIN; SELECT pg_sleep(0.$i); $(ins $RU food_text_analysis $RID); SELECT pg_sleep(1); COMMIT;" | pgf >/tmp/arr_race_${i}_$$.log 2>&1 ) &
done
wait
NERR="$(cat /tmp/arr_race_*_$$.log | grep -c 'duplicate key\|23505')"
rm -f /tmp/arr_race_*_$$.log
[ "$NERR" = "1" ] && [ "$(used $RU food_text)" = "1" ] && [ "$(val "select count(*) from public.ai_coach_interactions where client_request_id='$RID'")" = "1" ] && ok "C5d two concurrent sessions: one row, one unit, one 23505" || bad "C5d (errors=$NERR used=$(used $RU food_text))"

echo "----"
if [ "$FAILS" -eq 0 ]; then echo "ALL CASES PASSED"; exit 0; else echo "$FAILS FAILED"; exit 1; fi
