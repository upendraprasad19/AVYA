#!/usr/bin/env bash
# Local rehearsal of the OI-685 data migration (ghee and cooking oils weight_unit ml) in a throwaway
# supabase/postgres container. Never touches prod. Fixture: public.food_database in its post-migration-202 shape
# (weight_unit text with the CHECK) holding a row for every asset id, the 145 older ml rows already marked.
# Usage: bash test/sql/food_database_weight_unit_fats_oils_local.sh   (exit 0 = every case passed)
#   F=<path> overrides the file under test (default: the applied migrations/210_*.sql).
set -u -o pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$HERE/../.."
F="${F:-$HERE/../../supabase/migrations/210_food_database_weight_unit_fats_oils.sql}"
ASSET="$ROOT/assets/data/food_database.json"
C="fdwu210-pgtest"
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
fats = set("F0402 F1345 F0717 F0718 F0719 F0720 F0721 F0722 F0945 F0946 F0947 F1172 F1173 F1174 F1175 F1354".split())
rows = json.load(open(asset, encoding='utf-8'))
def q(s): return "'" + str(s).replace("'", "''") + "'"
ins, new, old = [], [], []
for r in rows:
    u = str(uuid.uuid5(ns, 'food_database|' + r['id']))
    older = r.get('weight_unit') == 'ml' and r['id'] not in fats
    ins.append("(%s,%s,%s,%s,%s)" % (q(u), q(r['name']), repr(float(r.get('calories_per_100g') or 0)),
        repr(float(r.get('standard_serving_g') or 0)), q('ml') if older else 'NULL'))
    (new if r['id'] in fats else old if older else []).append(u)
open(work + '/rows.sql', 'w', encoding='utf-8').write(
    "INSERT INTO public.food_database (id,name,calories_per_100g,standard_serving_g,weight_unit) VALUES\n" + ",\n".join(ins) + ";\n")
open(work + '/counts.txt', 'w').write("%d %d %d\n" % (len(rows), len(new), len(old)))
open(work + '/new.txt', 'w').write("\n".join(sorted(new)) + "\n")
PY
read -r TOTAL NEWN OLDN < "$WORK/counts.txt"
[ "$NEWN" = "16" ] && [ "$OLDN" = "145" ] || { echo "asset: $NEWN fats, $OLDN older ml rows (expected 16 and 145)"; exit 2; }

docker rm -f "$C" >/dev/null 2>&1 || true
docker run -d --name "$C" -e POSTGRES_PASSWORD=pw "$IMG" >/dev/null || { echo "could not start the container"; exit 2; }
for i in $(seq 1 60); do docker exec "$C" pg_isready -U postgres >/dev/null 2>&1 && break; sleep 1; done
sleep 2
pg <<'SQL'
CREATE TABLE public.food_database (id uuid PRIMARY KEY, name text NOT NULL, calories_per_100g numeric, standard_serving_g numeric, weight_unit text);
ALTER TABLE public.food_database ADD CONSTRAINT food_database_weight_unit_check CHECK (weight_unit IS NULL OR weight_unit IN ('g','ml'));
SQL
pg < "$WORK/rows.sql"
pg -c "create table public.expected_new (id uuid)" >/dev/null
docker exec -i "$C" psql -U postgres -X -q -v ON_ERROR_STOP=1 -c "copy public.expected_new from stdin" < "$WORK/new.txt" >/dev/null
others_before=$(pg -t -A -c "select md5(string_agg(f::text, ',' order by f.id::text)) from public.food_database f where id not in (select id from public.expected_new)")
grams_before=$(pg -t -A -c "select md5(string_agg(id::text||standard_serving_g::text||calories_per_100g::text, ',' order by id::text)) from public.food_database")

# Abort case: one of the 16 rows missing -> the guard raises and NOTHING is updated.
victim=$(head -n 1 "$WORK/new.txt")
pg -c "create table public.fd_backup as select * from public.food_database where id='$victim'; delete from public.food_database where id='$victim'" >/dev/null
out=$(pg -1 < "$F" 2>&1); rc=$?
n=$(pg -t -A -c "select count(*) from public.food_database where weight_unit='ml' and id in (select id from public.expected_new)")
{ [ "$rc" != 0 ] && echo "$out" | grep -q "expected 16 ml rows, updated 15" && [ "$n" = "0" ]; } && ok "a missing row aborts the whole migration, nothing updated" || bad "abort case (rc=$rc n=$n): $out"
pg -c "insert into public.food_database select * from public.fd_backup" >/dev/null

# Happy path
out=$(pg -1 < "$F" 2>&1); rc=$?
[ "$rc" = 0 ] && ok "applies cleanly" || bad "apply failed: $out"
n=$(pg -t -A -c "select count(*) from public.food_database where weight_unit='ml' and id in (select id from public.expected_new)")
[ "$n" = "16" ] && ok "the 16 rows read ml" || bad "ml rows among the 16: $n"
t=$(pg -t -A -c "select count(*) from public.food_database where weight_unit='ml'")
[ "$t" = "161" ] && ok "161 ml rows in all (145 + 16)" || bad "ml total $t"
o=$(pg -t -A -c "select md5(string_agg(f::text, ',' order by f.id::text)) from public.food_database f where id not in (select id from public.expected_new)")
[ "$o" = "$others_before" ] && ok "every other row is byte-identical" || bad "another row changed"
g=$(pg -t -A -c "select md5(string_agg(id::text||standard_serving_g::text||calories_per_100g::text, ',' order by id::text)) from public.food_database")
[ "$g" = "$grams_before" ] && ok "standard_serving_g and calories untouched on all rows" || bad "grams or calories changed"
out=$(pg -1 < "$F" 2>&1); rc=$?
[ "$rc" = 0 ] && ok "a second apply is idempotent" || bad "second apply failed: $out"
echo; [ "$FAILS" = 0 ] && { echo "ALL PASSED"; exit 0; } || { echo "$FAILS FAILED"; exit 1; }
