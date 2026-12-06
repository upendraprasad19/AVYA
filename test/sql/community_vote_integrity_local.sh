#!/usr/bin/env bash
# Local rehearsal of community vote integrity (OI-624) in a throwaway supabase/postgres
# container. Never touches prod.
#
# Fixture: the live shape (read 2026-12-06) of users, user_custom_foods and
# user_custom_exercises (own-only SELECT policies, RLS on), community_reviews (RLS on, the three
# live policies, UNIQUE (reviewer_id, item_type, item_id), reviewer_id FK users(id) ON DELETE
# SET NULL, ALL table privileges for anon / authenticated / service_role as the platform
# default), the live auto_approve_community_item() (post migration 201 text) and its AFTER INSERT
# trigger. Then the migration is applied VERBATIM (one transaction, as apply_migration does) and
# each case runs, as the real roles (SET LOCAL ROLE + request.jwt.claim.sub).
#
# Usage: bash test/sql/community_vote_integrity_local.sh   (exit 0 = every case passed)
#   F=<path> overrides the file under test (the mutation proof points it at a mutated copy).
set -u -o pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
F="${F:-$HERE/../../supabase/migrations/203_community_vote_integrity.sql}"
C="cvi-pgtest-$$"
IMG="public.ecr.aws/supabase/postgres:17.6.1.084"
FAILS=0

cleanup() { docker rm -f "$C" >/dev/null 2>&1 || true; }
trap cleanup EXIT

[ -f "$F" ] || { echo "MISSING FILE: $F"; exit 2; }
docker image inspect "$IMG" >/dev/null 2>&1 || { echo "image $IMG is not present locally (no pull attempted)"; exit 2; }

pg() { docker exec -i -e PGOPTIONS='-c client_min_messages=warning' "$C" psql -U postgres -X -q -v ON_ERROR_STOP=1 "$@"; }
ok()   { echo "PASS  $1"; }
bad()  { echo "FAIL  $1"; FAILS=$((FAILS + 1)); }
val()  { pg -t -A -c "$1"; }
# as <role> <uid> <sql>: one transaction as the real role with auth.uid() = uid; prints output, returns psql's status.
as() {
  local role="$1" uid="$2" sql="$3"
  printf "begin;\nset local role %s;\nselect set_config('request.jwt.claim.sub', '%s', true);\n%s;\ncommit;\n" "$role" "$uid" "$sql" | pg -t -A 2>&1
}

# as_json <role> <uid> <sql>: identity ONLY in request.jwt.claims (the PostgREST 12+ shape), claim.sub empty.
as_json() {
  local role="$1" uid="$2" sql="$3"
  printf "begin;\nset local role %s;\nselect set_config('request.jwt.claim.sub', '', true);\nselect set_config('request.jwt.claims', '{\"sub\":\"%s\",\"role\":\"%s\"}', true);\n%s;\ncommit;\n" "$role" "$uid" "$role" "$sql" | pg -t -A 2>&1
}

docker rm -f "$C" >/dev/null 2>&1 || true
docker run -d --name "$C" -e POSTGRES_PASSWORD=pw "$IMG" >/dev/null || { echo "could not start the container"; exit 2; }
for i in $(seq 1 60); do docker exec "$C" pg_isready -U postgres >/dev/null 2>&1 && break; sleep 1; done
sleep 3
for i in $(seq 1 30); do docker exec "$C" psql -U postgres -X -q -t -A -c 'select 1' >/dev/null 2>&1 && break; sleep 1; done
sleep 1

pg <<'SQL'
CREATE TABLE public.users (id uuid PRIMARY KEY);
-- the LIVE policies of public.users (read 2026-12-06): every one is auth.uid() = id, including DELETE
ALTER TABLE public.users ENABLE ROW LEVEL SECURITY;
CREATE POLICY users_select_own ON public.users FOR SELECT TO public USING ((SELECT auth.uid()) = id);
CREATE POLICY users_insert_own ON public.users FOR INSERT TO public WITH CHECK ((SELECT auth.uid()) = id);
CREATE POLICY users_update_own ON public.users FOR UPDATE TO public USING ((SELECT auth.uid()) = id) WITH CHECK ((SELECT auth.uid()) = id);
CREATE POLICY users_delete_own ON public.users FOR DELETE TO public USING ((SELECT auth.uid()) = id);
CREATE TABLE public.user_custom_foods (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid REFERENCES public.users(id) ON DELETE SET NULL,
  calories_per_100g numeric DEFAULT 100, protein_per_100g numeric DEFAULT 5,
  carbs_per_100g numeric DEFAULT 20, fat_per_100g numeric DEFAULT 3,
  submitted_to_db boolean DEFAULT true, approved boolean DEFAULT false
);
CREATE TABLE public.user_custom_exercises (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid REFERENCES public.users(id) ON DELETE SET NULL,
  approved_for_library boolean DEFAULT false
);
ALTER TABLE public.user_custom_foods ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_custom_exercises ENABLE ROW LEVEL SECURITY;
CREATE POLICY foods_select_own ON public.user_custom_foods FOR SELECT TO public USING ((SELECT auth.uid()) = user_id);
CREATE POLICY exercises_select_own ON public.user_custom_exercises FOR SELECT TO public USING ((SELECT auth.uid()) = user_id);
-- the live insert policies (a client picks the row id): the vote-first bypass depends on them
CREATE POLICY foods_insert_own ON public.user_custom_foods FOR INSERT TO public WITH CHECK ((SELECT auth.uid()) = user_id);
CREATE POLICY exercises_insert_own ON public.user_custom_exercises FOR INSERT TO public WITH CHECK ((SELECT auth.uid()) = user_id);
CREATE POLICY foods_update_own ON public.user_custom_foods FOR UPDATE TO public USING ((SELECT auth.uid()) = user_id) WITH CHECK ((SELECT auth.uid()) = user_id);
CREATE POLICY exercises_update_own ON public.user_custom_exercises FOR UPDATE TO public USING ((SELECT auth.uid()) = user_id) WITH CHECK ((SELECT auth.uid()) = user_id);
CREATE POLICY foods_delete_own ON public.user_custom_foods FOR DELETE TO public USING ((SELECT auth.uid()) = user_id);
CREATE POLICY exercises_delete_own ON public.user_custom_exercises FOR DELETE TO public USING ((SELECT auth.uid()) = user_id);
-- the live BEFORE UPDATE trigger on both owner tables: the REAL built-in (it returns NULL for an unchanged row)
CREATE TRIGGER trg_suppress_redundant_updates BEFORE UPDATE ON public.user_custom_foods FOR EACH ROW EXECUTE FUNCTION suppress_redundant_updates_trigger();
CREATE TRIGGER trg_suppress_redundant_updates BEFORE UPDATE ON public.user_custom_exercises FOR EACH ROW EXECUTE FUNCTION suppress_redundant_updates_trigger();

CREATE TABLE public.community_reviews (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  reviewer_id uuid REFERENCES public.users(id) ON DELETE SET NULL,
  item_type text NOT NULL CHECK (item_type IN ('food', 'exercise')),
  item_id uuid NOT NULL,
  vote text NOT NULL CHECK (vote IN ('approve', 'reject')),
  created_at timestamptz DEFAULT now(),
  UNIQUE (reviewer_id, item_type, item_id)
);
CREATE INDEX idx_community_reviews_item ON public.community_reviews (item_type, item_id);
ALTER TABLE public.community_reviews ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Users can insert own review" ON public.community_reviews FOR INSERT TO public WITH CHECK ((SELECT auth.uid()) = reviewer_id);
CREATE POLICY "Users can read own reviews" ON public.community_reviews FOR SELECT TO public USING ((SELECT auth.uid()) = reviewer_id);
CREATE POLICY "Users can update own review" ON public.community_reviews FOR UPDATE TO public USING ((SELECT auth.uid()) = reviewer_id) WITH CHECK ((SELECT auth.uid()) = reviewer_id);
GRANT ALL ON public.users, public.user_custom_foods, public.user_custom_exercises, public.community_reviews TO anon, authenticated, service_role;

-- The live approval function (post migration 201) and its trigger, ACL as live.
CREATE OR REPLACE FUNCTION public.auto_approve_community_item()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
DECLARE approve_count int; v_item_type text; v_item_id uuid;
BEGIN
  v_item_type := NEW.item_type; v_item_id := NEW.item_id;
  IF NEW.vote = 'approve' THEN
    SELECT count(*) INTO approve_count FROM community_reviews WHERE item_type = v_item_type AND item_id = v_item_id AND vote = 'approve';
    IF approve_count >= 10 THEN
      IF v_item_type = 'food' THEN
        UPDATE user_custom_foods SET approved = true WHERE id = v_item_id AND approved IS NOT TRUE AND submitted_to_db = true
          AND calories_per_100g IS NOT NULL AND protein_per_100g IS NOT NULL AND carbs_per_100g IS NOT NULL AND fat_per_100g IS NOT NULL;
      ELSIF v_item_type = 'exercise' THEN
        UPDATE user_custom_exercises SET approved_for_library = true WHERE id = v_item_id AND approved_for_library = false;
      END IF;
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public.auto_approve_community_item() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.auto_approve_community_item() TO service_role;
CREATE TRIGGER trg_auto_approve_community AFTER INSERT ON public.community_reviews
  FOR EACH ROW EXECUTE FUNCTION public.auto_approve_community_item();

-- n distinct NEW reviewers (users rows created) vote 'approve' on one item, one INSERT each.
CREATE FUNCTION public.cast_votes(p_type text, p_id uuid, n int) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE u uuid;
BEGIN
  FOR i IN 1..n LOOP
    u := gen_random_uuid();
    INSERT INTO users (id) VALUES (u);
    INSERT INTO community_reviews (reviewer_id, item_type, item_id, vote) VALUES (u, p_type, p_id, 'approve');
  END LOOP;
END $f$;
SQL

# The LIVE auth.uid() (read 2026-12-06: claim.sub, else the JSON claims). The image ships an older one that
# ignores request.jwt.claims, and only the auth schema owner may replace it.
docker exec -i -e PGPASSWORD=pw "$C" psql -h localhost -U supabase_admin -X -q -v ON_ERROR_STOP=1 -d postgres <<'SQL' >/dev/null || { echo "could not install the live auth.uid()"; exit 2; }
CREATE OR REPLACE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $f$
  select coalesce(nullif(current_setting('request.jwt.claim.sub', true), ''), (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub'))::uuid
$f$;
SQL

OWNF=00000000-0000-0000-0000-00000000aaa1   # owner of the food items
OWNE=00000000-0000-0000-0000-00000000aaa2   # owner of the exercise items
REV=00000000-0000-0000-0000-00000000bbb1    # an ordinary reviewer
pg -c "insert into users (id) values ('$OWNF'), ('$OWNE'), ('$REV')" >/dev/null
mkfood() { pg -c "insert into user_custom_foods (id, user_id) values ('$1', ${2:-NULL})" >/dev/null; }
mkex() { pg -c "insert into user_custom_exercises (id, user_id) values ('$1', ${2:-NULL})" >/dev/null; }
votes() { val "select count(*) from community_reviews where item_id='$1'"; }
appr() { val "select approved from user_custom_foods where id='$1'"; }
FD=00000000-0000-0000-0000-0000000000a1; ED=00000000-0000-0000-0000-0000000000a2
pg -c "insert into user_custom_foods (id, user_id) values ('$FD', '$OWNF')" >/dev/null
pg -c "insert into user_custom_exercises (id, user_id) values ('$ED', '$OWNE')" >/dev/null

# PRE-state: the defects, on the unmigrated fixture.
out="$(as authenticated "$OWNF" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$OWNF', 'food', '$FD', 'approve')")"; rc=$?
[ $rc -eq 0 ] && ok "PRE: an owner can vote approve on their OWN food (defect 1)" || bad "PRE: defect 1 did not reproduce ($out)"
out="$(as authenticated "$OWNF" "update community_reviews set vote = 'reject' where reviewer_id = '$OWNF' and item_id = '$FD'")"; rc=$?
[ "$(val "select vote from community_reviews where reviewer_id='$OWNF' and item_id='$FD'")" = "reject" ] && ok "PRE: a reviewer can rewrite their own vote (defect 2)" || bad "PRE: defect 2 did not reproduce ($out)"
pg -c "delete from community_reviews" >/dev/null
# PRE (round 3, seat F): ONE account deletes its own users row; its item loses its owner and its vote its reviewer.
PU=00000000-0000-0000-0000-00000000a0f1; PUI=00000000-0000-0000-0000-00000000a0f2
pg -c "insert into users (id) values ('$PU')" >/dev/null; mkfood $PUI "'$PU'"
pg -c "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$PU', 'food', '$FD', 'approve')" >/dev/null
out="$(as authenticated "$PU" "delete from users where id = '$PU'")"; rc=$?
[ $rc -eq 0 ] && [ "$(val "select count(*) from user_custom_foods where id='$PUI' and user_id is null")" = "1" ] && [ "$(val "select count(*) from community_reviews where item_id='$FD' and reviewer_id is null")" = "1" ] && ok "PRE: an account can delete its OWN users row, which NULLs its item's owner and its vote's reviewer (defect 3)" || bad "PRE: defect 3 did not reproduce ($rc: $out)"
pg -c "delete from community_reviews" >/dev/null
pg -c "delete from user_custom_foods where id='$PUI'" >/dev/null

PRIV_BEFORE="$(val "select has_table_privilege('authenticated','public.community_reviews','INSERT')::text||has_table_privilege('authenticated','public.community_reviews','SELECT')::text")"
POLS_BEFORE="$(val "select string_agg(policyname, ',' order by policyname) from pg_policies where tablename='community_reviews'")"
APPR_FN_BEFORE="$(val "select md5(pg_get_functiondef('public.auto_approve_community_item'::regproc))")"
APPR_TRG_BEFORE="$(val "select pg_get_triggerdef(oid) from pg_trigger where tgname='trg_auto_approve_community'")"

# Apply the migration file verbatim, as one transaction.
if pg -1 < "$F" >/dev/null 2>&1; then ok "the migration applies cleanly"; else bad "the migration failed to apply"; fi

# Shape of the new function and trigger.
[ "$(val "select prosecdef from pg_proc where proname='refuse_own_community_vote'")" = "t" ] && ok "refuse_own_community_vote is SECURITY DEFINER" || bad "not SECURITY DEFINER"
[ "$(val "select proconfig::text from pg_proc where proname='refuse_own_community_vote'")" = '{"search_path=\"\""}' ] && ok "search_path is empty (every name qualified)" || bad "search_path not empty: $(val "select proconfig::text from pg_proc where proname='refuse_own_community_vote'")"
[ "$(val "select proacl::text from pg_proc where proname='refuse_own_community_vote'")" = "{postgres=X/postgres,service_role=X/postgres}" ] && ok "ACL is postgres + service_role only (like auto_approve_community_item)" || bad "ACL: $(val "select proacl::text from pg_proc where proname='refuse_own_community_vote'")"
[ "$(val "select has_function_privilege('anon','public.refuse_own_community_vote()','execute')::text||has_function_privilege('authenticated','public.refuse_own_community_vote()','execute')::text")" = "falsefalse" ] && ok "anon and authenticated cannot execute it" || bad "a client role can execute it"
[ "$(val "select proowner::regrole::text from pg_proc where proname='refuse_own_community_vote'")" = "postgres" ] && ok "owner is postgres" || bad "owner is not postgres"
T="$(val "select tgtype from pg_trigger where tgname='trg_refuse_own_community_vote'")"
[ "$T" = "7" ] && ok "trigger is BEFORE INSERT FOR EACH ROW (tgtype 7)" || bad "trigger tgtype is $T"
[ "$(val "select tgrelid::regclass::text from pg_trigger where tgname='trg_refuse_own_community_vote'")" = "community_reviews" ] && ok "trigger is on community_reviews" || bad "trigger on the wrong table"
for fn in refuse_own_community_vote purge_orphan_community_votes; do
  [ "$(val "select prosecdef::text||'/'||proconfig::text||'/'||proacl::text||'/'||proowner::regrole::text from pg_proc where proname='$fn'")" = 'true/{"search_path=\"\""}/{postgres=X/postgres,service_role=X/postgres}/postgres' ] && ok "$fn: SECURITY DEFINER, empty search_path, ACL postgres+service_role, owner postgres" || bad "$fn shape: $(val "select prosecdef::text||'/'||proconfig::text||'/'||proacl::text||'/'||proowner::regrole::text from pg_proc where proname='$fn'")"
done
[ "$(val "select has_function_privilege('anon','public.purge_orphan_community_votes()','execute')::text||has_function_privilege('authenticated','public.purge_orphan_community_votes()','execute')::text")" = "falsefalse" ] && ok "anon and authenticated cannot execute the purge function" || bad "a client role can execute the purge function"
for t in user_custom_foods user_custom_exercises; do
  [ "$(val "select string_agg(tgname||':'||tgtype, ',' order by tgname) from pg_trigger where tgrelid='public.$t'::regclass and not tgisinternal")" = "trg_purge_orphan_votes_id:19,trg_purge_orphan_votes_ins:7,trg_suppress_redundant_updates:19" ] && ok "$t: purge triggers BEFORE INSERT (7) and BEFORE UPDATE (19) next to the untouched suppress trigger" || bad "$t triggers: $(val "select string_agg(tgname||':'||tgtype, ',' order by tgname) from pg_trigger where tgrelid='public.$t'::regclass and not tgisinternal")"
  D="$(val "select pg_get_triggerdef(oid) from pg_trigger where tgname='trg_purge_orphan_votes_id' and tgrelid='public.$t'::regclass")"
  echo "$D" | grep -q "UPDATE OF id" && echo "$D" | grep -q "WHEN ((old.id IS DISTINCT FROM new.id))" && ok "$t: the id trigger is UPDATE OF id with WHEN old.id IS DISTINCT FROM new.id" || bad "$t id trigger def: $D"
done

# Own vote refused: food and exercise, approve and reject; error code 42501; nothing stored.
out="$(as authenticated "$OWNF" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$OWNF', 'food', '$FD', 'approve')")"; rc=$?
[ $rc -ne 0 ] && echo "$out" | grep -q "cannot vote on their own item" && ok "the owner's approve vote on their own food is refused (own message)" || bad "own food vote not refused ($rc: $out)"
out="$(as authenticated "$OWNF" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$OWNF', 'food', '$FD', 'reject')")"; rc=$?
[ $rc -ne 0 ] && echo "$out" | grep -q "cannot vote on their own item" && ok "the owner's reject vote on their own food is refused too" || bad "own reject vote not refused"
out="$(as authenticated "$OWNE" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$OWNE', 'exercise', '$ED', 'approve')")"; rc=$?
[ $rc -ne 0 ] && echo "$out" | grep -q "cannot vote on their own item" && ok "the owner's vote on their own EXERCISE is refused" || bad "own exercise vote not refused ($rc: $out)"
[ "$(votes $FD)$(votes $ED)" = "00" ] && ok "no refused vote left a row" || bad "a refused vote left a row"
out="$(as authenticated "$OWNF" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$OWNF', 'food', '$FD', 'approve')" || true)"
echo "$out" | grep -q "42501\|own item" && ok "the refusal carries the insufficient_privilege class (42501 maps to HTTP 403 in PostgREST)" || bad "the refusal does not carry 42501 or its message ($out)"
CODE="$(printf "begin;\nset local role authenticated;\nselect set_config('request.jwt.claim.sub','%s',true);\ndo \$\$ begin insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('%s','food','%s','approve'); exception when others then raise notice 'SQLSTATE=%%', sqlstate; end \$\$;\nrollback;\n" "$OWNF" "$OWNF" "$FD" | docker exec -i "$C" psql -U postgres -X -q -t -A 2>&1 | grep -o "SQLSTATE=[0-9A-Z]*")"
[ "$CODE" = "SQLSTATE=42501" ] && ok "SQLSTATE is 42501" || bad "SQLSTATE is '$CODE'"

# A vote by someone else is accepted, and the owner's refused vote does not count toward 10.
out="$(as authenticated "$REV" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$REV', 'food', '$FD', 'approve')")"; rc=$?
[ $rc -eq 0 ] && [ "$(votes $FD)" = "1" ] && ok "another reviewer's vote on the same food is accepted (the real role, the real RLS)" || bad "an ordinary vote was refused ($out)"
pg -c "select cast_votes('food', '$FD', 8)" >/dev/null
[ "$(votes $FD)" = "9" ] && [ "$(appr $FD)" = "f" ] && ok "9 votes from others: not approved" || bad "setup: $(votes $FD) votes, approved $(appr $FD)"
as authenticated "$OWNF" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$OWNF', 'food', '$FD', 'approve')" >/dev/null
[ "$(appr $FD)" = "f" ] && [ "$(votes $FD)" = "9" ] && ok "the owner's own 10th vote does NOT approve their food (the defect, closed)" || bad "the owner's vote approved the food or was stored"
pg -c "select cast_votes('food', '$FD', 1)" >/dev/null
[ "$(appr $FD)" = "t" ] && ok "the 10th vote of a non-owner still approves (the approval trigger is untouched)" || bad "the approval path broke"

# No owner to compare: a pseudonymised owner (user_id NULL), a missing item, a NULL reviewer.
NOWN=00000000-0000-0000-0000-0000000000b1; mkfood $NOWN
out="$(as authenticated "$REV" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$REV', 'food', '$NOWN', 'approve')")"; rc=$?
[ $rc -ne 0 ] && echo "$out" | grep -q "the item does not exist or has no owner" && [ "$(votes $NOWN)" = "0" ] && ok "a vote on a food whose owner is NULL (pseudonymised) is refused (23503): the own-vote rule does not depend on how an owner became NULL" || bad "NULL-owner vote not refused ($out)"
MISSING=00000000-0000-0000-0000-0000000000b2
out="$(as authenticated "$REV" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$REV', 'food', '$MISSING', 'approve')")"; rc=$?
[ $rc -ne 0 ] && echo "$out" | grep -q "the item does not exist or has no owner" && [ "$(votes $MISSING)" = "0" ] && ok "a vote on an item that does not exist is refused (23503) and stores nothing" || bad "missing-item vote not refused ($rc: $out)"
out="$(as authenticated "$REV" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$REV', 'exercise', '$MISSING', 'approve')")"; rc=$?
[ $rc -ne 0 ] && echo "$out" | grep -q "the item does not exist or has no owner" && ok "the same for a missing exercise" || bad "missing-exercise vote not refused ($rc: $out)"
sqlstate_of() { # role uid sql -> the SQLSTATE the statement raises (empty if it succeeds)
  printf "begin;\nset local role %s;\nselect set_config('request.jwt.claim.sub','%s',true);\ndo \$\$ begin %s; exception when others then raise notice 'SQLSTATE=%%', sqlstate; end \$\$;\nrollback;\n" "$1" "$2" "$3" | docker exec -i "$C" psql -U postgres -X -q -t -A 2>&1 | grep -o "SQLSTATE=[0-9A-Z]*"
}
[ "$(sqlstate_of authenticated "$REV" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$REV', 'food', '$MISSING', 'approve')")" = "SQLSTATE=23503" ] && ok "a vote on a missing item raises 23503 (foreign_key_violation, HTTP 409)" || bad "a missing-item vote raises another SQLSTATE"
[ "$(sqlstate_of authenticated "$REV" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$REV', 'banana', '$MISSING', 'approve')")" = "SQLSTATE=23514" ] && ok "an unknown item_type is rejected by the CHECK constraint (23514), not by the trigger" || bad "an unknown item_type raises $(sqlstate_of authenticated "$REV" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$REV', 'banana', '$MISSING', 'approve')")"
# THE BYPASS this rule closes: vote first on a uuid of your choosing, create the item afterwards.
BP=00000000-0000-0000-0000-0000000000b5
out="$(as authenticated "$OWNF" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$OWNF', 'food', '$BP', 'approve')")"; rc=$?
[ $rc -ne 0 ] && ok "voting FIRST on a not-yet-created item is refused" || bad "vote-first bypass still open ($out)"
out="$(as authenticated "$OWNF" "insert into user_custom_foods (id, user_id) values ('$BP', '$OWNF')")"; rc=$?
[ $rc -eq 0 ] && [ "$(votes $BP)" = "0" ] && ok "creating the item afterwards leaves it with no vote of its owner" || bad "bypass: the item exists with $(votes $BP) vote(s) ($out)"
pg -c "insert into community_reviews (reviewer_id, item_type, item_id, vote) values (NULL, 'food', '$FD', 'reject')" >/dev/null 2>&1 && ok "a NULL-reviewer insert (a deleted account's row shape) is accepted" || bad "a NULL-reviewer insert was refused"
pg -c "insert into community_reviews (reviewer_id, item_type, item_id, vote) values (NULL, 'food', '$MISSING', 'reject')" >/dev/null 2>&1 && ok "a NULL-reviewer insert on a missing item is accepted too (the trusted-path shape is untouched)" || bad "a NULL-reviewer insert on a missing item was refused"
EXR=00000000-0000-0000-0000-0000000000b3; pg -c "insert into user_custom_exercises (id, user_id) values ('$EXR', '$OWNE')" >/dev/null
out="$(as authenticated "$REV" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$REV', 'exercise', '$EXR', 'approve')")"; rc=$?
[ $rc -eq 0 ] && ok "a vote by another reviewer on an exercise is accepted" || bad "exercise vote refused ($out)"
# The two owner tables are not interchangeable: an exercise id that is also a food id of someone else.
X=00000000-0000-0000-0000-0000000000b4
pg -c "insert into user_custom_foods (id, user_id) values ('$X', '$REV'); insert into user_custom_exercises (id, user_id) values ('$X', '$OWNE')" >/dev/null
out="$(as authenticated "$OWNE" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$OWNE', 'food', '$X', 'approve')")"; rc=$?
[ $rc -eq 0 ] && ok "item_type food reads the FOODS owner (an exercise owner may vote on a food that shares the id)" || bad "food vote read the exercise owner ($out)"
out="$(as authenticated "$REV" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$REV', 'exercise', '$X', 'approve')")"; rc=$?
[ $rc -eq 0 ] && ok "item_type exercise reads the EXERCISES owner (the food owner may vote on an exercise that shares the id)" || bad "exercise vote read the food owner ($out)"

# SPOOF GUARD: a spoofed reviewer_id gets the insert policy's answer, never ours (a BEFORE trigger runs before RLS).
SP=00000000-0000-0000-0000-0000000000e1; mkfood $SP "'$OWNF'"
SPM=00000000-0000-0000-0000-0000000000e2
o1="$(as authenticated "$REV" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$OWNF', 'food', '$SP', 'approve')")"; rc1=$?
o2="$(as authenticated "$REV" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$OWNF', 'food', '$SPM', 'approve')")"; rc2=$?
o3="$(as anon "" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$OWNF', 'food', '$SP', 'approve')")"; rc3=$?
o4="$(as anon "" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$OWNF', 'food', '$SPM', 'approve')")"; rc4=$?
[ $rc1 -ne 0 ] && [ $rc2 -ne 0 ] && [ $rc3 -ne 0 ] && [ $rc4 -ne 0 ] && ok "a spoofed reviewer_id is refused for authenticated and anon, on a real and on a missing item" || bad "a spoofed vote was accepted ($rc1 $rc2 $rc3 $rc4)"
for o in "$o1" "$o2" "$o3" "$o4"; do echo "$o" | grep -q "row-level security" && ! echo "$o" | grep -q "own item\|does not exist" || { bad "a spoof leaked the trigger's message: $o"; break; }; done && ok "every spoof gets the RLS message, never 'own item' or 'does not exist' (no ownership or existence oracle)"
e1="$(printf '%s\n' "$o1" | grep -o 'ERROR:.*')"; e2="$(printf '%s\n' "$o2" | grep -o 'ERROR:.*')"; e3="$(printf '%s\n' "$o3" | grep -o 'ERROR:.*')"; e4="$(printf '%s\n' "$o4" | grep -o 'ERROR:.*')"
[ -n "$e1" ] && [ "$e1" = "$e2" ] && [ -n "$e3" ] && [ "$e3" = "$e4" ] && ok "the answer for a spoof is the same whether the item exists or not" || bad "a spoof's answer differs by item existence: [$e1] vs [$e2]; [$e3] vs [$e4]"
[ "$(votes $SP)$(votes $SPM)" = "00" ] && ok "no spoofed vote left a row" || bad "a spoofed vote left a row"
# identity carried ONLY in request.jwt.claims (PostgREST 12+) is read the same way as the insert policy reads it
JF=00000000-0000-0000-0000-0000000000e3; mkfood $JF "'$OWNF'"
out="$(as_json authenticated "$OWNF" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$OWNF', 'food', '$JF', 'approve')")"; rc=$?
[ $rc -ne 0 ] && echo "$out" | grep -q "cannot vote on their own item" && ok "an owner identified only by request.jwt.claims is refused (the guard reads auth.uid() like the policy)" || bad "JSON-claims owner vote not refused ($rc: $out)"
out="$(as_json authenticated "$REV" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$REV', 'food', '$JF', 'approve')")"; rc=$?
[ $rc -eq 0 ] && ok "another reviewer identified only by request.jwt.claims votes fine" || bad "JSON-claims ordinary vote refused ($out)"
# the trusted role (no user JWT): auth.uid() is NULL, so the trigger does not judge it
TF=00000000-0000-0000-0000-0000000000e4; mkfood $TF "'$OWNF'"
pg -c "set role service_role; insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$OWNF', 'food', '$TF', 'approve')" >/dev/null 2>&1 && ok "service_role (no JWT) is not judged by the vote trigger (a trusted backfill still works)" || bad "service_role insert was refused"

# VOTES DO NOT OUTLIVE THEIR ITEM (the purge triggers).
delitem() { as authenticated "$2" "delete from user_custom_${3:-foods} where id = '$1'" >/dev/null; }
mkitem_as() { as authenticated "$2" "insert into user_custom_${4:-foods} (id, user_id) values ('$1', '$3')" >/dev/null; }
# 1b: one account votes on someone else's item, the item is deleted, the voter re-creates the same id as their own.
Q1=00000000-0000-0000-0000-0000000000f1
mkfood $Q1 "'$OWNE'"
as authenticated "$REV" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$REV', 'food', '$Q1', 'approve')" >/dev/null
[ "$(votes $Q1)" = "1" ] && ok "setup: REV's vote on OWNE's food is stored" || bad "setup vote on Q1 missing"
delitem $Q1 "$OWNE"
[ "$(votes $Q1)" = "1" ] && ok "the vote outlives the deleted item for now (orphan; no FK, as live)" || bad "setup: orphan vote missing"
mkitem_as $Q1 "$REV" "$REV"
[ "$(val "select count(*) from user_custom_foods where id='$Q1' and user_id='$REV'")" = "1" ] && [ "$(votes $Q1)" = "0" ] && ok "re-creating the id as the voter purges the orphan vote: the voter's item starts with NO vote of its owner (1b closed)" || bad "1b: item exists, votes=$(votes $Q1)"
# 1a: an owner deletes and recreates their own item: others' votes are not inherited.
Q2=00000000-0000-0000-0000-0000000000f2
mkfood $Q2 "'$OWNF'"
pg -c "select cast_votes('food', '$Q2', 3)" >/dev/null
delitem $Q2 "$OWNF"; mkitem_as $Q2 "$OWNF" "$OWNF"
[ "$(votes $Q2)" = "0" ] && ok "delete + re-create of an item by its owner does not inherit the old item's votes (1a closed)" || bad "1a: recreated item inherited $(votes $Q2) votes"
# same for exercises
Q3=00000000-0000-0000-0000-0000000000f3
mkex $Q3 "'$OWNE'"
pg -c "select cast_votes('exercise', '$Q3', 3)" >/dev/null
delitem $Q3 "$OWNE" exercises; mkitem_as $Q3 "$OWNE" "$OWNE" exercises
[ "$(votes $Q3)" = "0" ] && ok "the same for an exercise (delete + re-create purges)" || bad "exercise recreated item inherited $(votes $Q3) votes"
# a sync upsert of an EXISTING item keeps its votes (the BEFORE INSERT trigger fires on it too)
Q4=00000000-0000-0000-0000-0000000000f4
mkfood $Q4 "'$OWNF'"
pg -c "select cast_votes('food', '$Q4', 4)" >/dev/null
as authenticated "$OWNF" "insert into user_custom_foods (id, user_id, calories_per_100g) values ('$Q4', '$OWNF', 1) on conflict (id) do update set calories_per_100g = excluded.calories_per_100g" >/dev/null
[ "$(votes $Q4)" = "4" ] && [ "$(val "select calories_per_100g from user_custom_foods where id='$Q4'")" = "1" ] && ok "an upsert of an existing item updates it and keeps its 4 votes" || bad "upsert wiped or skipped: votes=$(votes $Q4)"
as authenticated "$OWNF" "insert into user_custom_foods (id, user_id) values ('$Q4', '$OWNF') on conflict do nothing" >/dev/null
[ "$(votes $Q4)" = "4" ] && ok "ON CONFLICT DO NOTHING on an existing item keeps its votes" || bad "do-nothing upsert wiped votes"
# an ordinary update (not of id) keeps votes
as authenticated "$OWNF" "update user_custom_foods set calories_per_100g = 2 where id = '$Q4'" >/dev/null
[ "$(votes $Q4)" = "4" ] && ok "an ordinary UPDATE keeps the votes" || bad "an ordinary update wiped votes"
# a failed insert (RLS) must not purge: the purge runs BEFORE the policy check, the statement abort undoes it
Q5=00000000-0000-0000-0000-0000000000f5
mkfood $Q5 "'$OWNF'"; pg -c "select cast_votes('food', '$Q5', 2)" >/dev/null; pg -c "delete from user_custom_foods where id='$Q5'" >/dev/null
out="$(as authenticated "$REV" "insert into user_custom_foods (id, user_id) values ('$Q5', '$OWNF')")"; rc=$?
[ $rc -ne 0 ] && [ "$(votes $Q5)" = "2" ] && ok "an insert refused by RLS (spoofed user_id) purges nothing: the orphan votes are still there" || bad "a refused insert purged votes ($rc, votes=$(votes $Q5): $out)"
out="$(as authenticated "$REV" "insert into user_custom_foods (id, user_id) values ('$Q5', '$REV')")"; rc=$?
[ $rc -eq 0 ] && [ "$(votes $Q5)" = "0" ] && ok "the same id created legitimately purges them" || bad "legit create did not purge ($rc, votes=$(votes $Q5))"
# an id UPDATE onto an id that holds orphan votes purges them; onto an id another item holds, it is a PK violation and purges nothing
Q6=00000000-0000-0000-0000-0000000000f6; Q7=00000000-0000-0000-0000-0000000000f7
mkfood $Q6 "'$OWNF'"; pg -c "select cast_votes('food', '$Q6', 2)" >/dev/null; pg -c "delete from user_custom_foods where id='$Q6'" >/dev/null
mkfood $Q7 "'$OWNF'"
as authenticated "$OWNF" "update user_custom_foods set id = '$Q6' where id = '$Q7'" >/dev/null
[ "$(val "select count(*) from user_custom_foods where id='$Q6'")" = "1" ] && [ "$(votes $Q6)" = "0" ] && ok "an item re-id'd onto an orphaned id does not inherit its votes" || bad "id update inherited $(votes $Q6) votes"
Q8=00000000-0000-0000-0000-0000000000f8
mkfood $Q8 "'$OWNF'"; pg -c "select cast_votes('food', '$Q8', 2)" >/dev/null
[ "$(sqlstate_of authenticated "$OWNF" "update user_custom_foods set id = '$Q8' where id = '$Q6'")" = "SQLSTATE=23505" ] && [ "$(votes $Q8)" = "2" ] && ok "an id update onto an id another item holds is a PK violation (23505) and leaves that item's votes alone" || bad "id collision: votes=$(votes $Q8)"
# the exercise table has its own pair
Q9=00000000-0000-0000-0000-0000000000f9
mkex $Q9 "'$OWNE'"; pg -c "select cast_votes('exercise', '$Q9', 2)" >/dev/null; pg -c "delete from user_custom_exercises where id='$Q9'" >/dev/null
mkex 00000000-0000-0000-0000-0000000000fa "'$OWNE'"
as authenticated "$OWNE" "update user_custom_exercises set id = '$Q9' where id = '00000000-0000-0000-0000-0000000000fa'" >/dev/null
[ "$(votes $Q9)" = "0" ] && ok "an exercise re-id'd onto an orphaned id does not inherit its votes" || bad "exercise id update inherited $(votes $Q9) votes"
# a food purge never touches an exercise's votes of the same id (item_type scoping)
Q10=00000000-0000-0000-0000-0000000000fb
mkex $Q10 "'$OWNE'"; pg -c "select cast_votes('exercise', '$Q10', 2)" >/dev/null
mkitem_as $Q10 "$OWNF" "$OWNF" foods
[ "$(votes $Q10)" = "2" ] && ok "creating a FOOD with an exercise's id leaves that exercise's votes (item_type scoping)" || bad "a food insert purged exercise votes ($(votes $Q10))"

# CONCURRENCY (READ COMMITTED): the item reads take FOR KEY SHARE, so a delete or id update that is in flight is waited for.
# C1: the owner's DELETE of Y is in flight; the voter creates Y as their own item; the old votes (and the voter's) must not survive.
CY=00000000-0000-0000-0000-0000000000c9
mkfood $CY "'$OWNE'"
pg -c "select cast_votes('food', '$CY', 9)" >/dev/null
as authenticated "$REV" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$REV', 'food', '$CY', 'approve')" >/dev/null
( printf "begin;\nset local role authenticated;\nselect set_config('request.jwt.claim.sub','%s',true);\ndelete from user_custom_foods where id='%s';\nselect pg_sleep(4);\ncommit;\n" "$OWNE" "$CY" | pg -t -A >/dev/null 2>&1 ) &
BG1=$!
sleep 1.5
out="$(as authenticated "$REV" "insert into user_custom_foods (id, user_id) values ('$CY', '$REV')")"; rc=$?
wait $BG1
[ $rc -eq 0 ] && [ "$(val "select count(*) from user_custom_foods where id='$CY' and user_id='$REV'")" = "1" ] && [ "$(votes $CY)" = "0" ] && ok "C1: re-creating an id while the owner's DELETE is in flight waits for it and purges (no inherited votes, no own vote left)" || bad "C1 race: rc=$rc votes=$(votes $CY): $out"
# C2: the voter's VOTE is in flight (uncommitted) while the owner deletes the item and the voter re-creates it.
CZ=00000000-0000-0000-0000-0000000000ca
mkfood $CZ "'$OWNE'"
( printf "begin;\nset local role authenticated;\nselect set_config('request.jwt.claim.sub','%s',true);\ninsert into community_reviews (reviewer_id, item_type, item_id, vote) values ('%s','food','%s','approve');\nselect pg_sleep(4);\ncommit;\n" "$REV" "$REV" "$CZ" | pg -t -A >/dev/null 2>&1 ) &
BG2=$!
sleep 1.5
as authenticated "$OWNE" "delete from user_custom_foods where id = '$CZ'" >/dev/null
out="$(as authenticated "$REV" "insert into user_custom_foods (id, user_id) values ('$CZ', '$REV')")"; rc=$?
wait $BG2
[ $rc -eq 0 ] && [ "$(val "select count(*) from user_custom_foods where id='$CZ' and user_id='$REV'")" = "1" ] && [ "$(votes $CZ)" = "0" ] && ok "C2: a vote in flight blocks the owner's DELETE until it commits, so the voter's re-created item does not keep that vote" || bad "C2 race: rc=$rc votes=$(votes $CZ) (REV's own vote on REV's own item survives): $out"

# The same two races on the EXERCISE tables (the lock lives in a different statement of each function):
# C1x: the owner's DELETE of Y is in flight; the voter creates Y as their own item; the old votes (and the voter's) must not survive.
CYX=00000000-0000-0000-0000-0000000000e9
mkex $CYX "'$OWNE'"
pg -c "select cast_votes('exercise', '$CYX', 9)" >/dev/null
as authenticated "$REV" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$REV', 'exercise', '$CYX', 'approve')" >/dev/null
( printf "begin;\nset local role authenticated;\nselect set_config('request.jwt.claim.sub','%s',true);\ndelete from user_custom_exercises where id='%s';\nselect pg_sleep(4);\ncommit;\n" "$OWNE" "$CYX" | pg -t -A >/dev/null 2>&1 ) &
BG1X=$!
sleep 1.5
out="$(as authenticated "$REV" "insert into user_custom_exercises (id, user_id) values ('$CYX', '$REV')")"; rc=$?
wait $BG1X
[ $rc -eq 0 ] && [ "$(val "select count(*) from user_custom_exercises where id='$CYX' and user_id='$REV'")" = "1" ] && [ "$(votes $CYX)" = "0" ] && ok "C1x: re-creating an id while the owner's DELETE is in flight waits for it and purges (no inherited votes, no own vote left)" || bad "C1 race: rc=$rc votes=$(votes $CYX): $out"
# C2x: the voter's VOTE is in flight (uncommitted) while the owner deletes the item and the voter re-creates it.
CZX=00000000-0000-0000-0000-0000000000ea
mkex $CZX "'$OWNE'"
( printf "begin;\nset local role authenticated;\nselect set_config('request.jwt.claim.sub','%s',true);\ninsert into community_reviews (reviewer_id, item_type, item_id, vote) values ('%s','exercise','%s','approve');\nselect pg_sleep(4);\ncommit;\n" "$REV" "$REV" "$CZX" | pg -t -A >/dev/null 2>&1 ) &
BG2X=$!
sleep 1.5
as authenticated "$OWNE" "delete from user_custom_exercises where id = '$CZX'" >/dev/null
out="$(as authenticated "$REV" "insert into user_custom_exercises (id, user_id) values ('$CZX', '$REV')")"; rc=$?
wait $BG2X
[ $rc -eq 0 ] && [ "$(val "select count(*) from user_custom_exercises where id='$CZX' and user_id='$REV'")" = "1" ] && [ "$(votes $CZX)" = "0" ] && ok "C2x: a vote in flight blocks the owner's DELETE until it commits, so the voter's re-created item does not keep that vote" || bad "C2 race: rc=$rc votes=$(votes $CZX) (REV's own vote on REV's own item survives): $out"


# Account deletion with the live foreign keys and the real built-in suppress trigger: items keep a NULL owner and their votes.
DU=00000000-0000-0000-0000-0000000000d2; DI=00000000-0000-0000-0000-0000000000d3
pg -c "insert into users (id) values ('$DU')" >/dev/null; mkfood $DI "'$DU'"; pg -c "select cast_votes('food','$DI',3)" >/dev/null
pg -c "delete from users where id='$DU'" >/dev/null 2>&1 && [ "$(val "select count(*) from user_custom_foods where id='$DI' and user_id is null")" = "1" ] && [ "$(votes $DI)" = "3" ] && ok "deleting an account keeps its items (owner NULL) and their 3 votes: the FK action updates user_id only, the purge does not fire" || bad "account deletion changed items or votes"
# ON CONFLICT DO UPDATE SET id = <an orphaned id> is an id move: it purges too.
OA=00000000-0000-0000-0000-0000000000d4; OB=00000000-0000-0000-0000-0000000000d5
mkfood $OA "'$OWNF'"; mkfood $OB "'$OWNE'"; pg -c "select cast_votes('food','$OB',2)" >/dev/null; pg -c "delete from user_custom_foods where id='$OB'" >/dev/null
as authenticated "$OWNF" "insert into user_custom_foods (id,user_id) values ('$OA','$OWNF') on conflict (id) do update set id='$OB'" >/dev/null
[ "$(val "select count(*) from user_custom_foods where id='$OB'")" = "1" ] && [ "$(votes $OB)" = "0" ] && ok "an ON CONFLICT DO UPDATE that moves the id onto an orphaned id purges the orphan votes" || bad "upsert id move kept $(votes $OB) votes"
# A statement with no user JWT (a postgres session: how onconflict_live_arbiter.sql block 7 runs) is not judged: it passes on a missing item.
out="$(pg -c "insert into community_reviews (id, reviewer_id, item_type, item_id, vote) values (gen_random_uuid(), '$REV', 'exercise', gen_random_uuid(), 'approve') on conflict (id) do update set vote = excluded.vote" 2>&1)"; rc=$?
[ $rc -eq 0 ] && ok "a no-JWT vote on a missing item with ON CONFLICT (id) DO UPDATE passes (block 7 of the arbiter script keeps its ok)" || bad "arbiter block 7 shape was refused ($out)"
# Deleted server-side and re-inserted by the owner's sync: an intended consequence, written down.
RS=00000000-0000-0000-0000-0000000000d6; mkfood $RS "'$OWNF'"; pg -c "select cast_votes('food','$RS',6)" >/dev/null; pg -c "delete from user_custom_foods where id='$RS'" >/dev/null
as authenticated "$OWNF" "insert into user_custom_foods (id,user_id) values ('$RS','$OWNF') on conflict (id) do update set user_id = excluded.user_id" >/dev/null
[ "$(votes $RS)" = "0" ] && ok "an item deleted server-side and re-inserted by its owner starts with no votes (intended; the plan says so)" || bad "a re-inserted item kept $(votes $RS) votes"

# Immutable after insert.
V=00000000-0000-0000-0000-0000000000c1; mkfood $V "'$OWNF'"
as authenticated "$REV" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$REV', 'food', '$V', 'approve')" >/dev/null
out="$(as authenticated "$REV" "update community_reviews set vote = 'reject' where reviewer_id = '$REV' and item_id = '$V'")"; rc=$?
[ $rc -ne 0 ] && echo "$out" | grep -qi "permission denied" && ok "a reviewer cannot UPDATE their vote (permission denied)" || bad "a vote UPDATE was not refused ($rc: $out)"
[ "$(val "select vote from community_reviews where reviewer_id='$REV' and item_id='$V'")" = "approve" ] && ok "the vote is unchanged" || bad "the vote changed"
out="$(as anon "$REV" "update community_reviews set vote = 'reject' where item_id = '$V'")"; rc=$?
[ $rc -ne 0 ] && ok "anon cannot UPDATE a vote" || bad "anon UPDATE not refused"
# the single-account bypass of round 3 (seat F) is closed: a client cannot delete its own users row any more
BU=00000000-0000-0000-0000-00000000a0f3; BUI=00000000-0000-0000-0000-00000000a0f4
pg -c "insert into users (id) values ('$BU')" >/dev/null; mkfood $BUI "'$BU'"
out="$(as authenticated "$BU" "delete from users where id = '$BU'")"; rc=$?
[ $rc -ne 0 ] && echo "$out" | grep -qi "permission denied" && [ "$(val "select count(*) from users where id='$BU'")" = "1" ] && [ "$(val "select user_id from user_custom_foods where id='$BUI'")" = "$BU" ] && ok "a client cannot DELETE its own users row (permission denied): the item keeps its owner" || bad "users DELETE not refused ($rc: $out)"
out="$(as anon "$BU" "delete from users where id = '$BU'")"; rc=$?
[ $rc -ne 0 ] && [ "$(val "select count(*) from users where id='$BU'")" = "1" ] && ok "anon cannot DELETE a users row either" || bad "anon users DELETE not refused"
out="$(as authenticated "$BU" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$BU', 'food', '$BUI', 'approve')")"; rc=$?
[ $rc -ne 0 ] && echo "$out" | grep -q "cannot vote on their own item" && ok "so the owner still cannot vote on their own item after trying to delete their account row" || bad "the own-vote refusal can be walked around ($out)"
[ "$(val "select has_table_privilege('authenticated','public.users','DELETE')::text||has_table_privilege('anon','public.users','DELETE')::text||has_table_privilege('service_role','public.users','DELETE')::text")" = "falsefalsetrue" ] && ok "DELETE on public.users is gone for anon and authenticated, kept for service_role" || bad "users DELETE privilege state is wrong"
[ "$(val "select has_table_privilege('authenticated','public.users','SELECT')::text||has_table_privilege('authenticated','public.users','INSERT')::text||has_table_privilege('authenticated','public.users','UPDATE')::text")" = "truetruetrue" ] && ok "SELECT, INSERT and UPDATE on public.users are untouched (the app upserts and updates its row)" || bad "another users privilege changed"
# every statement form that could rewrite a vote is refused, not only a plain UPDATE (round 2 seat B / round 3 seat E)
VF=00000000-0000-0000-0000-00000000a0f5; mkfood $VF "'$OWNF'"
as authenticated "$REV" "insert into community_reviews (reviewer_id,item_type,item_id,vote) values ('$REV','food','$VF','approve')" >/dev/null
for stmt in \
 "insert into community_reviews (reviewer_id,item_type,item_id,vote) values ('$REV','food','$VF','reject') on conflict (reviewer_id,item_type,item_id) do update set vote=excluded.vote" \
 "update community_reviews c set vote='reject' from users u where u.id=c.reviewer_id and c.reviewer_id='$REV' and c.item_id='$VF'" \
 "merge into community_reviews c using (select '$REV'::uuid r) s on c.reviewer_id=s.r and c.item_id='$VF' when matched then update set vote='reject'" \
 "select * from community_reviews where item_id='$VF' for update" ; do
  out="$(as authenticated "$REV" "$stmt")"; rc=$?
  [ $rc -ne 0 ] && echo "$out" | grep -qi "permission denied" && ok "refused (permission denied): ${stmt:0:58}" || bad "NOT refused ($rc): ${stmt:0:58} -> $out"
done
[ "$(val "select vote from community_reviews where reviewer_id='$REV' and item_id='$VF'")" = "approve" ] && ok "the vote is unchanged after every statement form" || bad "a vote changed"
[ "$(val "select has_table_privilege('authenticated','public.community_reviews','UPDATE')::text||has_table_privilege('anon','public.community_reviews','UPDATE')::text")" = "falsefalse" ] && ok "UPDATE privilege is gone for anon and authenticated" || bad "UPDATE privilege still held"
[ "$(val "select count(*) from pg_policies where tablename='community_reviews' and policyname='Users can update own review'")" = "1" ] && ok "the update policy is left in place on purpose (a DROP POLICY takes ACCESS EXCLUSIVE on 23 live auth/realtime/storage tables); it is inert behind the revoked privilege" || bad "the update policy was dropped or duplicated"
[ "$(val "select string_agg(policyname, ',' order by policyname) from pg_policies where tablename='community_reviews'")" = "$POLS_BEFORE" ] && ok "all three policies are untouched ($POLS_BEFORE)" || bad "another policy changed"
[ "$(val "select has_table_privilege('authenticated','public.community_reviews','INSERT')::text||has_table_privilege('authenticated','public.community_reviews','SELECT')::text")" = "$PRIV_BEFORE" ] && ok "INSERT and SELECT privileges of authenticated are untouched" || bad "INSERT or SELECT privilege changed"
out="$(as authenticated "$REV" "delete from community_reviews where reviewer_id = '$REV' and item_id = '$V'")"
[ "$(val "select count(*) from community_reviews where reviewer_id='$REV' and item_id='$V'")" = "1" ] && ok "a reviewer cannot DELETE their vote either (no policy; a delete then re-insert is no way round immutability)" || bad "a vote was deleted"
out="$(as authenticated "$REV" "select count(*) from community_reviews" | tail -n 1)"
[ "$out" = "$(val "select count(*) from community_reviews where reviewer_id='$REV'")" ] && ok "a reviewer still reads only their own votes" || bad "read policy changed behaviour ($out)"

# The trusted paths keep working: the foreign-key SET NULL when an account is deleted (an UPDATE run as the owner).
DELU=00000000-0000-0000-0000-0000000000d1
pg -c "insert into users (id) values ('$DELU')" >/dev/null
pg -c "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$DELU', 'food', '$V', 'approve')" >/dev/null
pg -c "delete from users where id = '$DELU'" >/dev/null 2>&1 \
  && [ "$(val "select count(*) from community_reviews where item_id='$V' and reviewer_id is null and vote='approve'")" -ge 1 ] \
  && ok "deleting an account still sets its votes' reviewer_id to NULL (the FK action is not blocked by the REVOKE)" || bad "account deletion broke the FK SET NULL"
pg -c "set role service_role; update community_reviews set vote = vote where item_id = '$V'" >/dev/null 2>&1 && ok "service_role can still UPDATE (the trusted role is unchanged)" || bad "service_role lost UPDATE"

# The approval trigger and function are byte-identical.
[ "$(val "select md5(pg_get_functiondef('public.auto_approve_community_item'::regproc))")" = "$APPR_FN_BEFORE" ] && ok "auto_approve_community_item is unchanged" || bad "auto_approve_community_item changed"
[ "$(val "select pg_get_triggerdef(oid) from pg_trigger where tgname='trg_auto_approve_community'")" = "$APPR_TRG_BEFORE" ] && ok "trg_auto_approve_community is unchanged" || bad "trg_auto_approve_community changed"

# Idempotent: the file applies twice.
if pg -1 < "$F" >/dev/null 2>&1; then ok "the migration is re-runnable (idempotent)"; else bad "a second apply failed"; fi

# Header: the four tags are present (nothing else enforces them: migration CLAUDE.md). Destructive? is no:
# the file has no DROP of any kind (no data touched, no supautils auth-table lock).
for tag in 'Intent:' 'Destructive?: no' 'Rollback strategy: inline' 'Linked diagnose-doc:'; do
  grep -q "^-- $tag" "$F" && ok "header tag $tag" || bad "header tag $tag missing"
done
# EXECUTABLE statements only (comments and blanks removed).
EXE="$(grep -v '^[[:space:]]*--' "$F" | grep -v '^[[:space:]]*$')"
[ "$(printf '%s\n' "$EXE" | sed -n '1,3p' | tr '\n' '|')" = "DO \$mig\$|BEGIN|SET LOCAL lock_timeout = '5s';|" ] && ok "the file is ONE DO block whose FIRST statement is SET LOCAL lock_timeout = '5s' (atomic, and the local cap holds whatever apply_migration does)" || bad "the DO wrapper or the first statement is wrong: $(printf '%s\n' "$EXE" | sed -n '1,3p' | tr '\n' '|')"
[ "$(printf '%s\n' "$EXE" | tail -n 3 | tr '\n' '|')" = 'REVOKE UPDATE ON public.community_reviews FROM anon, authenticated;|END|$mig$;|' ] && ok "the block ends with the REVOKE UPDATE (the immutability statement)" || bad "the block does not end with REVOKE UPDATE: $(printf '%s\n' "$EXE" | tail -n 3 | tr '\n' '|')"
[ "$(printf '%s\n' "$EXE" | grep -c '^DO ')" = "1" ] && ok "exactly one DO block (no statement outside it)" || bad "more than one DO block, or none"
EXEC="$(printf '%s\n' "$EXE" | sed -E 's:/\*[^*]*\*/::g')"
[ "$(printf '%s\n' "$EXEC" | grep -cE '^[[:space:]]*PERFORM 1 FROM public\.user_custom_(foods|exercises) [a-z] WHERE [a-z]\.id = NEW\.id FOR KEY SHARE;$')" = "2" ] && [ "$(printf '%s\n' "$EXEC" | grep -cE '^[[:space:]]*SELECT [a-z]\.user_id INTO v_owner FROM public\.user_custom_(foods|exercises) [a-z] WHERE [a-z]\.id = NEW\.item_id FOR KEY SHARE;$')" = "2" ] && ok "the four item reads are exactly the locking statements (an inline comment cannot hide a lock: two purge reads, two vote reads)" || bad "an item read is not an exact FOR KEY SHARE statement"
[ "$(printf '%s\n' "$EXE" | grep -c 'DROP TRIGGER')" = "0" ] && ok "no executable DROP TRIGGER (CREATE OR REPLACE TRIGGER only: DROP TRIGGER takes the supautils auth locks)" || bad "an executable DROP TRIGGER is present"
[ "$(printf '%s\n' "$EXE" | grep -ci 'DROP ')" = "0" ] && ok "no DROP of any kind (policy, trigger, function, ...) in the executable statements" || bad "an executable DROP is present"
# STATEMENT INVENTORY: the column-0 statement starters are exactly these (an extra REVOKE / GRANT / ALTER fails here).
INV="$(printf '%s\n' "$EXE" | grep -E '^(CREATE|REVOKE|GRANT|ALTER|DROP|INSERT|UPDATE|DELETE|TRUNCATE|SET|COMMENT|DO) ' | sed -E 's/^(CREATE OR REPLACE (FUNCTION|TRIGGER)|CREATE [A-Z ]+|REVOKE [A-Z]+|GRANT [A-Z]+|SET LOCAL|[A-Z]+) .*/\1/' | sort | uniq -c | sed -E 's/^ +//' | tr '\n' ';')"
EXPECTED_INV="2 CREATE OR REPLACE FUNCTION;5 CREATE OR REPLACE TRIGGER;1 DO;2 GRANT EXECUTE;2 REVOKE ALL;1 REVOKE DELETE;1 REVOKE UPDATE;1 SET LOCAL;"
[ "$INV" = "$EXPECTED_INV" ] && ok "the statement inventory is exactly: 1 DO, 1 SET LOCAL, 2 functions, 5 triggers, 2 REVOKE ALL, 2 GRANT EXECUTE, 1 REVOKE DELETE, 1 REVOKE UPDATE (nothing extra)" || bad "statement inventory differs: [$INV] expected [$EXPECTED_INV]"

# LOCK FOOTPRINT, measured (supautils is loaded in this image): ACCESS EXCLUSIVE locks outside the pg_ catalogs.
lockscan() { # file -> relations held ACCESS EXCLUSIVE at the end of the file
  { echo "begin;"; cat "$1"; echo "select coalesce(string_agg(distinct relation::regclass::text, ',' order by relation::regclass::text), 'none') from pg_locks where pid = pg_backend_pid() and mode = 'AccessExclusiveLock' and relation is not null and relation::regclass::text not like 'pg_%' and relation::regclass::text not like 'information_schema.%';"; echo "rollback;"; } | pg -t -A 2>&1 | tail -n 1
}
L_FULL="$(lockscan "$F")"
[ "$L_FULL" = "none" ] && ok "the file takes NO ACCESS EXCLUSIVE lock at all (functions, CREATE OR REPLACE TRIGGER and REVOKE are light)" || bad "the file holds ACCESS EXCLUSIVE on: $L_FULL"
# The reason the file has no DROP POLICY, measured on the same image: a DROP POLICY locks auth tables.
pg -c 'create policy "cvi_probe" on public.community_reviews for update to public using (false)' >/dev/null 2>&1
L_DROP="$({ echo "begin;"; echo 'drop policy "cvi_probe" on public.community_reviews;'; echo "select coalesce(string_agg(distinct relation::regclass::text, ',' order by relation::regclass::text), 'none') from pg_locks where pid = pg_backend_pid() and mode = 'AccessExclusiveLock' and relation is not null and relation::regclass::text not like 'pg_%';"; echo "rollback;"; } | pg -t -A 2>&1 | tail -n 1)"
pg -c 'drop policy if exists "cvi_probe" on public.community_reviews' >/dev/null
echo "$L_DROP" | grep -q "auth\.users" && ok "(evidence) a DROP POLICY on this table DOES take ACCESS EXCLUSIVE on auth tables here ($L_DROP): why the file has none" || bad "the supautils DROP POLICY footprint was not observed: $L_DROP"

# The runbook rollback (ONE DO block, test/sql/community_vote_integrity_rollback_do.sql) applies and
# restores the same state; it runs inside BEGIN ... ROLLBACK here so the inline block below still
# starts from the migrated state.
RBDO="$HERE/community_vote_integrity_rollback_do.sql"
[ -f "$RBDO" ] || bad "the runbook DO-block rollback file is missing"
RBDO_OUT="$({ echo "begin;"; cat "$RBDO"; echo "select has_table_privilege('authenticated','public.community_reviews','UPDATE')::text || has_table_privilege('anon','public.users','DELETE')::text || (select count(*) from pg_trigger where tgname in ('trg_refuse_own_community_vote','trg_purge_orphan_votes_ins','trg_purge_orphan_votes_id'))::text || (select count(*) from pg_proc where proname in ('refuse_own_community_vote','purge_orphan_community_votes'))::text;"; echo "rollback;"; } | pg -t -A 2>&1 | tail -n 1)"
[ "$RBDO_OUT" = "truetrue00" ] && ok "the runbook DO-block rollback applies and restores UPDATE, DELETE and removes the 5 triggers and 2 functions" || bad "the runbook DO-block rollback did not restore the state ($RBDO_OUT)"
[ "$(val "select has_table_privilege('authenticated','public.community_reviews','UPDATE')::text")" = "false" ] && ok "the runbook rehearsal was rolled back (the migrated state is intact)" || bad "the runbook rehearsal leaked"
grep -qxF 'DO $rb$' "$RBDO" && grep -qF "SET LOCAL lock_timeout = '5s';" "$RBDO" && ok "the runbook rollback is ONE DO block that starts with the 5 s cap" || bad "the runbook rollback is not a capped DO block"

# The inline rollback block restores the live state: uncomment it and apply.
RB="$(awk '/^-- Rollback \(inline, run by hand\)/{f=1; next} f' "$F" | sed 's/^-- \{0,1\}//')"
[ -n "$RB" ] && ok "the migration carries a rollback block" || bad "no rollback block"
printf '%s\n' "$RB" | grep -q '^BEGIN;' && printf '%s\n' "$RB" | grep -q "^SET LOCAL lock_timeout = '5s';" && printf '%s\n' "$RB" | grep -q '^COMMIT;' && ok "the rollback block is ONE capped transaction (BEGIN; SET LOCAL lock_timeout = '5s'; ... COMMIT;)" || bad "the rollback block is not a capped transaction"
if [ -n "$RB" ] && printf '%s\n' "$RB" | pg >/dev/null 2>&1; then ok "the rollback block applies"; else bad "the rollback block failed"; fi
[ "$(val "select has_table_privilege('authenticated','public.community_reviews','UPDATE')::text||has_table_privilege('anon','public.community_reviews','UPDATE')::text")" = "truetrue" ] && ok "after the rollback BOTH anon and authenticated hold UPDATE again (the pre-migration state)" || bad "the rollback did not restore UPDATE for both client roles"
[ "$(val "select has_table_privilege('authenticated','public.users','DELETE')::text||has_table_privilege('anon','public.users','DELETE')::text")" = "truetrue" ] && ok "after the rollback BOTH client roles hold DELETE on public.users again" || bad "the rollback did not restore DELETE on public.users"
[ "$(val "select count(*) from pg_trigger where tgname in ('trg_refuse_own_community_vote','trg_purge_orphan_votes_ins','trg_purge_orphan_votes_id')")" = "0" ] && [ "$(val "select count(*) from pg_proc where proname in ('refuse_own_community_vote','purge_orphan_community_votes')")" = "0" ] && ok "after the rollback the five triggers and two functions are gone" || bad "rollback left a trigger or function"
[ "$(val "select count(*) from pg_trigger where tgname='trg_suppress_redundant_updates'")" = "2" ] && ok "the untouched suppress triggers survive the migration and its rollback" || bad "a suppress trigger was lost"
out="$(as authenticated "$OWNF" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$OWNF', 'food', '$V', 'approve')")"; rc=$?
[ $rc -eq 0 ] && ok "after the rollback an owner can vote on their own food again (old behaviour)" || bad "rollback did not restore own votes ($out)"
as authenticated "$OWNF" "update community_reviews set vote = 'reject' where reviewer_id = '$OWNF' and item_id = '$V'" >/dev/null
[ "$(val "select vote from community_reviews where reviewer_id='$OWNF' and item_id='$V'")" = "reject" ] && ok "after the rollback a reviewer can rewrite their vote again (policy and privilege restored)" || bad "rollback did not restore the update path"

echo "---"
if [ "$FAILS" -eq 0 ]; then echo "ALL PASSED"; exit 0; else echo "$FAILS FAILED"; exit 1; fi
