#!/usr/bin/env bash
# Local proof of the workout_reminder_recap_kind migration (first month 5). LOCAL ONLY: one throwaway container.
# After 220 and 229, the file applied twice: a `recap` row of today gives neither the early nor the evening reminder,
# one of yesterday holds nobody back, an unknown kind is refused, and the rollback block runs.
#
# Usage: bash test/sql/workout_reminder_recap_kind_local.sh [file]
set -u -o pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
FN="${1:-$(ls "$ROOT"/supabase/migrations/*_workout_reminder_recap_kind.sql "$ROOT"/supabase/local/drafts/workout_reminder_recap_kind.sql 2>/dev/null | head -1)}"
CARDS="$(ls "$ROOT"/supabase/migrations/*_user_day_cards.sql | head -1)"
C="recapkind-pgtest-$$"
IMG="public.ecr.aws/supabase/postgres:17.6.1.084"
trap 'docker rm -f "$C" >/dev/null 2>&1' EXIT
docker image inspect "$IMG" >/dev/null 2>&1 || { echo "image $IMG is not present locally"; exit 2; }
pg() { docker exec -i -e PGOPTIONS='-c client_min_messages=warning' "$C" psql -U postgres -X -q -At -v ON_ERROR_STOP=1 "$@"; }
docker run -d --name "$C" -e POSTGRES_PASSWORD=x "$IMG" >/dev/null || exit 2
ok=0
for _ in $(seq 1 120); do
  if pg -c 'select 1' >/dev/null 2>&1; then ok=$((ok + 1)); [ "$ok" -ge 3 ] && break; else ok=0; fi
  sleep 1
done

pg >/dev/null <<'SQL' || { echo "fixture failed"; exit 2; }
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT EXECUTE ON FUNCTIONS TO anon, authenticated, service_role;
CREATE TABLE public.users (id uuid PRIMARY KEY);
CREATE TABLE public.user_profile (user_id uuid UNIQUE REFERENCES public.users(id) ON DELETE CASCADE,
  preferred_workout_time text, wake_up_time time without time zone);
SQL
for f in "$ROOT/supabase/migrations/220_workout_reminder_sends.sql" "$CARDS" "$ROOT/supabase/migrations/229_workout_morning_message.sql" "$FN" "$FN"; do
  pg --single-transaction < "$f" >/dev/null || { echo "FAIL: $f did not apply"; exit 1; }
done

FAILS=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$2] got [$3]"; FAILS=1; fi; }
U=00000000-0000-4000-8000-000000000001
pg -c "INSERT INTO public.users VALUES ('$U'); INSERT INTO public.user_profile VALUES ('$U', '21:00', NULL)"
claim() { pg -c "SET ROLE service_role; SELECT public.workout_reminder_claim('$U', '2031-06-15', '$1', true, ${3:-false}, '2031-06-15 $2+05:30')"; }
sent() { pg -c "SET ROLE service_role; INSERT INTO public.workout_reminder_sends VALUES ('$U', '$1', '${2:-recap}', now()) ON CONFLICT (user_id) DO UPDATE SET sent_day = excluded.sent_day, kind = excluded.kind" 2>&1; }
check "without a recap the early reminder is open" ok "$(claim early 20:30 true)"
sent 2031-06-15
check "after the recap: no early reminder" taken "$(claim early 20:30)"
check "after the recap: no evening reminder" taken "$(claim evening 21:00)"
check "a dry run says the same" taken "$(claim evening 21:00 true)"
sent 2031-06-08
check "last Sunday's recap holds nobody back" ok "$(claim evening 21:00)"
case "$(sent 2031-06-15 other)" in *workout_reminder_sends_kind_check*) echo "ok   an unknown kind is refused" ;; *) echo "FAIL an unknown kind"; FAILS=1 ;; esac
sent 2031-06-15
sed -n '/^-- Rollback (inline)/,$p' "$FN" | sed '1d; s/^-- \{0,1\}//' | pg --single-transaction || FAILS=1
check "the rollback keeps the row as an evening one" evening "$(pg -c "SELECT kind FROM public.workout_reminder_sends")"
case "$(sent 2031-06-15)" in *workout_reminder_sends_kind_check*) echo "ok   and takes no recap any more" ;; *) echo "FAIL rollback check"; FAILS=1 ;; esac
[ "$FAILS" = 0 ] && echo "ALL PASSED" || { echo FAILED; exit 1; }
