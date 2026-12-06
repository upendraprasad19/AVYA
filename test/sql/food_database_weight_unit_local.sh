#!/usr/bin/env bash
# Local rehearsal of the food_database.weight_unit migration (programme step 6e part 2, OI-590) in a
# throwaway supabase/postgres container. Never touches prod.
#
# Fixture: a minimal public.food_database with the live table's shape for the columns that matter
# (id uuid pkey, name, the four per-100 values, standard_serving_g, source), ONE public-read policy with RLS
# on, the live grants (anon/authenticated/service_role), and a row for EVERY item of the app asset
# assets/data/food_database.json (1444; live holds 1431 of them). The ids are derived HERE, independently of
# the draft: uuid v5 of 'food_database|<asset id>' in namespace 5a1f0b0c-9dad-11d1-80b4-00c04fd430c8 (the
# seed script's rule). Then the file under test is applied VERBATIM and each case runs.
#
# Usage: bash test/sql/food_database_weight_unit_local.sh   (exit 0 = every case passed)
#   F=<path> overrides the file under test (the mutation proof points it at a mutated copy).
set -u -o pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$HERE/../.."
F="${F:-$HERE/food_database_weight_unit_draft.sql}"   # after the number is minted: F=supabase/migrations/<n>_food_database_weight_unit.sql
ASSET="$ROOT/assets/data/food_database.json"
C="fdwu-pgtest"
IMG="public.ecr.aws/supabase/postgres:17.6.1.084"
FAILS=0
WORK="$(mktemp -d)"

cleanup() { docker rm -f "$C" >/dev/null 2>&1 || true; rm -rf "$WORK"; }
trap cleanup EXIT

[ -f "$F" ] || { echo "MISSING FILE: $F"; exit 2; }
[ -f "$ASSET" ] || { echo "MISSING ASSET: $ASSET"; exit 2; }
docker image inspect "$IMG" >/dev/null 2>&1 || { echo "image $IMG is not present locally (no pull attempted)"; exit 2; }

pg() { docker exec -i -e PGOPTIONS='-c client_min_messages=warning' "$C" psql -U postgres -X -q -v ON_ERROR_STOP=1 "$@"; }
ok()   { echo "PASS  $1"; }
bad()  { echo "FAIL  $1"; FAILS=$((FAILS + 1)); }

# The fixture rows and the independently derived ml id list, from the asset.
python3 -I - "$ASSET" "$WORK" <<'PY'
import json, sys, uuid
asset, work = sys.argv[1], sys.argv[2]
ns = uuid.UUID('5a1f0b0c-9dad-11d1-80b4-00c04fd430c8')
rows = json.load(open(asset, encoding='utf-8'))
def q(s): return "'" + str(s).replace("'", "''") + "'"
def num(v): return 'NULL' if v is None else repr(float(v))
def txt(v): return 'NULL' if v is None else q(v)
def boo(v): return 'NULL' if v is None else ('true' if v else 'false')
ins, ml = [], []
for r in rows:
    u = str(uuid.uuid5(ns, 'food_database|' + r['id']))
    ins.append("(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)" % (
        q(u), q(r['name']), txt(r.get('category')), num(r.get('calories_per_100g')), num(r.get('protein_per_100g')),
        num(r.get('carbs_per_100g')), num(r.get('fat_per_100g')), num(r.get('fiber_per_100g')), txt(r.get('standard_serving_desc')),
        num(r.get('standard_serving_g')), num(r.get('calories_std')), num(r.get('protein_std')), num(r.get('carbs_std')),
        num(r.get('fat_std')), boo(r.get('is_indian')), q(r.get('source') or 'seed'), boo(r.get('is_veg')), boo(r.get('is_vegan'))))
    if r.get('weight_unit') == 'ml':
        ml.append(u)
open(work + '/rows.sql', 'w', encoding='utf-8').write(
    "INSERT INTO public.food_database (id,name,category,calories_per_100g,protein_per_100g,carbs_per_100g,fat_per_100g,fiber_per_100g,"
    "standard_serving_desc,standard_serving_g,calories_std,protein_std,carbs_std,fat_std,is_indian,source,is_veg,is_vegan) VALUES\n"
    + ",\n".join(ins) + ";\n")
open(work + '/ml_ids.txt', 'w').write("\n".join(sorted(ml)) + "\n")
open(work + '/counts.txt', 'w').write("%d %d\n" % (len(rows), len(ml)))
PY
read -r TOTAL MLN < "$WORK/counts.txt"
[ "$MLN" = "145" ] || { echo "asset has $MLN ml rows, the plan says 145"; exit 2; }

docker rm -f "$C" >/dev/null 2>&1 || true
docker run -d --name "$C" -e POSTGRES_PASSWORD=pw "$IMG" >/dev/null || { echo "could not start the container"; exit 2; }
for i in $(seq 1 60); do
  docker exec "$C" pg_isready -U postgres >/dev/null 2>&1 && break
  sleep 1
done
sleep 2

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
  is_vegan boolean
);
CREATE INDEX idx_food_database_category ON public.food_database (category);
CREATE INDEX idx_food_database_name ON public.food_database (name);
-- The two live foreign-key referrers (their RI triggers sit on food_database): an UPDATE that leaves the key alone must not touch them.
CREATE TABLE public.nutrition_log_items (id serial PRIMARY KEY, food_id uuid REFERENCES public.food_database (id));
CREATE TABLE public.food_corrections (id serial PRIMARY KEY, food_id uuid REFERENCES public.food_database (id));
ALTER TABLE public.food_database ENABLE ROW LEVEL SECURITY;
CREATE POLICY food_database_public_read ON public.food_database FOR SELECT USING (true);
GRANT ALL ON public.food_database TO anon, authenticated, service_role;
SQL
pg < "$WORK/rows.sql"
pg -c "create table public.expected_ml (id uuid)" >/dev/null
docker exec -i "$C" psql -U postgres -X -q -v ON_ERROR_STOP=1 -c "copy public.expected_ml from stdin" < "$WORK/ml_ids.txt" >/dev/null
# Referrer rows point at NON-ml foods only (the abort case below deletes one ml row, which a referrer would block).
pg -c "insert into public.nutrition_log_items (food_id) select id from public.food_database where id not in (select id from public.expected_ml) order by id limit 5; insert into public.food_corrections (food_id) select id from public.food_database where id not in (select id from public.expected_ml) order by id desc limit 5" >/dev/null
n=$(pg -t -A -c "select count(*) from public.food_database")
[ "$n" = "$TOTAL" ] && ok "fixture holds every asset row ($n)" || bad "fixture row count $n, expected $TOTAL"

before=$(pg -t -A -c "select md5(string_agg((to_jsonb(f) - 'weight_unit')::text, ',' order by f.id::text)) from public.food_database f")

# Abort case (the count guard): with one of the 145 ml rows missing the migration must fail AND leave no column.
victim=$(head -n 1 "$WORK/ml_ids.txt")
pg -c "create table public.fd_backup as select * from public.food_database where id = '$victim'" >/dev/null
pg -c "delete from public.food_database where id = '$victim'" >/dev/null
out=$(pg -1 < "$F" 2>&1); rc=$?
if [ $rc -eq 0 ]; then bad "the migration applied although one ml row is missing (no count guard)"
elif echo "$out" | grep -q 'expected 145 ml rows, updated 144'; then ok "a missing ml row aborts the migration with the guard's own message"
else bad "it failed for another reason than the guard: $(echo "$out" | head -n 2)"; fi
n=$(pg -t -A -c "select count(*) from information_schema.columns where table_schema='public' and table_name='food_database' and column_name='weight_unit'")
[ "$n" = "0" ] && ok "the aborted run left no column behind (one transaction)" || bad "the aborted run left the column ($n)"
pg -c "insert into public.food_database select * from public.fd_backup" >/dev/null
pg -c "drop table public.fd_backup" >/dev/null

# Apply verbatim, as one transaction (what apply_migration does).
if pg -1 < "$F" >/dev/null 2>&1; then ok "the migration applies cleanly to the full fixture"; else bad "the migration failed to apply"; fi

n=$(pg -t -A -c "select count(*) from information_schema.columns where table_schema='public' and table_name='food_database' and column_name='weight_unit' and data_type='text' and is_nullable='YES' and column_default is null")
[ "$n" = "1" ] && ok "weight_unit is a nullable text column with no default" || bad "weight_unit shape wrong ($n)"

n=$(pg -t -A -c "select count(*) from pg_constraint where conrelid='public.food_database'::regclass and conname='food_database_weight_unit_check' and convalidated")
[ "$n" = "1" ] && ok "the CHECK is validated" || bad "the CHECK is not validated ($n)"

n=$(pg -t -A -c "select count(*) from public.food_database where weight_unit = 'ml'")
[ "$n" = "145" ] && ok "exactly 145 rows are ml" || bad "ml row count is $n"

n=$(pg -t -A -c "select count(*) from public.food_database where weight_unit is not null and weight_unit <> 'ml'")
[ "$n" = "0" ] && ok "no row holds any other value" || bad "a row holds another value ($n)"

# The ml set equals the independently derived list, both ways.
n=$(pg -t -A -c "select count(*) from public.food_database f join public.expected_ml e on e.id=f.id where f.weight_unit='ml'")
[ "$n" = "145" ] && ok "every independently derived ml id is marked" || bad "only $n of the derived ml ids are marked"
n=$(pg -t -A -c "select count(*) from public.food_database f where f.weight_unit='ml' and f.id not in (select id from public.expected_ml)")
[ "$n" = "0" ] && ok "no row outside the derived set is marked" || bad "$n rows outside the derived set are marked"

n=$(pg -t -A -c "select count(*) from public.food_database where weight_unit is null")
[ "$n" = "$((TOTAL - 145))" ] && ok "every other row stays NULL (grams)" || bad "NULL rows: $n"

after=$(pg -t -A -c "select md5(string_agg((to_jsonb(f) - 'weight_unit')::text, ',' order by f.id::text)) from public.food_database f")
[ "$before" = "$after" ] && ok "no other column of any row changed" || bad "another column changed"

# The CHECK.
for v in "'g'" "'ml'" "NULL"; do
  if pg -c "insert into public.food_database (id,name,source,weight_unit) values (gen_random_uuid(),'t$RANDOM','probe',$v)" >/dev/null 2>&1; then ok "accepts $v"; else bad "rejected $v"; fi
done
for v in "'oz'" "'ML'" "''" "'l'"; do
  out=$(pg -c "insert into public.food_database (id,name,source,weight_unit) values (gen_random_uuid(),'t$RANDOM','probe',$v)" 2>&1)
  if [ $? -eq 0 ]; then bad "accepted $v"; elif echo "$out" | grep -q 'food_database_weight_unit_check'; then ok "rejects $v (by the CHECK)"; else bad "rejected $v for another reason: $out"; fi
done

# The CHECK cases above inserted probe rows (source 'probe'): remove them.
pg -c "delete from public.food_database where source = 'probe'" >/dev/null

# Access is unchanged: anyone may read the new column, nobody but the service role may write (RLS has one SELECT policy).
n=$(docker exec -i "$C" psql -U postgres -X -q -t -A -c "set role anon; select count(*) from public.food_database where weight_unit = 'ml'")
[ "$n" = "145" ] && ok "anon reads the new column (public read)" || bad "anon read gave $n"
n=$(docker exec -i "$C" psql -U postgres -X -q -t -A -c "set role authenticated; with u as (update public.food_database set weight_unit='g' where weight_unit='ml' returning 1) select count(*) from u" | tail -n 1)
[ "$n" = "0" ] && ok "an authenticated user's UPDATE touches 0 rows (RLS)" || bad "authenticated UPDATE touched $n rows"

# Frozen text: the lock timeout first, the comment stored, the rollback line carried.
first=$(grep -v '^[[:space:]]*--' "$F" | grep -v '^[[:space:]]*$' | head -n 1)
[ "$first" = "SET LOCAL lock_timeout = '5s';" ] && ok "the first statement is the transaction-local lock timeout (before every ALTER)" || bad "the first statement is not the lock_timeout line: $first"
n=$(pg -t -A -c "select count(*) from pg_description d join pg_class c on c.oid=d.objoid join pg_attribute a on a.attrelid=c.oid and a.attnum=d.objsubid where c.relname='food_database' and a.attname='weight_unit'")
[ "$n" = "1" ] && ok "the column comment is stored" || bad "no column comment ($n)"
c=$(pg -t -A -c "select col_description('public.food_database'::regclass, (select attnum from pg_attribute where attrelid='public.food_database'::regclass and attname='weight_unit'))")
echo "$c" | grep -q 'NULL or g = grams, ml = millilitres' && ok "the column comment says what NULL, g and ml mean" || bad "the column comment text is wrong: $c"

# The lock timeout in EFFECT (not only in the text): a second session holds ACCESS EXCLUSIVE on a table that has not got the
# column yet (the column is dropped first so the migration has work to do); the migration must give up within about 6 s and leave
# nothing behind, then succeed once the lock is released.
pg -c "alter table public.food_database drop column weight_unit" >/dev/null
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
if [ $rc -ne 0 ] && echo "$out" | grep -qi 'lock timeout'; then ok "a held lock makes the migration give up (lock timeout)"; else bad "the migration did not time out on a held lock (rc=$rc): $(echo "$out" | head -n 2)"; fi
[ $((t1 - t0)) -le 8 ] && ok "it gave up within 8 s ($((t1 - t0)) s)" || bad "it waited $((t1 - t0)) s"
n=$(pg -t -A -c "select count(*) from information_schema.columns where table_schema='public' and table_name='food_database' and column_name='weight_unit'")
[ "$n" = "0" ] && ok "the timed-out run left no column" || bad "the timed-out run left the column ($n)"
sleep 11
if pg -1 < "$F" >/dev/null 2>&1; then ok "re-applied after the lock is released"; else bad "re-apply after the lock failed"; fi

# Idempotent: a second application is a no-op (the CHECK is dropped and re-added; the same 145 rows are set again).
if pg -1 < "$F" >/dev/null 2>&1; then ok "a second application succeeds"; else bad "second application failed"; fi
n=$(pg -t -A -c "select count(*) from public.food_database where weight_unit = 'ml'")
[ "$n" = "145" ] && ok "still exactly 145 ml rows after the second application" || bad "ml rows after the second application: $n"

# Rollback: the inline line drops the column and its CHECK.
RB="$(grep -E '^-- ALTER TABLE .* DROP COLUMN weight_unit;$' "$F" | sed 's/^-- //')"
[ -n "$RB" ] && ok "the file carries its rollback line" || bad "no rollback line"
if [ -n "$RB" ] && pg -c "$RB" >/dev/null 2>&1; then ok "the rollback line works"; else bad "rollback failed"; fi
n=$(pg -t -A -c "select count(*) from pg_constraint where conname = 'food_database_weight_unit_check'")
[ "$n" = "0" ] && ok "the rollback took the CHECK with the column" || bad "the CHECK survived the rollback"

echo "---"
if [ "$FAILS" -eq 0 ]; then echo "ALL PASSED"; exit 0; else echo "$FAILS FAILED"; exit 1; fi
