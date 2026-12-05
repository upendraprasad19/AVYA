#!/usr/bin/env bash
# Local rehearsal for programme step 6d-ii (docs/plans/custom-food-slot-carry.md): the slot
# sync stores the logged-entry unknown markers as the optional cloud entry keys `u` and `ui`
# INSIDE `nutrition_logs.entries`, with NO migration. This script applies migration 181
# VERBATIM to a minimal stub in a throwaway supabase/postgres container and shows that the
# RPC `nutrition_slot_put` keeps both keys byte for byte and that a put without them stores
# none. It is CORROBORATION of the read of 181 (the primary proof is the Dart tests); it never
# touches prod.
#
# What 181 needs, and so what the stub holds (nothing more):
#   public.users(id); public.nutrition_logs (id uuid default, user_id FK, date, meal_type, the
#   five numeric totals, created_at, unique (user_id, date, meal_type)); public.nutrition_log_items
#   (log_id FK, item_index, food_name, quantity_g and the five macros). 181 adds rev, updated_at,
#   entries, legacy_rev, entry_key, the tombstone table, the RPCs and the triggers itself. The
#   image already has auth.uid() (it reads ONLY the setting request.jwt.claim.sub) and the anon /
#   authenticated roles, so there is no CREATE SCHEMA auth.
#
# Usage: bash test/sql/logged_unknown_entries_local.sh   (exit 0 = every case passed)
#   F=<path> overrides the migration under test (the mutation proof points it at a copy whose
#   put rewrites `entries` without `u` / `ui`: the run must then FAIL).
set -u -o pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
F="${F:-$HERE/../../supabase/migrations/181_nutrition_slot_sync.sql}"
C="lue-slot-pgtest-$$"
IMG="public.ecr.aws/supabase/postgres:17.6.1.084"
UID_="11111111-1111-4111-8111-111111111111"
FAILS=0

cleanup() { docker rm -f "$C" >/dev/null 2>&1 || true; }
trap cleanup EXIT

[ -f "$F" ] || { echo "MISSING FILE: $F"; exit 2; }
docker image inspect "$IMG" >/dev/null 2>&1 || { echo "image $IMG is not present locally (no pull attempted)"; exit 2; }

pg() { docker exec -i -e PGOPTIONS='-c client_min_messages=warning' "$C" psql -U postgres -X -q -v ON_ERROR_STOP=1 "$@"; }
ok()   { echo "PASS  $1"; }
bad()  { echo "FAIL  $1"; FAILS=$((FAILS + 1)); }

docker rm -f "$C" >/dev/null 2>&1 || true
docker run -d --name "$C" -e POSTGRES_PASSWORD=pw "$IMG" >/dev/null || { echo "could not start the container"; exit 2; }
for i in $(seq 1 60); do
  docker exec "$C" pg_isready -U postgres >/dev/null 2>&1 && break
  sleep 1
done
sleep 2

pg <<SQL
CREATE TABLE public.users (id uuid PRIMARY KEY);
INSERT INTO public.users (id) VALUES ('$UID_');
CREATE TABLE public.nutrition_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  date date NOT NULL,
  meal_type text NOT NULL,
  total_calories numeric,
  total_protein numeric,
  total_carbs numeric,
  total_fat numeric,
  total_fiber numeric,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (user_id, date, meal_type)
);
CREATE TABLE public.nutrition_log_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  log_id uuid NOT NULL REFERENCES public.nutrition_logs(id) ON DELETE CASCADE,
  item_index int,
  food_name text,
  quantity_g numeric,
  calories numeric,
  protein numeric,
  carbs numeric,
  fat numeric,
  fiber numeric
);
SQL

if pg -1 < "$F" >/dev/null 2>&1; then ok "migration 181 applies cleanly to the stub (verbatim, one transaction)"; else bad "migration 181 failed to apply"; fi

# One entry, two items: Dal (protein unknown, so 0) and Rice. The totals equal the sums of the
# entry totals, n equals the item count (the RPC's own bounds).
put_sql() { # $1 = base rev, $2 = extra entry keys (JSON members, with a leading comma) or empty
  cat <<EOS
select public.nutrition_slot_put('2026-11-23', 'lunch', $1,
 \$j\${"total_calories":330,"total_protein":0,"total_carbs":60,"total_fat":10,"total_fiber":5}\$j\$::jsonb,
 \$j\$[{"id":"e1","k":"nlog_2026-11-23_lunch_aaaaaaaa","s":"sig","la":"2026-11-23T04:00:00.000Z","ca":"2026-11-23T04:00:00.000Z","src":"manualSearch","t":{"calories":330,"protein":0,"carbs":60,"fat":10,"fiber":5},"n":2$2}]\$j\$::jsonb,
 \$j\$[{"entry_key":"e1","food_name":"Dal","quantity_g":150,"calories":200,"protein":0,"carbs":30,"fat":5,"fiber":3},{"entry_key":"e1","food_name":"Rice","quantity_g":100,"calories":130,"protein":0,"carbs":30,"fat":5,"fiber":2}]\$j\$::jsonb)
EOS
}
PUT_MARKED="$(put_sql 0 ',"u":["protein"],"ui":[["protein"],[]]')"
PUT_PLAIN="$(put_sql 1 '')"

as_user() { # run one statement as the authenticated user $UID_
  pg -t -A <<SQL
BEGIN;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '$UID_', true);
$1;
COMMIT;
SQL
}

out=$(as_user "$PUT_MARKED" 2>&1)
echo "$out" | grep -q '"status": "ok"' && ok "a put with u and ui is accepted (the RPC validates only id k s la ca src n t)" || bad "the marked put was refused: $out"

u=$(pg -t -A -c "select entries->0->'u' from public.nutrition_logs")
[ "$u" = '["protein"]' ] && ok "entries->0->'u' is stored verbatim" || bad "u not stored verbatim: $u"
ui=$(pg -t -A -c "select entries->0->'ui' from public.nutrition_logs")
[ "$ui" = '[["protein"], []]' ] && ok "entries->0->'ui' is stored verbatim (a list of per-item lists)" || bad "ui not stored verbatim: $ui"
st=$(as_user "select public.nutrition_slot_state('2026-11-23', 'lunch')" 2>&1)
echo "$st" | grep -q '"ui": \[\["protein"\], \[\]\]' && echo "$st" | grep -q '"u": \["protein"\]' && ok "nutrition_slot_state (the pull's read) returns BOTH keys" || bad "the state read lost a key: $st"
n=$(pg -t -A -c "select count(*) from public.nutrition_log_items")
[ "$n" = "2" ] && ok "the two item rows are stored as before (their columns are fixed: the item sets travel in the entry, as ui)" || bad "unexpected item rows: $n"

# A put WITHOUT the keys (what an older build sends) stores none: the strip of section 2.5.
out=$(as_user "$PUT_PLAIN" 2>&1)
echo "$out" | grep -q '"status": "ok"' && ok "a put without the keys is accepted at the new base rev" || bad "the plain put was refused: $out"
h=$(pg -t -A -c "select (entries->0) ? 'u' or (entries->0) ? 'ui' from public.nutrition_logs")
[ "$h" = "f" ] && ok "the plain put leaves NO u / ui (an older build's strip, stated in plan 2.5)" || bad "the plain put kept a marker key: $h"

echo "---"
if [ "$FAILS" -eq 0 ]; then echo "ALL PASSED"; exit 0; else echo "$FAILS FAILED"; exit 1; fi
