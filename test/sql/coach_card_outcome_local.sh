#!/usr/bin/env bash
# Local rehearsal of the OI-663 function set_coach_card_outcome (diagnose 6c3d9e)
# in a throwaway supabase/postgres container. Never touches prod.
#
# Fixture: a minimal public.users + public.ai_coach_interactions with the live
# table's shape for the columns that matter (user_id, tool_calls jsonb,
# created_at), own-row RLS for select / update as live, and the live BEFORE
# UPDATE trigger trg_suppress_redundant_updates (the built-in function). Then
# the SQL file is applied VERBATIM, twice, and each case runs as `authenticated`
# (or `anon`) with request.jwt.claims set, the way PostgREST calls an RPC.
#
# Usage: bash test/sql/coach_card_outcome_local.sh        (exit 0 = every case passed)
#        FSQL=<file> bash test/sql/coach_card_outcome_local.sh   (a mutated copy)
set -u -o pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
# The migration once it exists (after the founder's apply go), else the draft.
DEFAULT_SQL="$(ls "$ROOT"/supabase/migrations/[0-9][0-9][0-9]_coach_card_outcome.sql 2>/dev/null | head -1)"
[ -n "$DEFAULT_SQL" ] || DEFAULT_SQL="$HERE/coach_card_outcome_draft.sql"
FSQL="${FSQL:-$DEFAULT_SQL}"
C="oi663-pgtest"
IMG="public.ecr.aws/supabase/postgres:17.6.1.084"
FAILS=0

cleanup() { docker rm -f "$C" >/dev/null 2>&1 || true; }
trap cleanup EXIT

[ -f "$FSQL" ] || { echo "MISSING FILE: $FSQL"; exit 2; }
echo "rehearsing: $FSQL"
docker image inspect "$IMG" >/dev/null 2>&1 || { echo "image $IMG is not present locally (no pull attempted)"; exit 2; }

pg() { docker exec -i -e PGOPTIONS='-c client_min_messages=warning' "$C" psql -U postgres -X -q -v ON_ERROR_STOP=1 "$@"; }

docker rm -f "$C" >/dev/null 2>&1 || true
docker run -d --name "$C" -e POSTGRES_PASSWORD=x "$IMG" >/dev/null || { echo "docker run failed"; exit 2; }
ok=0
for _ in $(seq 1 120); do
  if pg -c 'select 1' >/dev/null 2>&1; then ok=$((ok + 1)); [ "$ok" -ge 3 ] && break; else ok=0; fi
  sleep 1
done
[ "$ok" -ge 3 ] || { echo "postgres did not become ready"; exit 2; }

UA='aaaaaaaa-0000-0000-0000-00000000000a'
UB='bbbbbbbb-0000-0000-0000-00000000000b'
I1='11111111-1111-4111-8111-111111111111'
I2='22222222-2222-4222-8222-222222222222'
I3='33333333-3333-4333-8333-333333333333'
I4='44444444-4444-4444-8444-444444444444'
I5='55555555-5555-4555-8555-555555555555'
I6='66666666-6666-4666-8666-666666666666'
I7='77777777-7777-4777-8777-777777777777'
IX='99999999-9999-4999-8999-999999999999'

pg <<SQL || { echo "fixture failed"; exit 2; }
CREATE TABLE public.users (id uuid PRIMARY KEY);
CREATE TABLE public.ai_coach_interactions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  label text,
  user_message text,
  ai_response text,
  tool_calls jsonb,
  created_at timestamptz DEFAULT now()
);
CREATE INDEX idx_ai_coach_user_created ON public.ai_coach_interactions (user_id, created_at DESC);
ALTER TABLE public.ai_coach_interactions ENABLE ROW LEVEL SECURITY;
CREATE POLICY aci_sel ON public.ai_coach_interactions FOR SELECT USING ((SELECT auth.uid()) = user_id);
CREATE POLICY aci_upd ON public.ai_coach_interactions FOR UPDATE USING ((SELECT auth.uid()) = user_id) WITH CHECK ((SELECT auth.uid()) = user_id);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.ai_coach_interactions TO authenticated, anon;
CREATE TRIGGER trg_suppress_redundant_updates BEFORE UPDATE ON public.ai_coach_interactions
  FOR EACH ROW EXECUTE FUNCTION suppress_redundant_updates_trigger();
-- Supabase's default privileges grant EXECUTE on new public functions to anon and
-- authenticated directly; reproduce that so the file's REVOKE FROM anon is tested.
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT EXECUTE ON FUNCTIONS TO anon, authenticated;
INSERT INTO public.users VALUES ('$UA'), ('$UB');

-- a1: A's reply with ONE card, between an ok record, a JSON null and a scalar.
INSERT INTO public.ai_coach_interactions (user_id, label, tool_calls) VALUES ('$UA', 'a1',
  '[{"name":"getFormCues","status":"ok","args":{},"latency_ms":12},
    null,
    7,
    {"name":"logMealByText","status":"queued","args":{"description":"2 rotis"},"intent_id":"$I1","intent_type":"log_meal_by_text"},
    {"name":"legacy_log_actions","status":"queued","args":{"count":1}}]'::jsonb);
-- a2: A's reply with TWO cards (the concurrency row).
INSERT INTO public.ai_coach_interactions (user_id, label, tool_calls) VALUES ('$UA', 'a2',
  '[{"name":"logSet","status":"queued","args":{"reps":8},"intent_id":"$I2","intent_type":"log_set"},
    {"name":"logSet","status":"queued","args":{"reps":5},"intent_id":"$I3","intent_type":"log_set"}]'::jsonb);
-- a3: an OBJECT-shaped tool_calls that happens to name an intent id.
INSERT INTO public.ai_coach_interactions (user_id, label, tool_calls) VALUES ('$UA', 'a3',
  '{"intent_id":"$I4","status":"queued","rank_code":"lt"}'::jsonb);
-- a4: a row older than 8 days.
INSERT INTO public.ai_coach_interactions (user_id, label, tool_calls, created_at) VALUES ('$UA', 'a4',
  '[{"name":"logSet","status":"queued","args":{},"intent_id":"$I5","intent_type":"log_set"}]'::jsonb,
  now() - interval '9 days');
-- a5: an id on a record that is NOT queued.
INSERT INTO public.ai_coach_interactions (user_id, label, tool_calls) VALUES ('$UA', 'a5',
  '[{"name":"logSet","status":"invalid_args","args":{},"intent_id":"$I6"}]'::jsonb);
-- a6: NULL and empty-array rows.
INSERT INTO public.ai_coach_interactions (user_id, label, tool_calls) VALUES ('$UA', 'a6', NULL);
INSERT INTO public.ai_coach_interactions (user_id, label, tool_calls) VALUES ('$UA', 'a7', '[]'::jsonb);
-- b1: B's reply with one card.
INSERT INTO public.ai_coach_interactions (user_id, label, tool_calls) VALUES ('$UB', 'b1',
  '[{"name":"logSet","status":"queued","args":{},"intent_id":"$I7","intent_type":"log_set"}]'::jsonb);
SQL

pg < "$FSQL" || { echo "the SQL file failed to apply"; exit 2; }
pg < "$FSQL" || { echo "the SQL file is not re-runnable"; exit 2; }

# Runs SQL as a role with the given JWT subject inside one transaction.
as_user() { # $1 role, $2 sub ('' for none), $3 sql
  local claims='{}'
  [ -n "$2" ] && claims="{\"sub\":\"$2\",\"role\":\"$1\"}"
  pg -t -A <<SQL
BEGIN;
SET LOCAL ROLE $1;
SELECT set_config('request.jwt.claims', '$claims', true);
SELECT set_config('request.jwt.claim.sub', '${2}', true);
$3
COMMIT;
SQL
}

check() { # $1 name, $2 expected, $3 actual
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$2] got [$3]"; FAILS=$((FAILS + 1)); fi
}

call() { # $1 sub, $2 intent id, $3 outcome sql literal (quoted) ; prints t / f / the error
  as_user authenticated "$1" "SELECT public.set_coach_card_outcome('$2', $3);" 2>&1 | tail -1
}
callraw() { # the whole output (an error's message is not its last line)
  as_user authenticated "$1" "SELECT public.set_coach_card_outcome($2, $3);" 2>&1
}
tc() { pg -t -A -c "select coalesce(tool_calls::text,'NULL') from public.ai_coach_interactions where label='$1'"; }
elem() { # $1 label, $2 index, $3 key
  pg -t -A -c "select coalesce(tool_calls->$2->>'$3','NULL') from public.ai_coach_interactions where label='$1'"
}
all_md5() { pg -t -A -c "select md5(string_agg(label || coalesce(tool_calls::text,'NULL'), '|' order by label)) from public.ai_coach_interactions"; }

A3_BEFORE=$(tc a3); A4_BEFORE=$(tc a4); A5_BEFORE=$(tc a5); B1_BEFORE=$(tc b1)

# C1 the outcome lands on the one element; the others and the order are kept.
check "C1 returns true" "t" "$(call "$UA" "$I1" "'applied'")"
check "C1 outcome on the card" "applied" "$(elem a1 3 outcome)"
check "C1 status stays queued" "queued" "$(elem a1 3 status)"
check "C1 args kept" '{"description": "2 rotis"}' "$(pg -t -A -c "select tool_calls->3->'args' from public.ai_coach_interactions where label='a1'")"
check "C1 outcome_at is a recent instant" "t" "$(pg -t -A -c "select ((tool_calls->3->>'outcome_at')::timestamptz between now() - interval '1 minute' and now()) from public.ai_coach_interactions where label='a1'")"
check "C1 element count kept" "5" "$(pg -t -A -c "select jsonb_array_length(tool_calls) from public.ai_coach_interactions where label='a1'")"
check "C1 element 0 untouched" '{"args": {}, "name": "getFormCues", "status": "ok", "latency_ms": 12}' "$(pg -t -A -c "select tool_calls->0 from public.ai_coach_interactions where label='a1'")"
check "C1 JSON null kept in place" "null" "$(pg -t -A -c "select jsonb_typeof(tool_calls->1) from public.ai_coach_interactions where label='a1'")"
check "C1 scalar kept in place" "7" "$(pg -t -A -c "select tool_calls->2 from public.ai_coach_interactions where label='a1'")"
check "C1 legacy marker gets no outcome" "NULL" "$(elem a1 4 outcome)"

# C2 first write wins: a repeat and a different outcome both return false, nothing changes.
A1_AFTER=$(tc a1)
check "C2 repeat returns false" "f" "$(call "$UA" "$I1" "'applied'")"
check "C2 a different outcome returns false" "f" "$(call "$UA" "$I1" "'dismissed'")"
check "C2 row unchanged" "$A1_AFTER" "$(tc a1)"

# C3 an id nobody holds: false, nothing changes anywhere.
M=$(all_md5)
check "C3 unknown id returns false" "f" "$(call "$UA" "$IX" "'applied'")"
check "C3 nothing changed" "$M" "$(all_md5)"

# C4 another user's card: false, B's row untouched; B can record its own.
check "C4 A cannot write B's card" "f" "$(call "$UA" "$I7" "'applied'")"
check "C4 B's row untouched" "$B1_BEFORE" "$(tc b1)"
check "C4 B records its own" "t" "$(call "$UB" "$I7" "'dismissed'")"
check "C4 B's outcome" "dismissed" "$(elem b1 0 outcome)"

# C5 object-shaped tool_calls, an old row, a non-queued record, NULL and [] never match.
check "C5 object-shaped returns false" "f" "$(call "$UA" "$I4" "'applied'")"
check "C5 object-shaped untouched" "$A3_BEFORE" "$(tc a3)"
check "C5 row older than 8 days returns false" "f" "$(call "$UA" "$I5" "'applied'")"
check "C5 old row untouched" "$A4_BEFORE" "$(tc a4)"
check "C5 non-queued record returns false" "f" "$(call "$UA" "$I6" "'applied'")"
check "C5 non-queued untouched" "$A5_BEFORE" "$(tc a5)"
check "C5 NULL row untouched" "NULL" "$(tc a6)"
check "C5 empty array untouched" "[]" "$(tc a7)"

# C6 refused inputs change nothing.
M=$(all_md5)
out=$(callraw "$UA" "'$I2'" "'done'");           case "$out" in *"unknown outcome"*) r=refused ;; *) r="accepted: $out" ;; esac
check "C6 unknown outcome refused" "refused" "$r"
out=$(callraw "$UA" "'$I2'" "'failed'");         case "$out" in *"unknown outcome"*) r=refused ;; *) r="accepted: $out" ;; esac
check "C6 'failed' is not an outcome" "refused" "$r"
out=$(callraw "$UA" "'$I2'" "NULL");             case "$out" in *"unknown outcome"*) r=refused ;; *) r="accepted: $out" ;; esac
check "C6 NULL outcome refused" "refused" "$r"
out=$(callraw "$UA" "NULL" "'applied'")
case "$out" in *"p_intent_id must not be null"*) r=refused ;; *) r="accepted: $out" ;; esac
check "C6 NULL id refused" "refused" "$r"
out=$(callraw "$UA" "'sheet_log_1_0'" "'applied'")
case "$out" in *"invalid input syntax for type uuid"*) r=refused ;; *) r="accepted: $out" ;; esac
check "C6 a non-uuid id is a type error" "refused" "$r"
out=$(callraw "" "'$I2'" "'applied'")
case "$out" in *"no authenticated user"*) r=refused ;; *) r="accepted: $out" ;; esac
check "C6 no session refused" "refused" "$r"
check "C6 nothing changed" "$M" "$(all_md5)"

# C7 anon cannot execute.
out=$(as_user anon "" "SELECT public.set_coach_card_outcome('$I2', 'applied');" 2>&1 | tail -1)
case "$out" in *"permission denied"*) r=denied ;; *) r="allowed: $out" ;; esac
check "C7 anon denied" "denied" "$r"
check "C7 ACL: anon has no EXECUTE" "f" "$(pg -t -A -c "select has_function_privilege('anon','public.set_coach_card_outcome(uuid,text)','execute')")"
check "C7 ACL: authenticated has EXECUTE" "t" "$(pg -t -A -c "select has_function_privilege('authenticated','public.set_coach_card_outcome(uuid,text)','execute')")"
check "C7 security invoker" "f" "$(pg -t -A -c "select prosecdef from pg_proc where proname='set_coach_card_outcome'")"
check "C7 search_path pinned" "{\"search_path=public, pg_temp\"}" "$(pg -t -A -c "select proconfig from pg_proc where proname='set_coach_card_outcome'")"

# C8 two cards of ONE row, two sessions at once. Session 1 writes I2 and holds
# its transaction open for 3 s; session 2 writes I3 meanwhile (it waits on the
# row lock). Both outcomes must be there afterwards.
(
  pg -t -A <<SQL >/dev/null 2>&1
BEGIN;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"$UA","role":"authenticated"}', true);
SELECT set_config('request.jwt.claim.sub', '$UA', true);
SELECT public.set_coach_card_outcome('$I2', 'applied_in_part');
RESET ROLE;
SELECT pg_sleep(3);
COMMIT;
SQL
) &
S1=$!
# Wait until session 1 really holds its transaction open (a fixed sleep raced a
# slow `docker exec` under load): its pg_sleep is the active statement.
for _ in $(seq 1 100); do
  held=$(pg -t -A -c "select count(*) from pg_stat_activity where state = 'active' and query like '%pg_sleep(3)%' and pid <> pg_backend_pid()")
  [ "$held" -ge 1 ] && break
  sleep 0.1
done
check "C8 first session holds its transaction" "1" "$held"
T0=$(date +%s)
R2=$(call "$UA" "$I3" "'nothing_changed'")
T1=$(date +%s)
wait "$S1"
check "C8 second session returns true" "t" "$R2"
check "C8 second session waited for the first" "t" "$([ $((T1 - T0)) -ge 1 ] && echo t || echo f)"
check "C8 first card's outcome kept" "applied_in_part" "$(elem a2 0 outcome)"
check "C8 second card's outcome kept" "nothing_changed" "$(elem a2 1 outcome)"

# C9 the four outcomes are the whole list (each accepted on a fresh card).
for o in applied applied_in_part nothing_changed dismissed; do
  id=$(pg -t -A -c "select gen_random_uuid()")
  pg -c "INSERT INTO public.ai_coach_interactions (user_id, label, tool_calls) VALUES ('$UA', 'c9_$o', jsonb_build_array(jsonb_build_object('name','logSet','status','queued','intent_id','$id')))" >/dev/null
  check "C9 '$o' accepted" "t" "$(call "$UA" "$id" "'$o'")"
  check "C9 '$o' stored" "$o" "$(elem "c9_$o" 0 outcome)"
done

echo
if [ "$FAILS" -eq 0 ]; then echo "ALL CASES PASSED"; exit 0; fi
echo "$FAILS CASE(S) FAILED"; exit 1
