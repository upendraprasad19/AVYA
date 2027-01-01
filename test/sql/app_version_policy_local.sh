#!/usr/bin/env bash
# Local rehearsal of app_version_policy in a throwaway supabase/postgres container. Never touches prod.
# The live default privileges on new tables are set first, so the file's REVOKEs are tested. Applied VERBATIM, twice.
#
# Usage: bash test/sql/app_version_policy_local.sh        (exit 0 = every case passed)
#        FSQL=<file> bash test/sql/app_version_policy_local.sh   (a mutated copy)
set -u -o pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
FSQL="${FSQL:-$ROOT/supabase/migrations/241_app_version_policy.sql}"
C="verfloor-pgtest-$$"
IMG="public.ecr.aws/supabase/postgres:17.6.1.084"
FAILS=0
trap 'docker rm -f "$C" >/dev/null 2>&1 || true' EXIT

[ -f "$FSQL" ] || { echo "MISSING FILE: $FSQL"; exit 2; }
docker image inspect "$IMG" >/dev/null 2>&1 || { echo "image $IMG is not present locally (no pull attempted)"; exit 2; }
pg() { docker exec -i -e PGOPTIONS='-c client_min_messages=warning' "$C" psql -U postgres -X -q -t -A -v ON_ERROR_STOP=1 "$@" 2>&1; }
docker run -d --name "$C" -e POSTGRES_PASSWORD=x "$IMG" >/dev/null || { echo "docker run failed"; exit 2; }
ok=0
for _ in $(seq 1 120); do
  if pg -c 'select 1' >/dev/null; then ok=$((ok + 1)); [ "$ok" -ge 3 ] && break; else ok=0; fi
  sleep 1
done
[ "$ok" -ge 3 ] || { echo "postgres did not become ready"; exit 2; }
pg -c 'ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO anon, authenticated, service_role' || exit 2

want() { # $1 name, $2 expected text, $3 actual
  case "$3" in *"$2"*) echo "ok   $1" ;; *) echo "FAIL $1: wanted [$2], got [$3]"; FAILS=$((FAILS + 1)) ;; esac
}
as() { pg -c "SET ROLE $1; $2"; }

pg < "$FSQL" || { echo 'the SQL file failed to apply'; exit 2; }
want 'two rows, everything open' 'android|0|0;android_test|0|0' \
  "$(pg -c "select string_agg(platform||'|'||min_supported_build||'|'||latest_published_build, ';' order by platform) from public.app_version_policy")"
want 'a floor above what is out is refused' 'app_version_policy_floor_is_out' \
  "$(pg -c "update public.app_version_policy set min_supported_build = 60 where platform = 'android'")"
want 'a negative floor is refused' 'app_version_policy_floor_is_out' \
  "$(pg -c "update public.app_version_policy set min_supported_build = -1 where platform = 'android'")"
want 'another platform is refused' 'app_version_policy_platform_check' \
  "$(pg -c "insert into public.app_version_policy (platform) values ('web')")"
pg -c "update public.app_version_policy set latest_published_build = 60, min_supported_build = 60 where platform = 'android'" || { echo 'FAIL one step for both numbers'; FAILS=$((FAILS + 1)); }
pg < "$FSQL" || { echo 'FAIL second run'; FAILS=$((FAILS + 1)); }
for r in anon authenticated; do
  want "$r reads, and a second run kept the floor" '60' \
    "$(as "$r" "select min_supported_build from public.app_version_policy where platform = 'android'")"
  for q in "update public.app_version_policy set min_supported_build = 0" \
    "insert into public.app_version_policy (platform) values ('android')" \
    "delete from public.app_version_policy" "truncate public.app_version_policy"; do
    want "$r: ${q%% *}" 'permission denied' "$(as "$r" "$q")"
  done
done
want 'row security is on' 't' "$(pg -c "select relrowsecurity from pg_class where oid = 'public.app_version_policy'::regclass")"
echo "failures: $FAILS"
[ "$FAILS" -eq 0 ]
