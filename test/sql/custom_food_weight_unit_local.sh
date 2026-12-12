#!/usr/bin/env bash
# Local rehearsal of the custom-food weight_unit migration (programme step 6b) in a
# throwaway supabase/postgres container. Never touches prod.
#
# Fixture: a minimal public.user_custom_foods with the live table's shape for the
# columns that matter (id uuid pkey, name text, standard_serving_g numeric, both
# nullable) and three existing rows, as live (2026-12-04: 2 rows, no CHECK, one
# redundant-update trigger). Then the DRAFT is applied VERBATIM and each case runs.
#
# Usage: bash test/sql/custom_food_weight_unit_local.sh   (exit 0 = every case passed)
#   F=<path> overrides the file under test (the mutation proof points it at a mutated copy).
set -u -o pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
F="${F:-$HERE/../../supabase/migrations/200_custom_food_weight_unit.sql}"
C="cfwu-pgtest"
IMG="public.ecr.aws/supabase/postgres:17.6.1.084"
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

pg <<'SQL'
CREATE TABLE public.user_custom_foods (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL,
  standard_serving_g numeric
);
INSERT INTO public.user_custom_foods (name, standard_serving_g) VALUES ('Dal', 150), ('Rice', 200), ('Legacy', NULL);
-- The live redundant-update trigger (the built-in whole-row comparison): it cannot interact with the DDL, rehearsed with it present.
CREATE TRIGGER trg_suppress_redundant_updates BEFORE UPDATE ON public.user_custom_foods
  FOR EACH ROW EXECUTE FUNCTION suppress_redundant_updates_trigger();
SQL

# Apply the draft verbatim, as one transaction (what apply_migration does).
if pg -1 < "$F" >/dev/null 2>&1; then ok "the draft applies cleanly to a table with existing rows"; else bad "the draft failed to apply"; fi

n=$(pg -t -A -c "select count(*) from information_schema.columns where table_schema='public' and table_name='user_custom_foods' and column_name='weight_unit' and data_type='text' and is_nullable='YES' and column_default is null")
[ "$n" = "1" ] && ok "weight_unit is a nullable text column with no default" || bad "weight_unit shape wrong ($n)"

n=$(pg -t -A -c "select count(*) from pg_constraint where conrelid='public.user_custom_foods'::regclass and conname='user_custom_foods_weight_unit_check' and convalidated")
[ "$n" = "1" ] && ok "the CHECK is validated against the existing rows" || bad "the CHECK is not validated ($n)"

n=$(pg -t -A -c "select count(*) from public.user_custom_foods where weight_unit is not null")
[ "$n" = "0" ] && ok "every existing row stays NULL (grams)" || bad "an existing row got a value ($n)"

for v in "'g'" "'ml'" "NULL"; do
  if pg -c "insert into public.user_custom_foods (name, weight_unit) values ('t$RANDOM', $v)" >/dev/null 2>&1; then ok "accepts $v"; else bad "rejected $v"; fi
done
for v in "'oz'" "'ML'" "''" "'l'"; do
  out=$(pg -c "insert into public.user_custom_foods (name, weight_unit) values ('t$RANDOM', $v)" 2>&1)
  if [ $? -eq 0 ]; then bad "accepted $v"; elif echo "$out" | grep -q 'user_custom_foods_weight_unit_check'; then ok "rejects $v (by the CHECK)"; else bad "rejected $v for another reason: $out"; fi
done

# An UPDATE over an existing row goes through the same CHECK.
if pg -c "update public.user_custom_foods set weight_unit = 'ml' where name = 'Dal'" >/dev/null 2>&1; then ok "an existing row can be set to ml"; else bad "update to ml failed"; fi
if pg -c "update public.user_custom_foods set weight_unit = 'g' where name = 'Dal'" >/dev/null 2>&1; then ok "ml can be overwritten with g (the clear a push sends)"; else bad "update to g failed"; fi
if pg -c "update public.user_custom_foods set weight_unit = 'cup' where name = 'Dal'" >/dev/null 2>&1; then bad "update to cup accepted"; else ok "update to cup rejected"; fi

# Frozen text: the lock timeout and the column comment are in the file and in effect.
first=$(grep -v '^[[:space:]]*--' "$F" | grep -v '^[[:space:]]*$' | head -n 1)
[ "$first" = "SET LOCAL lock_timeout = '5s';" ] && ok "the first statement is the transaction-local lock timeout (before every ALTER)" || bad "the first statement is not the lock_timeout line: $first"
n=$(pg -t -A -c "select count(*) from pg_description d join pg_class c on c.oid=d.objoid join pg_attribute a on a.attrelid=c.oid and a.attnum=d.objsubid where c.relname='user_custom_foods' and a.attname='weight_unit'")
[ "$n" = "1" ] && ok "the column comment is stored" || bad "no column comment ($n)"

# Idempotent: the draft applies a second time without error (IF NOT EXISTS / DROP IF EXISTS).
if pg -1 < "$F" >/dev/null 2>&1; then ok "a second application is a no-op"; else bad "second application failed"; fi

# Rollback: the commented inline rollback (the last line of the draft) drops the column and its constraint.
n=$(pg -t -A -c "select count(*) from pg_constraint where conname = 'user_custom_foods_weight_unit_check'")
[ "$n" = "1" ] && ok "the CHECK exists under its name before the rollback" || bad "the CHECK is missing or misnamed ($n)"
RB="$(grep -E '^-- ALTER TABLE .* DROP COLUMN weight_unit;$' "$F" | sed 's/^-- //')"
[ -n "$RB" ] && ok "the draft carries its rollback line" || bad "the draft has no rollback line"
if [ -n "$RB" ] && pg -c "$RB" >/dev/null 2>&1; then ok "the drafts own rollback line works"; else bad "rollback failed"; fi
n=$(pg -t -A -c "select count(*) from pg_constraint where conname = 'user_custom_foods_weight_unit_check'")
[ "$n" = "0" ] && ok "the rollback took the CHECK with the column" || bad "the CHECK survived the rollback"

echo "---"
if [ "$FAILS" -eq 0 ]; then echo "ALL PASSED"; exit 0; else echo "$FAILS FAILED"; exit 1; fi
