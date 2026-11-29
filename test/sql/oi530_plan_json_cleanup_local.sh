#!/usr/bin/env bash
# test/sql/oi530_plan_json_cleanup_local.sh
#
# Local rehearsal of the OI-530 Landing D SQL (docs/plans/oi530-landing-d-cleanup.md 3.4, 3.5, 3.5.1):
#   test/sql/oi530_week_rows_topup.sql            (top-up, operator SQL)
#   test/sql/oi530_cleanup_gate.sql               (the read-only gate)
#   test/sql/oi530_plan_json_backup_null_draft.sql (migration draft A: back up + null)
#   test/sql/oi530_plan_json_drop_draft.sql        (migration draft B: drop the column)
#   test/sql/oi530_plan_json_late_rebackup.sql     (the late-write recipe, operator SQL)
# LOCAL ONLY: one docker container whose name must be on the allowlist; no host or URL argument, so it cannot reach the
# live project. Every database is a fresh replica: public.users, public.user_progress (user_id, plan_json, updated_at;
# FK users ON DELETE CASCADE), migration 192, the fixture bundles (test/sql/fixtures/oi530_backfill_bundles.json, seeded
# in REVERSE id order so a hash without ORDER BY differs), then the committed Landing C backfill
# (test/sql/oi530_week_rows_backfill.sql), so the week rows exist and carry the backfill's T0.
#
# The live literals (T0 in the gate, H in the gate and in draft A) cannot match a fixture, so every positive case runs a
# COPY with ONE token replaced by the fixture's own value (asserted: exactly one occurrence replaced, and the copy
# differs from the file in that line only). The H-differs case runs draft A UNMODIFIED. Every psql call uses
# ON_ERROR_STOP; the drafts run with --single-transaction (as MCP apply_migration runs a file), except the
# no-transaction case.
#
#   sh test/sql/oi530_plan_json_cleanup_local.sh
#
# Then the mutants: each is a copy with ONE change (it must differ) and must make a case fail.
set -eu

CONTAINER=oi530-pgtest
case "$CONTAINER" in oi530-pgtest) ;; *) echo "REFUSED: container not on the allowlist"; exit 2 ;; esac

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
TOPUP="$ROOT/test/sql/oi530_week_rows_topup.sql"
GATE="$ROOT/test/sql/oi530_cleanup_gate.sql"
DRAFT_A="$ROOT/test/sql/oi530_plan_json_backup_null_draft.sql"
DRAFT_B="$ROOT/test/sql/oi530_plan_json_drop_draft.sql"
RECIPE="$ROOT/test/sql/oi530_plan_json_late_rebackup.sql"
BACKFILL="$ROOT/test/sql/oi530_week_rows_backfill.sql"
MIG="$ROOT/supabase/migrations/192_schedule_week_rows.sql"
BUNDLES="$ROOT/test/sql/fixtures/oi530_backfill_bundles.json"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
for f in "$TOPUP" "$GATE" "$DRAFT_A" "$DRAFT_B" "$RECIPE" "$BACKFILL" "$MIG" "$BUNDLES"; do
  [ -f "$f" ] || { echo "MISSING FILE: $f"; exit 2; }
done

LIVE_T0="'2026-11-29 03:49:19.856113+00'::timestamptz"
LIVE_H="'d7d7dc6348f249f49cd79b3f7123c8f4'"
U1=a0000000-0000-0000-0000-000000000001
U3=a0000000-0000-0000-0000-000000000003
UNEW=a0000000-0000-0000-0000-0000000000aa

if ! docker ps --format '{{.Names}}' | grep -qx "$CONTAINER"; then
  if docker ps -a --format '{{.Names}}' | grep -qx "$CONTAINER"; then
    docker start "$CONTAINER" >/dev/null
  else
    docker run -d --name "$CONTAINER" -e POSTGRES_PASSWORD=oi530local -p 127.0.0.1:54337:5432 \
      public.ecr.aws/supabase/postgres:17.6.1.084 >/dev/null
  fi
  for _ in $(seq 1 60); do docker exec "$CONTAINER" pg_isready -U postgres -h 127.0.0.1 >/dev/null 2>&1 && break; sleep 2; done
  sleep 5
fi

psql_db() { db=$1; shift; docker exec -i -e PGOPTIONS="-c client_min_messages=warning" "$CONTAINER" psql -U postgres -h 127.0.0.1 -q -At -v ON_ERROR_STOP=1 -d "$db" "$@"; }
one() { psql_db "$1" -c "$2"; }  # one <db> <sql> -> the single value

# The fixture rows as SQL, in REVERSE id order (a JSON null bundle = a NULL plan_json column).
python3 -I - "$BUNDLES" > "$WORK/seed.sql" <<'PY'
import json, sys
b = json.load(open(sys.argv[1]))
b.pop('_comment', None)
ids = sorted(b) + ['a0000000-0000-0000-0000-0000000000aa', 'a0000000-0000-0000-0000-0000000000ff']
print("INSERT INTO public.users (id) VALUES " + ", ".join("('%s')" % i for i in ids) + ";")
for uid in sorted(b, reverse=True):
    v = b[uid]
    lit = "NULL" if v is None else "$j$" + json.dumps(v) + "$j$::jsonb"
    print("INSERT INTO public.user_progress (user_id, plan_json) VALUES ('%s', %s);" % (uid, lit))
PY

replica() {  # replica <db>: the schema, the fixture, the Landing C backfill
  psql_db postgres -c "drop database if exists $1" >/dev/null || { echo "STEP FAIL at line 79"; exit 1; }
  psql_db postgres -c "create database $1" >/dev/null || { echo "STEP FAIL at line 80"; exit 1; }
  psql_db "$1" >/dev/null <<'SQL' || { echo "STEP FAIL at line 81"; exit 1; }
CREATE SCHEMA IF NOT EXISTS private;
CREATE SCHEMA IF NOT EXISTS auth;
CREATE OR REPLACE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE
  AS $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid; $$;
GRANT USAGE ON SCHEMA auth TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION auth.uid() TO anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO anon, authenticated, service_role;
-- Stricter than live (which has no default ACL in `private`): makes the REVOKE in draft A observable.
ALTER DEFAULT PRIVILEGES IN SCHEMA private GRANT SELECT ON TABLES TO anon, authenticated, service_role;
CREATE TABLE public.users (id uuid PRIMARY KEY);
CREATE TABLE public.user_progress (
  user_id uuid PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
  plan_json jsonb,
  updated_at timestamptz NOT NULL DEFAULT now()
);
SQL
  psql_db "$1" --single-transaction < "$MIG" >/dev/null || { echo "STEP FAIL at line 98"; exit 1; }
  psql_db "$1" < "$WORK/seed.sql" >/dev/null || { echo "STEP FAIL at line 99"; exit 1; }
  psql_db "$1" < "$BACKFILL" >/dev/null || { echo "STEP FAIL at line 100"; exit 1; }
}

fixture_t0() { one "$1" "SELECT max(updated_at)::text FROM public.user_schedule_weeks"; }
fixture_h() {
  one "$1" "SELECT md5(string_agg(user_id::text || ':' || md5(plan_json::text), ',' ORDER BY user_id)) FROM public.user_progress WHERE plan_json IS NOT NULL"
}

subst() {  # subst <in> <out> <old> <new> [<old> <new>]: each old occurs exactly once; only those lines differ
  python3 -I - "$@" <<'PY'
import sys
src, dst, pairs = sys.argv[1], sys.argv[2], sys.argv[3:]
s = open(src).read()
for old, new in zip(pairs[0::2], pairs[1::2]):
    n = s.count(old)
    if n != 1:
        print("SUBST FAILED: %r occurs %d times in %s" % (old, n, src)); sys.exit(3)
    s = s.replace(old, new)
open(dst, 'w').write(s)
a, b = open(src).read().splitlines(), s.splitlines()
changed = {i for i, (x, y) in enumerate(zip(a, b)) if x != y}
expected = {i for i, l in enumerate(a) if any(old in l for old in pairs[0::2])}
if len(a) != len(b) or changed != expected:
    print("SUBST FAILED: lines %s changed, expected exactly the token lines %s" % (sorted(changed), sorted(expected))); sys.exit(3)
PY
}

inject_after() {  # inject_after <in> <out> <anchor-line> <sql>: copy with <sql> on its own line after the anchor line
  python3 -I - "$@" <<'PY'
import sys
src, dst, anchor, sql = sys.argv[1:5]
lines = open(src).read().split('\n')
hits = [i for i, l in enumerate(lines) if l == anchor]
if len(hits) != 1:
    print("INJECT FAILED: anchor found %d times" % len(hits)); sys.exit(3)
lines.insert(hits[0] + 1, sql)
open(dst, 'w').write('\n'.join(lines))
PY
}

gate_row() {  # gate_row <db> <gate-file>: the gate's row with the fixture's T0 and H, space-separated
  subst "$2" "$WORK/gate.copy.sql" "$LIVE_T0" "'$T0_SAVED'::timestamptz" "$LIVE_H::text" "'$H_SAVED'::text" || { echo "SUBST_FAILED"; return; }
  psql_db "$1" < "$WORK/gate.copy.sql" | tr '|' ' '
}
# The fixture's T0 and H are recorded once per database right after replica() (a later row or damage must not move
# them: they stand for the live values recorded at the backfill and at 10:07 IST).
H_SAVED=""
T0_SAVED=""
fresh() { replica "$1"; H_SAVED=$(fixture_h "$1"); T0_SAVED=$(fixture_t0 "$1"); }

dump_rows() {  # dump_rows <db>: every week row and plan row, sorted (for byte-identity comparisons)
  psql_db "$1" -c "SELECT user_id || ' ' || week_start || ' ' || days::text FROM public.user_schedule_weeks ORDER BY 1"
  psql_db "$1" -c "SELECT user_id || ' ' || plan::text || ' ' || coalesce(plan_start_date,'-') || ' ' || coalesce(plan_end_date,'-') || ' ' || weeks::text FROM public.user_workout_plan ORDER BY 1"
}
dump_progress() { psql_db "$1" -c "SELECT user_id || ' ' || coalesce(plan_json::text, 'NULL') || ' ' || updated_at FROM public.user_progress ORDER BY 1"; }

# ── the top-up and the gate ───────────────────────────────────────────────────────────────────────────────────────
gate_suite() {  # gate_suite <topup-file> <gate-file>
  tf=$1; gf=$2
  fresh oi530_g
  r=$(gate_row oi530_g "$gf"); [ "$r" = "t 0 0 0 0 0 7 13 0 0" ] || { echo "T1 FAIL: gate on a fresh backfill [$r]"; return; }
  dump_rows oi530_g > "$WORK/t2.before"
  psql_db oi530_g < "$tf" > "$WORK/t2.out" 2>&1 || { echo "T2 FAIL: top-up aborted: $(grep -m1 ERROR "$WORK/t2.out")"; return; }
  dump_rows oi530_g > "$WORK/t2.after"
  cmp -s "$WORK/t2.before" "$WORK/t2.after" || { echo "T2 FAIL: the top-up changed a backfilled row"; return; }

  # T3: a bundle created after the backfill (no plan row), plus one week row a new build already pushed for that user.
  one oi530_g "INSERT INTO public.user_progress (user_id, plan_json) VALUES ('$UNEW', '{\"plan\": {\"phase\": 3}, \"plan_start_date\": \"2026-11-02\", \"schedules\": {\"schedule_2026-11-03\": {\"t\": \"bundle\"}, \"schedule_2026-11-11\": {\"t\": \"bundle\"}}}');
    INSERT INTO public.user_schedule_weeks (user_id, week_start, days) VALUES ('$UNEW', '2026-11-02', '{\"schedule_2026-11-03\": {\"t\": \"device\"}}');" >/dev/null
  r=$(gate_row oi530_g "$gf" | cut -d' ' -f1,4); [ "$r" = "f 1" ] || { echo "T3 FAIL: gate did not see the new bundle [$r]"; return; }
  dump_rows oi530_g | grep -v "$UNEW" > "$WORK/t3.before"
  psql_db oi530_g < "$tf" > "$WORK/t3.out" 2>&1 || { echo "T3 FAIL: top-up aborted: $(grep -m1 ERROR "$WORK/t3.out")"; return; }
  dump_rows oi530_g | grep -v "$UNEW" > "$WORK/t3.after"
  cmp -s "$WORK/t3.before" "$WORK/t3.after" || { echo "T3 FAIL: the top-up changed another user's rows"; return; }
  v=$(one oi530_g "SELECT days::text FROM public.user_schedule_weeks WHERE user_id = '$UNEW' AND week_start = '2026-11-02'")
  [ "$v" = '{"schedule_2026-11-03": {"t": "device"}}' ] || { echo "T3 FAIL: the pushed week row changed: $v"; return; }
  v=$(one oi530_g "SELECT count(*) || '/' || (SELECT weeks::text FROM public.user_workout_plan WHERE user_id = '$UNEW') FROM public.user_schedule_weeks WHERE user_id = '$UNEW'")
  [ "$v" = '2/["2026-11-02", "2026-11-09"]' ] || { echo "T3 FAIL: new user's rows [$v]"; return; }
  r=$(gate_row oi530_g "$gf" | cut -d' ' -f4); [ "$r" = 0 ] || { echo "T3 FAIL: g3 after the top-up [$r]"; return; }

  # T4: a user WITH a plan row whose bundle has a week with no row: the top-up leaves it to g1.
  fresh oi530_g4
  one oi530_g4 "DELETE FROM public.user_schedule_weeks WHERE user_id = '$U1' AND week_start = '2026-11-09'" >/dev/null || { echo "STEP FAIL at line 182"; exit 1; }
  psql_db oi530_g4 < "$tf" > "$WORK/t4.out" 2>&1 || { echo "T4 FAIL: top-up aborted"; return; }
  r=$(gate_row oi530_g4 "$gf" | cut -d' ' -f2); [ "$r" -gt 0 ] 2>/dev/null || { echo "T4 FAIL: the top-up invented a week row for a user with a plan row (g1 [$r])"; return; }

  # Damages, each in BEGIN ... ROLLBACK on a fresh database: column numbers 1=h 2=g1 3=g2 4=g3 5=g4 6=g2b.
  fresh oi530_gd
  subst "$gf" "$WORK/gate.copy.sql" "$LIVE_T0" "'$T0_SAVED'::timestamptz" "$LIVE_H::text" "'$H_SAVED'::text" || { echo "GD FAIL: subst"; return; }
  for d in GD1 GD2 GD3 GD4 GD5 GD6; do
    case $d in
      GD1) dmg="DELETE FROM public.user_schedule_weeks WHERE user_id = '$U1' AND week_start = '2026-11-09';"; want_col=2; want=pos ;;
      GD2) dmg="UPDATE public.user_progress SET plan_json = jsonb_set(plan_json, '{schedules,schedule_2026-11-04,type}', '\"workout\"') WHERE user_id = '$U1';"; want_col=3; want=pos ;;
      GD3) dmg="DELETE FROM public.user_workout_plan WHERE user_id = '$U3';"; want_col=4; want=pos ;;
      GD4) dmg="UPDATE public.user_progress SET plan_json = jsonb_set(plan_json, '{plan}', '{\"phase\": 9}') WHERE user_id = '$U1';"; want_col=5; want=pos ;;
      GD5) dmg="UPDATE public.user_schedule_weeks SET days = days || '{\"schedule_2026-11-04\": {\"newer\": true}}' WHERE user_id = '$U1' AND week_start = '2026-11-02';"; want_col=3; want=zero ;;
      GD6) dmg="UPDATE public.user_workout_plan SET plan = '{\"phase\": 4}' WHERE user_id = '$U1';"; want_col=5; want=zero ;;
    esac
    { echo "BEGIN;"; echo "SELECT pg_sleep(0.01);"; echo "$dmg"; cat "$WORK/gate.copy.sql"; echo "ROLLBACK;"; } > "$WORK/$d.sql"
    row=$(psql_db oi530_gd < "$WORK/$d.sql" | grep -E '^[tf](\|[0-9]+){9}$' | tail -1)
    v=$(echo "$row" | cut -d'|' -f"$want_col")
    case $want in
      pos) [ "${v:-0}" -gt 0 ] 2>/dev/null || { echo "$d FAIL: column $want_col did not see the damage [$row]"; return; } ;;
      zero) [ "$v" = 0 ] || { echo "$d FAIL: column $want_col counted a NEWER row [$row]"; return; } ;;
    esac
    case $d in
      GD2|GD4) [ "$(echo "$row" | cut -d'|' -f1)" = f ] || { echo "$d FAIL: h_unchanged stayed true [$row]"; return; } ;;
      GD5) [ "$(echo "$row" | cut -d'|' -f6)" -gt 0 ] || { echo "GD5 FAIL: g2b did not list the newer week [$row]"; return; } ;;
    esac
  done
  echo "GATE CASES PASSED"
}

# ── drafts A and B, and the recipe ────────────────────────────────────────────────────────────────────────────────
draft_suite() {  # draft_suite <draft-a> <draft-b> <recipe>
  fa=$1; fb=$2; fr=$3
  copy_a() { subst "$fa" "$2" "$LIVE_H" "'$(fixture_h "$1")'" || { echo "COPY_A FAILED" >&2; return 1; }; }  # copy_a <db> <out>
  INS_ANCHOR="SELECT user_id, plan_json, updated_at FROM public.user_progress WHERE plan_json IS NOT NULL;"

  # A1 on the fixture.
  replica oi530_a; dump_progress oi530_a > "$WORK/a1.before"
  n_before=$(one oi530_a "SELECT count(*) FROM public.user_progress WHERE plan_json IS NOT NULL")
  copy_a oi530_a "$WORK/a.copy.sql" || { echo "SETUP FAIL"; return; }
  psql_db oi530_a --single-transaction < "$WORK/a.copy.sql" > "$WORK/a1.out" 2>&1 || { echo "A1 FAIL: $(grep -m1 ERROR "$WORK/a1.out")"; return; }
  v=$(one oi530_a "SELECT (SELECT count(*) FROM private.oi530_plan_json_backup) || '/' || (SELECT count(*) FROM public.user_progress WHERE plan_json IS NOT NULL)")
  [ "$v" = "$n_before/0" ] || { echo "A1 FAIL: backup/left [$v], expected $n_before/0"; return; }
  python3 -I - "$WORK/a1.before" <<'PY' > "$WORK/a1.expect"
import sys
for l in open(sys.argv[1]).read().splitlines():
    uid, rest = l.split(' ', 1)
    upd = rest.rsplit(' ', 2)
    print(uid + ' NULL ' + ' '.join(upd[-2:]))
PY
  dump_progress oi530_a > "$WORK/a1.after"
  cmp -s "$WORK/a1.expect" "$WORK/a1.after" || { echo "A1 FAIL: a value is left or updated_at moved"; return; }
  # Every backed-up value equals the value the row had (compared against a dump taken on a fresh replica).
  replica oi530_ref
  v=$(psql_db oi530_ref -c "SELECT user_id || ' ' || plan_json::text FROM public.user_progress WHERE plan_json IS NOT NULL ORDER BY 1")
  w=$(psql_db oi530_a -c "SELECT user_id || ' ' || plan_json::text FROM private.oi530_plan_json_backup ORDER BY 1")
  [ "$v" = "$w" ] || { echo "A1 FAIL: a backup value differs from the original"; return; }

  # A7 privileges (on A1's database).
  for role in anon authenticated service_role; do
    v=$(one oi530_a "SELECT has_schema_privilege('$role', 'private', 'USAGE')::text || has_table_privilege('$role', 'private.oi530_plan_json_backup', 'SELECT')::text")
    [ "$v" = falsefalse ] || { echo "A7 FAIL: $role privileges [$v]"; return; }
  done
  # A9 rollback of A restores the exact values.
  sed -n '/^-- Rollback (inline/,$p' "$fa" | sed '1d; s/^-- //' > "$WORK/a.rollback.sql"
  psql_db oi530_a < "$WORK/a.rollback.sql" >/dev/null || { echo "STEP FAIL at line 248"; exit 1; }
  dump_progress oi530_a > "$WORK/a9.after"
  cmp -s "$WORK/a1.before" "$WORK/a9.after" || { echo "A9 FAIL: the rollback did not restore the values"; return; }
  # A8 account deletion removes the backup rows (re-null first is not needed: the backup table is still there).
  one oi530_a "DELETE FROM public.users WHERE id = '$U1'" >/dev/null || { echo "STEP FAIL at line 252"; exit 1; }
  v=$(one oi530_a "SELECT count(*) FROM private.oi530_plan_json_backup WHERE user_id = '$U1'")
  [ "$v" = 0 ] || { echo "A8 FAIL: backup rows survived the account deletion ($v)"; return; }

  # A2 the UNMODIFIED draft (live H) raises and changes nothing.
  replica oi530_a2; dump_progress oi530_a2 > "$WORK/a2.before"
  if psql_db oi530_a2 --single-transaction < "$fa" > "$WORK/a2.out" 2>&1; then echo "A2 FAIL: the live-H draft applied on a fixture"; return; fi
  grep -q 'not as gated' "$WORK/a2.out" || { echo "A2 FAIL: aborted for another reason: $(grep -m1 ERROR "$WORK/a2.out")"; return; }
  dump_progress oi530_a2 > "$WORK/a2.after"; cmp -s "$WORK/a2.before" "$WORK/a2.after" || { echo "A2 FAIL: rows changed"; return; }
  v=$(one oi530_a2 "SELECT to_regclass('private.oi530_plan_json_backup') IS NULL")
  [ "$v" = t ] || { echo "A2 FAIL: the backup table exists"; return; }

  # A3 no transaction: LOCK TABLE errors, nothing changes.
  replica oi530_a3; dump_progress oi530_a3 > "$WORK/a3.before"
  copy_a oi530_a3 "$WORK/a3.copy.sql" || { echo "SETUP FAIL"; return; }
  if psql_db oi530_a3 < "$WORK/a3.copy.sql" > "$WORK/a3.out" 2>&1; then echo "A3 FAIL: applied outside a transaction"; return; fi
  dump_progress oi530_a3 > "$WORK/a3.after"; cmp -s "$WORK/a3.before" "$WORK/a3.after" || { echo "A3 FAIL: rows changed"; return; }

  # In-transaction cases (a statement injected right after the backup INSERT, same session): each must raise, nothing
  # changes. AC1 a backed-up value CHANGED; AC2 a backed-up value set NULL; AC3 one backup row deleted.
  for c in AC1 AC2 AC3; do
    case $c in
      AC1) sql="UPDATE public.user_progress SET plan_json = jsonb_set(plan_json, '{plan,changed}', 'true') WHERE user_id = '$U1';" ;;
      AC2) sql="UPDATE public.user_progress SET plan_json = NULL WHERE user_id = '$U1';" ;;
      AC3) sql="DELETE FROM private.oi530_plan_json_backup WHERE user_id = '$U1';" ;;
    esac
    replica oi530_ac; dump_progress oi530_ac > "$WORK/$c.before"
    copy_a oi530_ac "$WORK/$c.base.sql" || { echo "SETUP FAIL"; return; }
    inject_after "$WORK/$c.base.sql" "$WORK/$c.sql" "$INS_ANCHOR" "$sql" || { echo "SETUP FAIL"; return; }
    if psql_db oi530_ac --single-transaction < "$WORK/$c.sql" > "$WORK/$c.out" 2>&1; then echo "$c FAIL: applied"; return; fi
    grep -q 'nulled for' "$WORK/$c.out" || { echo "$c FAIL: aborted for another reason: $(grep -m1 ERROR "$WORK/$c.out")"; return; }
    dump_progress oi530_ac > "$WORK/$c.after"; cmp -s "$WORK/$c.before" "$WORK/$c.after" || { echo "$c FAIL: rows changed"; return; }
  done

  # A4 a concurrent writer: session 2 waits behind A's lock; its value survives, B refuses, the recipe backs it up
  # and nulls it, then B drops the column.
  replica oi530_a4
  copy_a oi530_a4 "$WORK/a4.base.sql" || { echo "SETUP FAIL"; return; }
  inject_after "$WORK/a4.base.sql" "$WORK/a4.sql" "$INS_ANCHOR" "SELECT pg_sleep(3);" || { echo "SETUP FAIL"; return; }
  psql_db oi530_a4 --single-transaction < "$WORK/a4.sql" > "$WORK/a4.out" 2>&1 &
  apid=$!
  sleep 1
  one oi530_a4 "UPDATE public.user_progress SET plan_json = '{\"late\": 1}' WHERE user_id = '$U3'" >/dev/null || { echo "STEP FAIL at line 294"; exit 1; }
  wait $apid || { echo "A4 FAIL: A aborted: $(grep -m1 ERROR "$WORK/a4.out")"; return; }
  v=$(one oi530_a4 "SELECT plan_json::text FROM public.user_progress WHERE user_id = '$U3'")
  [ "$v" = '{"late": 1}' ] || { echo "A4 FAIL: the late value was nulled or lost [$v]"; return; }
  if psql_db oi530_a4 --single-transaction < "$fb" > "$WORK/b1.out" 2>&1; then echo "B1 FAIL: B dropped over a late value"; return; fi
  grep -q 'written again' "$WORK/b1.out" || { echo "B1 FAIL: aborted for another reason: $(grep -m1 ERROR "$WORK/b1.out")"; return; }
  psql_db oi530_a4 < "$fr" > "$WORK/r1.out" 2>&1 || { echo "R1 FAIL: the recipe aborted: $(grep -m1 ERROR "$WORK/r1.out")"; return; }
  v=$(one oi530_a4 "SELECT count(*) || '/' || (SELECT count(*) FROM public.user_progress WHERE plan_json IS NOT NULL) FROM private.oi530_plan_json_backup WHERE user_id = '$U3'")
  [ "$v" = "2/0" ] || { echo "R1 FAIL: U3 backup rows / values left [$v]"; return; }
  psql_db oi530_a4 --single-transaction < "$fb" > "$WORK/b2.out" 2>&1 || { echo "B2 FAIL: $(grep -m1 ERROR "$WORK/b2.out")"; return; }
  v=$(one oi530_a4 "SELECT count(*) FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'user_progress' AND column_name = 'plan_json'")
  [ "$v" = 0 ] || { echo "B2 FAIL: the column is still there"; return; }
  # B rollback (re-add + A rollback) restores the latest backed-up values.
  sed -n '/^-- Rollback (inline/,$p' "$fb" | grep -v '^-- then\|^-- Rollback' | sed 's/^-- //' > "$WORK/b.rollback.sql"
  psql_db oi530_a4 < "$WORK/b.rollback.sql" >/dev/null || { echo "STEP FAIL at line 308"; exit 1; }
  v=$(one oi530_a4 "SELECT plan_json::text FROM public.user_progress WHERE user_id = '$U3'")
  [ "$v" = '{"late": 1}' ] || { echo "B9 FAIL: the rollback did not restore the latest value [$v]"; return; }

  # R2 the recipe when the late value EQUALS the one A backed up: exactly one row nulled. R3 on a nulled table: 0/0.
  replica oi530_r2
  copy_a oi530_r2 "$WORK/r2.a.sql" || { echo "SETUP FAIL"; return; }
  psql_db oi530_r2 --single-transaction < "$WORK/r2.a.sql" >/dev/null || { echo "STEP FAIL at line 315"; exit 1; }
  psql_db oi530_r2 < "$fr" > "$WORK/r3.out" 2>&1 || { echo "R3 FAIL: recipe on a nulled table: $(grep -m1 ERROR "$WORK/r3.out")"; return; }
  one oi530_r2 "UPDATE public.user_progress p SET plan_json = b.plan_json FROM private.oi530_plan_json_backup b WHERE b.user_id = p.user_id AND p.user_id = '$U1'" >/dev/null || { echo "STEP FAIL at line 317"; exit 1; }
  psql_db oi530_r2 < "$fr" > "$WORK/r2.out" 2>&1 || { echo "R2 FAIL: $(grep -m1 ERROR "$WORK/r2.out")"; return; }
  v=$(one oi530_r2 "SELECT count(*) || '/' || (SELECT count(*) FROM public.user_progress WHERE plan_json IS NOT NULL) FROM private.oi530_plan_json_backup WHERE user_id = '$U1'")
  [ "$v" = "2/0" ] || { echo "R2 FAIL: [$v]"; return; }

  # B3 B without its LOCK statement: the lock assertion raises, nothing dropped.
  grep -v '^LOCK TABLE public.user_progress IN ACCESS EXCLUSIVE MODE;$' "$fb" > "$WORK/b3.sql"
  cmp -s "$fb" "$WORK/b3.sql" && { echo "B3 FAIL: the LOCK line was not found"; return; }
  replica oi530_b3
  copy_a oi530_b3 "$WORK/b3.a.sql" || { echo "SETUP FAIL"; return; }
  psql_db oi530_b3 --single-transaction < "$WORK/b3.a.sql" >/dev/null || { echo "STEP FAIL at line 327"; exit 1; }
  if psql_db oi530_b3 --single-transaction < "$WORK/b3.sql" > "$WORK/b3.out" 2>&1; then echo "B3 FAIL: dropped without the lock"; return; fi
  grep -q 'lock or timeout not in force' "$WORK/b3.out" || { echo "B3 FAIL: aborted for another reason: $(grep -m1 ERROR "$WORK/b3.out")"; return; }
  echo "DRAFT CASES PASSED"
}

R=$(gate_suite "$TOPUP" "$GATE"); echo "[gate] $R"; [ "$R" = "GATE CASES PASSED" ] || exit 1
R=$(draft_suite "$DRAFT_A" "$DRAFT_B" "$RECIPE"); echo "[drafts] $R"; [ "$R" = "DRAFT CASES PASSED" ] || exit 1

# ── mutants: one change each (the copy must differ), each must make its suite fail ────────────────────────────────
mut() {  # mut <name> <file-var> <python-replace-old> <python-replace-new>
  name=$1; which=$2; old=$3; new=$4
  case $which in TOPUP) src=$TOPUP ;; GATE) src=$GATE ;; A) src=$DRAFT_A ;; B) src=$DRAFT_B ;; RECIPE) src=$RECIPE ;; esac
  python3 -I - "$src" "$WORK/$name.sql" "$old" "$new" <<'PY'
import sys
s = open(sys.argv[1]).read(); old, new = sys.argv[3], sys.argv[4]
if s.count(old) < 1: print("INVALID MUTANT: anchor not found"); sys.exit(3)
open(sys.argv[2], 'w').write(s.replace(old, new))
PY
  cmp -s "$src" "$WORK/$name.sql" && { echo "INVALID MUTANT $name: no change"; exit 1; }
  t=$TOPUP; g=$GATE; a=$DRAFT_A; b=$DRAFT_B; r=$RECIPE
  case $which in TOPUP) t="$WORK/$name.sql" ;; GATE) g="$WORK/$name.sql" ;; A) a="$WORK/$name.sql" ;; B) b="$WORK/$name.sql" ;; RECIPE) r="$WORK/$name.sql" ;; esac
  case $which in TOPUP|GATE) out=$(gate_suite "$t" "$g"); ok="GATE CASES PASSED" ;; *) out=$(draft_suite "$a" "$b" "$r"); ok="DRAFT CASES PASSED" ;; esac
  [ "$out" = "$ok" ] && { echo "[mutant] $name: SURVIVED"; exit 1; }
  case "$out" in *"SETUP FAIL"*|*"SUBST FAILED"*|*"STEP FAIL"*|*"COPY_A FAILED"*) echo "[mutant] $name: INVALID (killed by setup, not by a case: $out)"; exit 1 ;; esac
  echo "[mutant] $name: KILLED ($out)"
}

mut T_week_no_not_exists TOPUP "  AND NOT EXISTS (SELECT 1 FROM public.user_workout_plan pr WHERE pr.user_id = p.user_id)
  AND e.key" "  AND e.key"
mut T_week_do_update TOPUP "ON CONFLICT (user_id, week_start) DO NOTHING;" "ON CONFLICT (user_id, week_start) DO UPDATE SET days = EXCLUDED.days;"
mut G2_no_t0 GATE "     WHERE w.updated_at = (SELECT t0 FROM params)
       AND (w.days -> ve.key) IS DISTINCT FROM ve.value) AS g2_frozen_week_differs," "     WHERE (w.days -> ve.key) IS DISTINCT FROM ve.value) AS g2_frozen_week_differs,"
mut G4_no_t0 GATE "     WHERE pr.updated_at = (SELECT t0 FROM params)
       AND (pr.plan" "     WHERE (pr.plan"
mut G1_wrong_monday GATE "                       WHERE w.user_id = ve.user_id AND w.week_start = ve.monday)) AS g1_entry_without_week_row," "                       WHERE w.user_id = ve.user_id AND w.week_start = ve.monday + 7)) AS g1_entry_without_week_row,"
mut H_no_order_by GATE "(SELECT md5(string_agg(user_id::text || ':' || md5(plan_json::text), ',' ORDER BY user_id))" "(SELECT md5(string_agg(user_id::text || ':' || md5(plan_json::text), ','))"
mut A_null_without_join A "  UPDATE public.user_progress p SET plan_json = NULL
  FROM private.oi530_plan_json_backup b
  WHERE b.user_id = p.user_id AND p.plan_json IS NOT DISTINCT FROM b.plan_json;" "  UPDATE public.user_progress p SET plan_json = NULL WHERE plan_json IS NOT NULL;"
mut A_no_count_clause A "  IF n_nulled <> n_backup OR EXISTS" "  IF EXISTS"
mut A_no_exists_clause A "  IF n_nulled <> n_backup OR EXISTS (SELECT 1 FROM public.user_progress WHERE plan_json IS NOT NULL) THEN" "  IF n_nulled <> n_backup THEN"
mut A_guard_no_h A "IS DISTINCT FROM 'd7d7dc6348f249f49cd79b3f7123c8f4' THEN" "IS DISTINCT FROM 'd7d7dc6348f249f49cd79b3f7123c8f4' AND false THEN"
mut A_no_revoke A "REVOKE ALL ON TABLE private.oi530_plan_json_backup FROM PUBLIC, anon, authenticated, service_role;" "-- revoke removed"
mut R_no_run_scope RECIPE "  SELECT count(*) INTO n_backup FROM private.oi530_plan_json_backup WHERE backed_up_at = now();" "  SELECT count(*) INTO n_backup FROM private.oi530_plan_json_backup;"
mut B_no_exists_check B "  IF EXISTS (SELECT 1 FROM public.user_progress WHERE plan_json IS NOT NULL) THEN" "  IF false THEN"
mut B_no_lock_assert B "  IF current_setting('lock_timeout') <> '5s'
     OR NOT EXISTS (SELECT 1 FROM pg_locks WHERE pid = pg_backend_pid() AND granted
                    AND relation = 'public.user_progress'::regclass AND mode = 'AccessExclusiveLock') THEN" "  IF false THEN"
echo "PASS: every case green; every mutant killed"
