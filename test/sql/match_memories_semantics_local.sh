#!/usr/bin/env bash
# Local rehearsal: the retrieval SEMANTICS of match_memories (moved here from the live
# test/edge_functions/pgvector_test.dart T22/T23/T20 by migration 211, OI-78: the function is
# service-only now, so a signed-in client can no longer run them). Throwaway
# supabase/postgres container; the REAL migration 20260331000001 is applied verbatim, then the
# match_memories REVOKE/GRANT statements are extracted from migration 211 and applied, then each
# case runs as service_role (the only caller) or as authenticated/anon (must be refused).
# Usage: bash test/sql/match_memories_semantics_local.sh   (exit 0 = every case passed)
set -u -o pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; ROOT="$(cd "$HERE/../.." && pwd)"
PGV="$ROOT/supabase/migrations/20260331000001_add_pgvector_memory.sql"
M211="${M211:-$ROOT/supabase/migrations/211_revoke_client_grants_oi184_oi78.sql}"
C="oi78-mm-pgtest"; IMG="public.ecr.aws/supabase/postgres:17.6.1.084"; FAILS=0
trap 'docker rm -f "$C" >/dev/null 2>&1 || true' EXIT
for f in "$PGV" "$M211"; do [ -f "$f" ] || { echo "MISSING FILE: $f"; exit 2; }; done
docker image inspect "$IMG" >/dev/null 2>&1 || { echo "image missing"; exit 2; }
pg() { docker exec -i -e PGOPTIONS='-c client_min_messages=warning' "$C" psql -U postgres -X -q -v ON_ERROR_STOP=1 "$@"; }
docker rm -f "$C" >/dev/null 2>&1 || true
docker run -d --name "$C" -e POSTGRES_PASSWORD=x "$IMG" >/dev/null || exit 2
ok=0; for _ in $(seq 1 120); do if pg -c 'select 1' >/dev/null 2>&1; then ok=$((ok+1)); [ $ok -ge 3 ] && break; else ok=0; fi; sleep 1; done
[ $ok -ge 3 ] || { echo "postgres not ready"; exit 2; }
UA='aaaaaaaa-0000-0000-0000-00000000000a'; UB='bbbbbbbb-0000-0000-0000-00000000000b'; UC='cccccccc-0000-0000-0000-00000000000c'
pg -c "CREATE TABLE public.users (id uuid PRIMARY KEY); INSERT INTO public.users VALUES ('$UA'),('$UB'),('$UC');" || exit 2
pg < "$PGV" || { echo "pgvector migration failed to apply"; exit 2; }
pg -c "REVOKE EXECUTE ON FUNCTION public.match_memories(uuid, extensions.vector, integer, double precision) FROM PUBLIC, service_role" || exit 2
# the match_memories statements of migration 211 (comments stripped, split on ';'), applied as written
python3 - "$M211" > /tmp/mm_acl.$$.sql <<'PY' || { echo "could not read migration 211"; exit 2; }
import re, sys
sql = "\n".join(l for l in open(sys.argv[1]).read().split("\n") if not l.lstrip().startswith("--"))
for st in sql.split(";"):
    if "match_memories" in st and re.search(r"\b(REVOKE|GRANT)\b", st):
        print(st.strip() + ";")
PY
[ "$(grep -c 'REVOKE\|GRANT' /tmp/mm_acl.$$.sql)" -eq 2 ] || { echo "expected exactly 2 match_memories ACL statements in migration 211"; cat /tmp/mm_acl.$$.sql; exit 2; }
docker cp /tmp/mm_acl.$$.sql "$C":/tmp/mm_acl.sql && rm -f /tmp/mm_acl.$$.sql
pg -f /tmp/mm_acl.sql || { echo "applying the match_memories ACL statements failed"; exit 2; }
# deterministic 768-d vectors: e1 = (1,0,..), e2 = (0,1,0,..), same direction for the same label
vec() { # index of the 1 (1-based)
  python3 -c "import sys;i=int(sys.argv[1]);print('['+','.join('1' if k==i else '0' for k in range(1,769))+']')" "$1"; }
V1=$(vec 1); V2=$(vec 2)
pg -c "INSERT INTO public.memory_embeddings(user_id,embedding,content,source_type) VALUES ('$UA','$V1','User does 4-day push/pull/legs split','coaching_note'),('$UA','$V1','User dislikes cardio','conversation'),('$UB','$V1','UB private memory','conversation');"
q() { # role, sql -> full output
  printf "set role %s;\n%s;\n" "$1" "$2" | docker exec -i -e PGOPTIONS='-c client_min_messages=warning' "$C" psql -U postgres -X -q -t -A -v ON_ERROR_STOP=0 2>&1; }
chk() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 (expected '$2', got '$3')"; FAILS=$((FAILS+1)); fi; }
call() { echo "select count(*) from public.match_memories('$1'::uuid, '$2'::extensions.vector, 5, 0.65)"; }
chk "service_role: identical vector matches both rows (T22)" "2" "$(q service_role "$(call $UA "$V1")" | tail -1)"
chk "service_role: top match carries the stored content (T22)" "t" "$(q service_role "select (select content from public.match_memories('$UA'::uuid,'$V1'::extensions.vector,1,0.65)) like '%push/pull/legs%' or (select content from public.match_memories('$UA'::uuid,'$V1'::extensions.vector,1,0.65)) like '%cardio%'" | tail -1)"
chk "service_role: orthogonal vector is below the threshold (T23)" "0" "$(q service_role "$(call $UA "$V2")" | tail -1)"
chk "service_role: a user with no memories gets nothing (T20)" "0" "$(q service_role "$(call $UC "$V1")" | tail -1)"
chk "service_role: each user sees only their own rows (UB has exactly 1)" "1" "$(q service_role "$(call $UB "$V1")" | tail -1)"
chk "service_role: UB's row is UB's, not UA's" "UB private memory" "$(q service_role "select content from public.match_memories('$UB'::uuid,'$V1'::extensions.vector,5,0.65)" | tail -1)"
chk "authenticated: refused at EXECUTE" "denied" "$(q authenticated "$(call $UA "$V1")" | grep -q 'permission denied for function' && echo denied || echo allowed)"
chk "anon: refused at EXECUTE" "denied" "$(q anon "$(call $UA "$V1")" | grep -q 'permission denied for function' && echo denied || echo allowed)"
echo; [ "$FAILS" -eq 0 ] && { echo "ALL PASSED"; exit 0; } || { echo "$FAILS FAILED"; exit 1; }
