#!/usr/bin/env bash
# Local rehearsal of the food_database calories/macros repair (OI-626) in a throwaway supabase/postgres
# container. Never touches prod.
#
# Fixture: a public.food_database with the LIVE table's 20 columns (the asset's columns less meal_fit,
# is_ultra_processed, is_everyday, plus common_additions and weight_unit; no updated_at), one public-read
# policy with RLS on, the live grants, the two live FK referrers, and a row for EVERY asset item. The rows
# come from the CURRENT asset with the four repaired ids OVERWRITTEN by the literal pre-fix rows of
# test/fixtures/food_library_calories_macros_old_rows.json (the post-fix asset alone would match 0 rows).
# Ids are derived HERE, independently of the draft: uuid v5 of 'food_database|<asset id>' (namespace
# 5a1f0b0c-9dad-11d1-80b4-00c04fd430c8). Then the file under test is applied VERBATIM and each case runs.
#
# Usage: bash test/sql/food_database_calories_macros_repair_local.sh   (exit 0 = every case passed)
#   F=<path> overrides the file under test (the mutation proof points it at a mutated copy).
set -u -o pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$HERE/../.."
DRAFT="$HERE/food_database_calories_macros_repair_draft.sql"
if [ -z "${F:-}" ]; then
  if [ -f "$DRAFT" ]; then F="$DRAFT"; else F="$(ls "$ROOT"/supabase/migrations/*_food_database_calories_macros_repair.sql 2>/dev/null | head -n 1)"; fi
fi
ASSET="$ROOT/assets/data/food_database.json"
OLD="$ROOT/test/fixtures/food_library_calories_macros_old_rows.json"
C="fdcm-pgtest-$$"   # unique per run: two runs at once must not remove each other's container
IMG="public.ecr.aws/supabase/postgres:17.6.1.084"
FAILS=0
WORK="$(mktemp -d)"

cleanup() { docker rm -f "$C" >/dev/null 2>&1 || true; rm -rf "$WORK"; }
trap cleanup EXIT

[ -n "$F" ] && [ -f "$F" ] || { echo "MISSING FILE: ${F:-<none>}"; exit 2; }
[ -f "$ASSET" ] && [ -f "$OLD" ] || { echo "MISSING ASSET OR OLD-ROWS FIXTURE"; exit 2; }
docker image inspect "$IMG" >/dev/null 2>&1 || { echo "image $IMG is not present locally (no pull attempted)"; exit 2; }

pg() { docker exec -i -e PGOPTIONS='-c client_min_messages=warning' "$C" psql -U postgres -X -q -v ON_ERROR_STOP=1 "$@"; }
ok()   { echo "PASS  $1"; }
bad()  { echo "FAIL  $1"; FAILS=$((FAILS + 1)); }

python3 -I - "$ASSET" "$OLD" "$WORK" <<'PY'
import json, sys, uuid
asset, old, work = sys.argv[1], sys.argv[2], sys.argv[3]
ns = uuid.UUID('5a1f0b0c-9dad-11d1-80b4-00c04fd430c8')
rows = json.load(open(asset, encoding='utf-8'))
olds = {r['id']: r for r in json.load(open(old, encoding='utf-8'))}
assert set(olds) == {'F1211', 'F1346', 'F1388', 'F1219'}, olds.keys()
def q(s): return "'" + str(s).replace("'", "''") + "'"
def num(v): return 'NULL' if v is None else repr(float(v))
def txt(v): return 'NULL' if v is None else q(v)
def boo(v): return 'NULL' if v is None else ('true' if v else 'false')
ins = []
for r in rows:
    r = olds.get(r['id'], r)
    u = str(uuid.uuid5(ns, 'food_database|' + r['id']))
    ins.append("(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)" % (
        q(u), q(r['name']), txt(r.get('category')), num(r.get('calories_per_100g')), num(r.get('protein_per_100g')),
        num(r.get('carbs_per_100g')), num(r.get('fat_per_100g')), num(r.get('fiber_per_100g')), txt(r.get('standard_serving_desc')),
        num(r.get('standard_serving_g')), num(r.get('calories_std')), num(r.get('protein_std')), num(r.get('carbs_std')),
        num(r.get('fat_std')), boo(r.get('is_indian')), q(r.get('source') or 'seed'), boo(r.get('is_veg')), boo(r.get('is_vegan')),
        txt(r.get('weight_unit'))))
open(work + '/rows.sql', 'w', encoding='utf-8').write(
    "INSERT INTO public.food_database (id,name,category,calories_per_100g,protein_per_100g,carbs_per_100g,fat_per_100g,fiber_per_100g,"
    "standard_serving_desc,standard_serving_g,calories_std,protein_std,carbs_std,fat_std,is_indian,source,is_veg,is_vegan,weight_unit) VALUES\n"
    + ",\n".join(ins) + ";\n")
open(work + '/count.txt', 'w').write("%d\n" % len(rows))
PY
TOTAL=$(cat "$WORK/count.txt")

docker rm -f "$C" >/dev/null 2>&1 || true
docker run -d --name "$C" -e POSTGRES_PASSWORD=pw "$IMG" >/dev/null || { echo "could not start the container"; exit 2; }
# Ready = three answers to a real query over TCP in a row. The image first runs a temporary server on the unix socket only, then restarts it with TCP on:
# pg_isready / a socket query plus a fixed sleep could land the fixture in the temporary server, which the restart throws away.
ready=0
for i in $(seq 1 120); do
  if docker exec "$C" psql -h 127.0.0.1 -U postgres -X -q -t -A -c 'select 1' >/dev/null 2>&1; then ready=$((ready + 1)); [ "$ready" -ge 3 ] && break; else ready=0; fi
  sleep 1
done
[ "$ready" -ge 3 ] || { echo "the container never became ready"; exit 2; }

pg <<'SQL'
CREATE TABLE public.food_database (
  id uuid PRIMARY KEY,
  name text NOT NULL,
  category text,
  calories_per_100g numeric,
  protein_per_100g numeric,
  carbs_per_100g numeric,
  fat_per_100g numeric,
  fiber_per_100g numeric,
  standard_serving_desc text,
  standard_serving_g numeric,
  calories_std numeric,
  protein_std numeric,
  carbs_std numeric,
  fat_std numeric,
  common_additions text[] DEFAULT '{}',
  is_indian boolean,
  source text DEFAULT 'system',
  created_at timestamptz DEFAULT now(),
  is_veg boolean,
  is_vegan boolean,
  weight_unit text
);
CREATE INDEX idx_food_database_category ON public.food_database (category);
CREATE INDEX idx_food_database_name ON public.food_database (name);
CREATE TABLE public.nutrition_log_items (id serial PRIMARY KEY, food_id uuid REFERENCES public.food_database (id));
CREATE TABLE public.food_corrections (id serial PRIMARY KEY, food_id uuid REFERENCES public.food_database (id));
ALTER TABLE public.food_database ENABLE ROW LEVEL SECURITY;
CREATE POLICY food_database_public_read ON public.food_database FOR SELECT USING (true);
GRANT ALL ON public.food_database TO anon, authenticated, service_role;
SQL
pg < "$WORK/rows.sql"
# Row text with every number scale-normalised (75.0 and 75 are the same value; an UPDATE to 75 must not read as drift).
pg -c "create function public.fd_norm(f public.food_database) returns text language sql immutable as \$\$ select (select jsonb_object_agg(k, case when jsonb_typeof(v) = 'number' then to_jsonb(trim_scale((v #>> '{}')::numeric)) else v end order by k) from jsonb_each(to_jsonb(f)) e(k, v))::text \$\$" >/dev/null
n=$(pg -t -A -c "select count(*) from public.food_database")
[ "$n" = "$TOTAL" ] && ok "fixture holds every asset row ($n)" || bad "fixture row count $n, expected $TOTAL"

I1211=91063c05-8d64-5dcc-8aea-fb24b8d87509
I1346=ebeed0e7-91f0-5b29-96b1-a378e57cb79a
I1388=22ae694f-31bd-5b48-aa46-399e0696e263
I1219=f681f7d1-d6a2-5687-866c-4b4a8a2c7aaa
FOUR="'$I1211','$I1346','$I1388','$I1219'"

# Precondition: the four rows hold the WRONG values (so the old-value guard has something to match).
n=$(pg -t -A -c "select count(*) from public.food_database where (id='$I1211' and calories_per_100g=3.4 and calories_std=3.4) or (id='$I1346' and carbs_per_100g=0.1 and carbs_std=0) or (id='$I1388' and fat_per_100g=0.1 and fat_std=0.1) or (id='$I1219' and protein_per_100g=75 and protein_std=75)")
[ "$n" = "4" ] && ok "the four fixture rows hold the old wrong values" || bad "fixture old values wrong ($n of 4)"

# The Atwater band and the macro-sum scan, as SQL, run before and after.
SCAN="select count(*) from public.food_database where (4*protein_per_100g+4*carbs_per_100g+9*fat_per_100g >= 30 and (calories_per_100g < 0.5*(4*protein_per_100g+4*carbs_per_100g+9*fat_per_100g) or calories_per_100g > 1.6*(4*protein_per_100g+4*carbs_per_100g+9*fat_per_100g))) or (protein_per_100g+carbs_per_100g+fat_per_100g > 105)"
n=$(pg -t -A -c "$SCAN")
[ "$n" = "4" ] && ok "the scan flags exactly the four fixture rows before" || bad "scan before flags $n rows"

all_before=$(pg -t -A -c "select md5(string_agg(public.fd_norm(f), ',' order by f.id::text)) from public.food_database f")
rest_before=$(pg -t -A -c "select md5(string_agg(public.fd_norm(f), ',' order by f.id::text)) from public.food_database f where id not in ($FOUR)")
four_before=$(pg -t -A -c "select md5(string_agg(public.fd_norm(f), ',' order by f.id::text)) from public.food_database f where id in ($FOUR)")

# Abort A: drift on a LATER row (F1219 protein 75 -> 74): nothing written for the three earlier rows.
pg -c "update public.food_database set protein_per_100g = 74 where id = '$I1219'" >/dev/null
out=$(pg -1 < "$F" 2>&1); rc=$?
if [ $rc -eq 0 ]; then bad "applied although the last row drifted (no old-value guard)"
elif grep -q 'F1219 expected 1 row, updated 0' <<<"$out"; then ok "a drifted last row aborts with the guard's own message"
else bad "failed for another reason: $(echo "$out" | head -n 2)"; fi
n=$(pg -t -A -c "select count(*) from public.food_database where (id='$I1211' and calories_per_100g=3.4) or (id='$I1346' and carbs_per_100g=0.1) or (id='$I1388' and fat_per_100g=0.1)")
[ "$n" = "3" ] && ok "the three earlier rows are untouched after the abort (one transaction)" || bad "earlier rows changed after the abort ($n of 3 still old)"
pg -c "update public.food_database set protein_per_100g = 75 where id = '$I1219'" >/dev/null

# Abort A2: drift in a `_std` column ALONE (the per-100 g column still matches): the guard must cover both columns of each row.
for spec in "$I1211:calories_std:3.5" "$I1346:carbs_std:0.5" "$I1388:fat_std:0.2" "$I1219:protein_std:70"; do
  id="${spec%%:*}"; rest="${spec#*:}"; col="${rest%%:*}"; val="${rest#*:}"
  oldv=$(pg -t -A -c "select $col from public.food_database where id = '$id'")
  pg -c "update public.food_database set $col = $val where id = '$id'" >/dev/null
  out=$(pg -1 < "$F" 2>&1); rc=$?
  if [ $rc -eq 0 ]; then bad "applied although $col of $id drifted (the guard skips the _std column)"
  elif grep -q 'expected 1 row, updated 0' <<<"$out"; then ok "a drift in $col alone aborts"
  else bad "drift in $col failed for another reason: $(echo "$out" | head -n 2)"; fi
  pg -c "update public.food_database set $col = $oldv where id = '$id'" >/dev/null
done
[ "$(pg -t -A -c "select md5(string_agg(public.fd_norm(f), ',' order by f.id::text)) from public.food_database f")" = "$all_before" ] && ok "after the _std drift cases the table equals the fixture" || bad "the table drifted after the _std cases"

# Abort B: a missing row.
pg -c "create table public.fd_backup as select * from public.food_database where id = '$I1346'" >/dev/null
pg -c "delete from public.food_database where id = '$I1346'" >/dev/null
out=$(pg -1 < "$F" 2>&1); rc=$?
if [ $rc -eq 0 ]; then bad "applied although a row is missing"
elif grep -q 'F1346 expected 1 row, updated 0' <<<"$out"; then ok "a missing row aborts with the guard's own message"
else bad "failed for another reason: $(echo "$out" | head -n 2)"; fi
pg -c "insert into public.food_database select * from public.fd_backup" >/dev/null
pg -c "drop table public.fd_backup" >/dev/null
[ "$(pg -t -A -c "select md5(string_agg(public.fd_norm(f), ',' order by f.id::text)) from public.food_database f")" = "$all_before" ] && ok "after both aborts the table equals the fixture" || bad "the table drifted after the aborts"

# Apply verbatim, as one transaction (what apply_migration does).
if pg -1 < "$F" >/dev/null 2>&1; then ok "the migration applies cleanly to the full fixture"; else bad "the migration failed to apply"; fi

n=$(pg -t -A -c "select count(*) from public.food_database where (id='$I1211' and calories_per_100g=454 and calories_std=454) or (id='$I1346' and carbs_per_100g=57.4 and carbs_std=11.5) or (id='$I1388' and fat_per_100g=21.9 and fat_std=21.9) or (id='$I1219' and protein_per_100g=7.5 and protein_std=7.5)")
[ "$n" = "4" ] && ok "the four rows hold the corrected values" || bad "corrected values wrong ($n of 4)"

rest_after=$(pg -t -A -c "select md5(string_agg(public.fd_norm(f), ',' order by f.id::text)) from public.food_database f where id not in ($FOUR)")
[ "$rest_before" = "$rest_after" ] && ok "every other row is byte-identical" || bad "another row changed"

# Only the named columns of the four rows changed: name, category, serving and source stay (the rest-md5 above covers every other row).
n=$(pg -t -A -c "select count(*) from public.food_database where id in ($FOUR)")
[ "$n" = "4" ] && ok "still exactly four rows carry the four ids" || bad "id count $n"
n=$(pg -t -A -c "select count(*) from public.food_database where id in ($FOUR) and (name is null or category is null or standard_serving_g is null or source <> 'openfoodfacts_india_v2')")
[ "$n" = "0" ] && ok "name, category, serving and source of the four rows are intact" || bad "a non-named column of a repaired row changed ($n)"

n=$(pg -t -A -c "$SCAN")
[ "$n" = "0" ] && ok "the band scan and the macro-sum scan are clean afterwards" || bad "scan after flags $n rows"

# A re-run aborts (the old-value guard no longer matches).
out=$(pg -1 < "$F" 2>&1); rc=$?
if [ $rc -ne 0 ] && grep -q 'F1211 expected 1 row, updated 0' <<<"$out"; then ok "a re-run aborts (nothing to correct twice)"; else bad "a re-run did not abort cleanly (rc=$rc)"; fi

# Access is unchanged.
n=$(docker exec -i "$C" psql -U postgres -X -q -t -A -c "set role anon; select count(*) from public.food_database where id = '$I1211' and calories_per_100g = 454")
[ "$n" = "1" ] && ok "anon reads the corrected row (public read)" || bad "anon read gave $n"
n=$(docker exec -i "$C" psql -U postgres -X -q -t -A -c "set role authenticated; with u as (update public.food_database set calories_per_100g = 1 where id = '$I1211' returning 1) select count(*) from u")
[ "$n" = "0" ] && ok "an authenticated user's UPDATE touches 0 rows (RLS)" || bad "authenticated UPDATE touched $n rows"

# Frozen text: lock_timeout first.
first=$(grep -v '^[[:space:]]*--' "$F" | grep -v '^[[:space:]]*$' | head -n 1)
[ "$first" = "SET LOCAL lock_timeout = '5s';" ] && ok "the first statement is the transaction-local lock timeout" || bad "the first statement is not the lock_timeout line: $first"

# Rollback block: uncomment its four UPDATEs and run; the four rows return to the fixture state.
grep -E '^-- UPDATE public\.food_database ' "$F" | sed 's/^-- //' > "$WORK/rb.sql"
n=$(wc -l < "$WORK/rb.sql")
[ "$n" = "4" ] && ok "the file carries four rollback UPDATEs" || bad "rollback UPDATE count $n"
if pg -1 < "$WORK/rb.sql" >/dev/null 2>&1; then ok "the rollback block runs"; else bad "the rollback block failed"; fi
four_rb=$(pg -t -A -c "select md5(string_agg(public.fd_norm(f), ',' order by f.id::text)) from public.food_database f where id in ($FOUR)")
[ "$four_rb" = "$four_before" ] && ok "the rollback restores the four rows exactly" || bad "the rollback did not restore the old rows"

# The lock timeout in EFFECT: a second session holds ACCESS EXCLUSIVE; the migration gives up within about 6 s, leaves nothing,
# then succeeds once the lock is released.
docker exec -d "$C" psql -U postgres -X -q -c "begin; lock table public.food_database in access exclusive mode; select pg_sleep(12); commit;" >/dev/null 2>&1
for i in $(seq 1 40); do
  l=$(pg -t -A -c "select count(*) from pg_locks where relation = 'public.food_database'::regclass and mode = 'AccessExclusiveLock' and granted")
  [ "$l" -ge 1 ] 2>/dev/null && break
  sleep 0.25
done
[ "${l:-0}" -ge 1 ] 2>/dev/null && ok "the second session holds ACCESS EXCLUSIVE on the table" || bad "the lock holder did not start"
t0=$(date +%s)
out=$(pg -1 < "$F" 2>&1); rc=$?
t1=$(date +%s)
if [ $rc -ne 0 ] && grep -qi 'lock timeout' <<<"$out"; then ok "a held lock makes the migration give up (lock timeout)"; else bad "no lock timeout on a held lock (rc=$rc): $(echo "$out" | head -n 2)"; fi
[ $((t1 - t0)) -le 8 ] && ok "it gave up within 8 s ($((t1 - t0)) s)" || bad "it waited $((t1 - t0)) s"
sleep 11
if pg -1 < "$F" >/dev/null 2>&1; then ok "re-applied after the lock is released"; else bad "re-apply after the lock failed"; fi
n=$(pg -t -A -c "$SCAN")
[ "$n" = "0" ] && ok "clean after the second application" || bad "scan after the second application flags $n"

echo "---"
if [ "$FAILS" -eq 0 ]; then echo "ALL PASSED"; exit 0; else echo "$FAILS FAILED"; exit 1; fi
