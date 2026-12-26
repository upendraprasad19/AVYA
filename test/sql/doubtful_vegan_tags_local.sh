#!/usr/bin/env bash
# Local rehearsal of the OI-701 data change (eight library rows tagged vegan whose usual recipe or label holds an
# animal product) in a throwaway supabase/postgres container. Never touches prod. Fixture: public.food_database
# holding a row for every asset id with the asset's tags, the eight rows put back to is_vegan = true (the
# cloud's state today).
# Usage: bash test/sql/doubtful_vegan_tags_local.sh   (exit 0 = every case passed)
#   F=<path> overrides the file under test (default: the applied supabase/migrations/214_doubtful_vegan_tags.sql).
set -u -o pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$HERE/../.."
F="${F:-$ROOT/supabase/migrations/214_doubtful_vegan_tags.sql}"
ASSET="$ROOT/assets/data/food_database.json"
C="dvt701-pgtest"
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
eight = set("F0591 F0779 F0780 F0781 F1063 F1189 F1222 F1364".split())
rows = json.load(open(asset, encoding='utf-8'))
def q(s): return "'" + str(s).replace("'", "''") + "'"
def b(v): return 'NULL' if v is None else ('true' if v else 'false')
ins, new = [], []
vegan_before = 0
for r in rows:
    u = str(uuid.uuid5(ns, 'food_database|' + r['id']))
    vegan = True if r['id'] in eight else r.get('is_vegan')
    vegan_before += 1 if vegan else 0
    ins.append("(%s,%s,%s,%s)" % (q(u), q(r['name']), b(r.get('is_veg')), b(vegan)))
    if r['id'] in eight: new.append(u)
open(work + '/rows.sql', 'w', encoding='utf-8').write(
    "INSERT INTO public.food_database (id,name,is_veg,is_vegan) VALUES\n" + ",\n".join(ins) + ";\n")
open(work + '/counts.txt', 'w').write("%d %d %d\n" % (len(rows), len(new), vegan_before))
open(work + '/new.txt', 'w').write("\n".join(sorted(new)) + "\n")
PY
read -r TOTAL NEWN VEGAN < "$WORK/counts.txt"
[ "$NEWN" = "8" ] || { echo "asset: $NEWN of the eight ids found (expected 8)"; exit 2; }

docker rm -f "$C" >/dev/null 2>&1 || true
docker run -d --name "$C" -e POSTGRES_PASSWORD=pw "$IMG" >/dev/null || { echo "could not start the container"; exit 2; }
for i in $(seq 1 60); do docker exec "$C" pg_isready -U postgres >/dev/null 2>&1 && break; sleep 1; done
sleep 2
pg <<'SQL'
CREATE TABLE public.food_database (id uuid PRIMARY KEY, name text NOT NULL, is_veg boolean, is_vegan boolean);
SQL
pg < "$WORK/rows.sql"
pg -c "create table public.expected_new (id uuid)" >/dev/null
docker exec -i "$C" psql -U postgres -X -q -v ON_ERROR_STOP=1 -c "copy public.expected_new from stdin" < "$WORK/new.txt" >/dev/null
sum() { pg -t -A -c "select md5(string_agg(f::text, ',' order by f.id::text)) from public.food_database f $1"; }
all_before=$(sum "")
others_before=$(sum "where id not in (select id from public.expected_new)")
eight_vegan() { pg -t -A -c "select count(*) from public.food_database where is_vegan and id in (select id from public.expected_new)"; }
[ "$(eight_vegan)" = "8" ] || { echo "fixture: the eight rows are not all vegan"; exit 2; }

# Abort case 1: one of the eight rows missing -> the guard raises, names the id, and NOTHING is updated.
victim=$(tail -n 1 "$WORK/new.txt")
pg -c "create table public.fd_backup as select * from public.food_database where id='$victim'; delete from public.food_database where id='$victim'" >/dev/null
out=$(pg -1 < "$F" 2>&1); rc=$?
{ [ "$rc" != 0 ] && echo "$out" | grep -q "expected 1 vegan row for $victim, updated 0" && [ "$(eight_vegan)" = "7" ]; } && ok "a missing row aborts the whole migration, nothing updated" || bad "missing-row case (rc=$rc vegan=$(eight_vegan)): $out"
pg -c "insert into public.food_database select * from public.fd_backup; drop table public.fd_backup" >/dev/null

# Abort case 2: one of the eight rows already not vegan -> the guard raises and the other seven stay vegan.
pg -c "update public.food_database set is_vegan=false where id='$victim'" >/dev/null
out=$(pg -1 < "$F" 2>&1); rc=$?
{ [ "$rc" != 0 ] && echo "$out" | grep -q "expected 1 vegan row for $victim, updated 0" && [ "$(eight_vegan)" = "7" ]; } && ok "a row that is already not vegan aborts, the other seven unchanged" || bad "already-false case (rc=$rc vegan=$(eight_vegan)): $out"
pg -c "update public.food_database set is_vegan=true where id='$victim'" >/dev/null
[ "$(sum "")" = "$all_before" ] && ok "after both aborts the table is byte-identical to the start" || bad "an abort left a change behind"

# Happy path
out=$(pg -1 < "$F" 2>&1); rc=$?
[ "$rc" = 0 ] && ok "applies cleanly" || bad "apply failed: $out"
[ "$(eight_vegan)" = "0" ] && ok "the eight rows are not vegan" || bad "vegan rows among the eight: $(eight_vegan)"
v=$(pg -t -A -c "select count(*) from public.food_database where id in (select id from public.expected_new) and is_veg")
[ "$v" = "8" ] && ok "the eight rows stay vegetarian" || bad "is_veg among the eight: $v"
t=$(pg -t -A -c "select count(*) from public.food_database where is_vegan")
[ "$t" = "$((VEGAN - 8))" ] && ok "vegan rows in all: $t ($VEGAN - 8)" || bad "vegan total $t (expected $((VEGAN - 8)))"
[ "$(sum "where id not in (select id from public.expected_new)")" = "$others_before" ] && ok "every other row is byte-identical" || bad "another row changed"

# A second apply finds no vegan row to change: it aborts (the guard), and changes nothing.
after_first=$(sum "")
out=$(pg -1 < "$F" 2>&1); rc=$?
{ [ "$rc" != 0 ] && echo "$out" | grep -q "expected 1 vegan row for" && [ "$(sum "")" = "$after_first" ]; } && ok "a second apply aborts on the guard and changes nothing" || bad "second apply (rc=$rc): $out"

# The file's own inline rollback restores the start state exactly.
rb=$(grep -E '^-- UPDATE public\.food_database SET is_vegan = true ' "$F" | sed 's/^-- //')
[ -n "$rb" ] || bad "no inline rollback statement in the file"
out=$(pg -1 -c "$rb" 2>&1); rc=$?
{ [ "$rc" = 0 ] && [ "$(sum "")" = "$all_before" ]; } && ok "the inline rollback restores the start state byte for byte" || bad "rollback (rc=$rc): $out"
echo; [ "$FAILS" = 0 ] && { echo "ALL PASSED"; exit 0; } || { echo "$FAILS FAILED"; exit 1; }
