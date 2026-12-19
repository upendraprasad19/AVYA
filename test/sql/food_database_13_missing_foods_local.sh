#!/usr/bin/env bash
# Local rehearsal of the OI-700 data change (the 13 library foods the cloud food_database lacks) in a throwaway
# supabase/postgres container. Never touches prod. Fixture: public.food_database with the live column set and
# check constraint, holding a row for every asset food EXCEPT the 13 (the cloud's state: 1,431 rows).
# Usage: bash test/sql/food_database_13_missing_foods_local.sh   (exit 0 = every case passed)
#   F=<path> overrides the file under test (default: the applied supabase/migrations/213_food_database_13_missing_foods.sql; the draft it was copied from is deleted).
set -u -o pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$HERE/../.."
F="${F:-$HERE/../../supabase/migrations/213_food_database_13_missing_foods.sql}"
ASSET="$ROOT/assets/data/food_database.json"
C="fd13-pgtest"
IMG="public.ecr.aws/supabase/postgres:17.6.1.084"
FAILS=0
WORK="$(mktemp -d)"
cleanup() { docker rm -f "$C" >/dev/null 2>&1 || true; rm -rf "$WORK"; }
trap cleanup EXIT
[ -f "$F" ] || { echo "MISSING FILE: $F"; exit 2; }
docker image inspect "$IMG" >/dev/null 2>&1 || { echo "image $IMG is not present locally (no pull attempted)"; exit 2; }
pg() { docker exec -i -e PGOPTIONS='-c client_min_messages=warning' "$C" psql -U postgres -X -q -v ON_ERROR_STOP=1 "$@"; }
ok()  { echo "PASS  $1"; }
bad() { echo "FAIL  $1"; FAILS=$((FAILS + 1)); }

python3 -I - "$ASSET" "$WORK" <<'PY'
import json, sys, uuid
asset, work = sys.argv[1], sys.argv[2]
ns = uuid.UUID('5a1f0b0c-9dad-11d1-80b4-00c04fd430c8')
new = "F1432 F1433 F1434 F1436 F1438 F1441 F1442 F1443 F1444 F1445 F1446 F1447 F1448".split()
rows = json.load(open(asset, encoding='utf-8'))
def q(s): return 'NULL' if s is None else "'" + str(s).replace("'", "''") + "'"
def b(v): return 'NULL' if v is None else ('true' if v else 'false')
def n(v): return 'NULL' if v is None else repr(float(v))
COLS = ['calories_per_100g','protein_per_100g','carbs_per_100g','fat_per_100g','fiber_per_100g']
STD = ['calories_std','protein_std','carbs_std','fat_std']
def tup(r):
    u = str(uuid.uuid5(ns, 'food_database|' + r['id']))
    return "(%s,%s,%s,%s,%s,%s,%s,'{}'::text[],%s,%s,%s,%s,%s)" % (
        q(u), q(r['name']), q(r.get('category')), ','.join(n(r.get(k)) for k in COLS), q(r.get('standard_serving_desc')),
        n(r.get('standard_serving_g')), ','.join(n(r.get(k)) for k in STD), b(r.get('is_indian')), q(r.get('source')),
        b(r.get('is_veg')), b(r.get('is_vegan')), q(r.get('weight_unit')))
HEAD = ("INSERT INTO public.%s (id,name,category,calories_per_100g,protein_per_100g,carbs_per_100g,fat_per_100g,"
        "fiber_per_100g,standard_serving_desc,standard_serving_g,calories_std,protein_std,carbs_std,fat_std,"
        "common_additions,is_indian,source,is_veg,is_vegan,weight_unit) VALUES\n")
old = [r for r in rows if r['id'] not in new]
exp = [r for r in rows if r['id'] in new]
open(work + '/rows.sql', 'w', encoding='utf-8').write(HEAD % 'food_database' + ",\n".join(tup(r) for r in old) + ";\n")
open(work + '/expected.sql', 'w', encoding='utf-8').write(HEAD % 'expected_new' + ",\n".join(tup(r) for r in exp) + ";\n")
open(work + '/counts.txt', 'w').write("%d %d\n" % (len(old), len(exp)))
PY
read -r OLDN NEWN < "$WORK/counts.txt"
[ "$NEWN" = "13" ] || { echo "asset: $NEWN of the 13 ids found (expected 13)"; exit 2; }

docker rm -f "$C" >/dev/null 2>&1 || true
docker run -d --name "$C" -e POSTGRES_PASSWORD=pw "$IMG" >/dev/null || { echo "could not start the container"; exit 2; }
for i in $(seq 1 90); do docker exec "$C" psql -U postgres -X -q -c "select 1" >/dev/null 2>&1 && break; sleep 1; done
sleep 3
DDL="(id uuid PRIMARY KEY DEFAULT gen_random_uuid(), name text NOT NULL, category text, calories_per_100g numeric,
  protein_per_100g numeric, carbs_per_100g numeric, fat_per_100g numeric, fiber_per_100g numeric, standard_serving_desc text,
  standard_serving_g numeric, calories_std numeric, protein_std numeric, carbs_std numeric, fat_std numeric,
  common_additions text[], is_indian boolean DEFAULT true, source text DEFAULT 'system', created_at timestamptz DEFAULT now(),
  is_veg boolean DEFAULT true, is_vegan boolean DEFAULT false,
  weight_unit text CHECK (weight_unit IS NULL OR weight_unit = ANY (ARRAY['g'::text, 'ml'::text])))"
pg -c "CREATE TABLE public.food_database $DDL; CREATE TABLE public.expected_new $DDL;" || { echo "could not create the fixture tables"; exit 2; }
pg < "$WORK/rows.sql" || { echo "could not load the fixture rows"; exit 2; }
pg < "$WORK/expected.sql" || { echo "could not load the expected rows"; exit 2; }
# created_at differs by construction (now()); every other column is compared.
NOCA="id,name,category,calories_per_100g,protein_per_100g,carbs_per_100g,fat_per_100g,fiber_per_100g,standard_serving_desc,standard_serving_g,calories_std,protein_std,carbs_std,fat_std,common_additions,is_indian,source,is_veg,is_vegan,weight_unit"
sum() { pg -t -A -c "select coalesce(md5(string_agg(f::text, ',' order by f.id::text)),'empty') from (select * from public.food_database $1) f"; }
cnt() { pg -t -A -c "select count(*) from public.food_database $1"; }
NEWW="where id in (select id from public.expected_new)"
OLDW="where id not in (select id from public.expected_new)"
[ "$(cnt "")" = "$OLDN" ] && [ "$(cnt "$NEWW")" = "0" ] || { echo "fixture: expected $OLDN rows and none of the 13"; exit 2; }
all_before=$(sum "")

# Abort case 1: one of the 13 IDS already exists (under another name) -> nothing is inserted.
victim=$(pg -t -A -c "select id from public.expected_new order by id limit 1")
pg -c "insert into public.food_database (id,name) values ('$victim','A row that took the id')" >/dev/null
out=$(pg -1 < "$F" 2>&1); rc=$?
{ [ "$rc" != 0 ] && echo "$out" | grep -q "1 of the 13 ids or names already exist, nothing inserted" && [ "$(cnt "$NEWW")" = "1" ]; } && ok "an id that already exists aborts the whole insert" || bad "existing-id case (rc=$rc new=$(cnt "$NEWW")): $out"
pg -c "delete from public.food_database where id='$victim'" >/dev/null

# Abort case 2: one of the 13 NAMES already exists under another id -> nothing is inserted.
pg -c "insert into public.food_database (name) values ('Kanda Poha')" >/dev/null
out=$(pg -1 < "$F" 2>&1); rc=$?
{ [ "$rc" != 0 ] && echo "$out" | grep -q "1 of the 13 ids or names already exist, nothing inserted" && [ "$(cnt "$NEWW")" = "0" ]; } && ok "a name that already exists aborts the whole insert" || bad "existing-name case (rc=$rc new=$(cnt "$NEWW")): $out"
pg -c "delete from public.food_database where name='Kanda Poha'" >/dev/null
[ "$(sum "")" = "$all_before" ] && ok "after both aborts the table is byte-identical to the start" || bad "an abort left a change behind"

# Happy path
out=$(pg -1 < "$F" 2>&1); rc=$?
[ "$rc" = 0 ] && ok "applies cleanly" || bad "apply failed: $out"
[ "$(cnt "")" = "$((OLDN + 13))" ] && ok "the table holds $((OLDN + 13)) rows ($OLDN + 13)" || bad "row count $(cnt "")"
diff=$(pg -t -A -c "select count(*) from ((select $NOCA from public.food_database $NEWW except select $NOCA from public.expected_new) union all (select $NOCA from public.expected_new except select $NOCA from public.food_database)) d")
[ "$diff" = "0" ] && [ "$(cnt "$NEWW")" = "13" ] && ok "the 13 rows equal the asset's rows in every column but created_at" || bad "the inserted rows differ from the asset ($diff rows; $(cnt "$NEWW") present)"
ca=$(pg -t -A -c "select count(*) from public.food_database $NEWW and created_at is not null and common_additions = '{}'::text[] and weight_unit is null")
[ "$ca" = "13" ] && ok "created_at is set, common_additions is empty and weight_unit is NULL on all 13" || bad "created_at / common_additions / weight_unit: $ca of 13"
vg=$(pg -t -A -c "select count(*) filter (where is_vegan) || ' ' || count(*) filter (where is_veg) from public.food_database $NEWW")
[ "$vg" = "12 13" ] && ok "12 of the 13 are vegan, all 13 vegetarian (Vegetable Raita is not vegan)" || bad "tags: $vg"
[ "$(sum "$OLDW")" = "$all_before" ] && ok "every other row is byte-identical" || bad "another row changed"

# A second apply finds the rows: it aborts on the guard and changes nothing.
after_first=$(sum "")
out=$(pg -1 < "$F" 2>&1); rc=$?
{ [ "$rc" != 0 ] && echo "$out" | grep -q "13 of the 13 ids or names already exist" && [ "$(sum "")" = "$after_first" ]; } && ok "a second apply aborts on the guard and changes nothing" || bad "second apply (rc=$rc): $out"

# The file's own inline rollback restores the start state exactly.
rb=$(grep -E '^-- DELETE FROM public\.food_database WHERE id IN ' "$F" | sed 's/^-- //')
[ -n "$rb" ] || bad "no inline rollback statement in the file"
out=$(pg -1 -c "$rb" 2>&1); rc=$?
{ [ "$rc" = 0 ] && [ "$(sum "")" = "$all_before" ]; } && ok "the inline rollback restores the start state byte for byte" || bad "rollback (rc=$rc): $out"
echo; [ "$FAILS" = 0 ] && { echo "ALL PASSED"; exit 0; } || { echo "$FAILS FAILED"; exit 1; }
