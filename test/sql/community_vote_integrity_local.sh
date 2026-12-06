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
F="${F:-$HERE/community_vote_integrity_draft.sql}"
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

docker rm -f "$C" >/dev/null 2>&1 || true
docker run -d --name "$C" -e POSTGRES_PASSWORD=pw "$IMG" >/dev/null || { echo "could not start the container"; exit 2; }
for i in $(seq 1 60); do docker exec "$C" pg_isready -U postgres >/dev/null 2>&1 && break; sleep 1; done
sleep 3
for i in $(seq 1 30); do docker exec "$C" psql -U postgres -X -q -t -A -c 'select 1' >/dev/null 2>&1 && break; sleep 1; done
sleep 1

pg <<'SQL'
CREATE TABLE public.users (id uuid PRIMARY KEY);
CREATE TABLE public.user_custom_foods (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid,
  calories_per_100g numeric DEFAULT 100, protein_per_100g numeric DEFAULT 5,
  carbs_per_100g numeric DEFAULT 20, fat_per_100g numeric DEFAULT 3,
  submitted_to_db boolean DEFAULT true, approved boolean DEFAULT false
);
CREATE TABLE public.user_custom_exercises (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid,
  approved_for_library boolean DEFAULT false
);
ALTER TABLE public.user_custom_foods ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_custom_exercises ENABLE ROW LEVEL SECURITY;
CREATE POLICY foods_select_own ON public.user_custom_foods FOR SELECT TO public USING ((SELECT auth.uid()) = user_id);
CREATE POLICY exercises_select_own ON public.user_custom_exercises FOR SELECT TO public USING ((SELECT auth.uid()) = user_id);
-- the live insert policies (a client picks the row id): the vote-first bypass depends on them
CREATE POLICY foods_insert_own ON public.user_custom_foods FOR INSERT TO public WITH CHECK ((SELECT auth.uid()) = user_id);
CREATE POLICY exercises_insert_own ON public.user_custom_exercises FOR INSERT TO public WITH CHECK ((SELECT auth.uid()) = user_id);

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

OWNF=00000000-0000-0000-0000-00000000aaa1   # owner of the food items
OWNE=00000000-0000-0000-0000-00000000aaa2   # owner of the exercise items
REV=00000000-0000-0000-0000-00000000bbb1    # an ordinary reviewer
pg -c "insert into users (id) values ('$OWNF'), ('$OWNE'), ('$REV')" >/dev/null
mkfood() { pg -c "insert into user_custom_foods (id, user_id) values ('$1', ${2:-NULL})" >/dev/null; }
mkex() { pg -c "insert into user_custom_exercises (id, user_id) values ('$1', ${2:+\'$2\'}${2:-NULL})" >/dev/null; }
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

PRIV_BEFORE="$(val "select has_table_privilege('authenticated','public.community_reviews','INSERT')::text||has_table_privilege('authenticated','public.community_reviews','SELECT')::text")"
POLS_BEFORE="$(val "select string_agg(policyname, ',' order by policyname) from pg_policies where tablename='community_reviews' and policyname <> 'Users can update own review'")"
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

# Own vote refused: food and exercise, approve and reject; error code 42501; nothing stored.
out="$(as authenticated "$OWNF" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$OWNF', 'food', '$FD', 'approve')")"; rc=$?
[ $rc -ne 0 ] && echo "$out" | grep -q "cannot vote on their own item" && ok "the owner's approve vote on their own food is refused (own message)" || bad "own food vote not refused ($rc: $out)"
out="$(as authenticated "$OWNF" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$OWNF', 'food', '$FD', 'reject')")"; rc=$?
[ $rc -ne 0 ] && echo "$out" | grep -q "cannot vote on their own item" && ok "the owner's reject vote on their own food is refused too" || bad "own reject vote not refused"
out="$(as authenticated "$OWNE" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$OWNE', 'exercise', '$ED', 'approve')")"; rc=$?
[ $rc -ne 0 ] && echo "$out" | grep -q "cannot vote on their own item" && ok "the owner's vote on their own EXERCISE is refused" || bad "own exercise vote not refused ($rc: $out)"
[ "$(votes $FD)$(votes $ED)" = "00" ] && ok "no refused vote left a row" || bad "a refused vote left a row"
out="$(as authenticated "$OWNF" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$OWNF', 'food', '$FD', 'approve')" || true)"
echo "$out" | grep -q "42501\|own item" && ok "the refusal carries the insufficient_privilege class (42501 maps to HTTP 403 in PostgREST)" || true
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
[ $rc -eq 0 ] && ok "a vote on a food whose owner is NULL (pseudonymised) is accepted" || bad "NULL-owner vote refused ($out)"
MISSING=00000000-0000-0000-0000-0000000000b2
out="$(as authenticated "$REV" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$REV', 'food', '$MISSING', 'approve')")"; rc=$?
[ $rc -ne 0 ] && echo "$out" | grep -q "the item does not exist" && [ "$(votes $MISSING)" = "0" ] && ok "a vote on an item that does not exist is refused (23503) and stores nothing" || bad "missing-item vote not refused ($rc: $out)"
out="$(as authenticated "$REV" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$REV', 'exercise', '$MISSING', 'approve')")"; rc=$?
[ $rc -ne 0 ] && echo "$out" | grep -q "the item does not exist" && ok "the same for a missing exercise" || bad "missing-exercise vote not refused ($rc: $out)"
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

# Immutable after insert.
V=00000000-0000-0000-0000-0000000000c1; mkfood $V "'$OWNF'"
as authenticated "$REV" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$REV', 'food', '$V', 'approve')" >/dev/null
out="$(as authenticated "$REV" "update community_reviews set vote = 'reject' where reviewer_id = '$REV' and item_id = '$V'")"; rc=$?
[ $rc -ne 0 ] && echo "$out" | grep -qi "permission denied" && ok "a reviewer cannot UPDATE their vote (permission denied)" || bad "a vote UPDATE was not refused ($rc: $out)"
[ "$(val "select vote from community_reviews where reviewer_id='$REV' and item_id='$V'")" = "approve" ] && ok "the vote is unchanged" || bad "the vote changed"
out="$(as anon "$REV" "update community_reviews set vote = 'reject' where item_id = '$V'")"; rc=$?
[ $rc -ne 0 ] && ok "anon cannot UPDATE a vote" || bad "anon UPDATE not refused"
[ "$(val "select has_table_privilege('authenticated','public.community_reviews','UPDATE')::text||has_table_privilege('anon','public.community_reviews','UPDATE')::text")" = "falsefalse" ] && ok "UPDATE privilege is gone for anon and authenticated" || bad "UPDATE privilege still held"
[ "$(val "select count(*) from pg_policies where tablename='community_reviews' and policyname='Users can update own review'")" = "0" ] && ok "the update policy is dropped" || bad "the update policy is still there"
[ "$(val "select string_agg(policyname, ',' order by policyname) from pg_policies where tablename='community_reviews'")" = "$POLS_BEFORE" ] && ok "the insert and read policies are untouched ($POLS_BEFORE)" || bad "another policy changed"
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

# Header: the four tags are present (nothing else enforces them: migration CLAUDE.md).
for tag in 'Intent:' 'Destructive?:' 'Rollback strategy:' 'Linked diagnose-doc:'; do
  grep -q "^-- $tag" "$F" && ok "header tag $tag" || bad "header tag $tag missing"
done
grep -q "^SET LOCAL lock_timeout" "$F" && ok "lock_timeout is set (SET LOCAL)" || bad "no lock_timeout"

# The inline rollback block restores the live state: uncomment it and apply.
RB="$(awk '/^-- Rollback \(inline, run by hand\)/{f=1; next} f' "$F" | sed 's/^-- \{0,1\}//')"
[ -n "$RB" ] && ok "the migration carries a rollback block" || bad "no rollback block"
if [ -n "$RB" ] && printf '%s\n' "$RB" | pg -1 >/dev/null 2>&1; then ok "the rollback block applies"; else bad "the rollback block failed"; fi
[ "$(val "select count(*) from pg_trigger where tgname='trg_refuse_own_community_vote'")" = "0" ] && [ "$(val "select count(*) from pg_proc where proname='refuse_own_community_vote'")" = "0" ] && ok "after the rollback the trigger and function are gone" || bad "rollback left the trigger or function"
out="$(as authenticated "$OWNF" "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('$OWNF', 'food', '$V', 'approve')")"; rc=$?
[ $rc -eq 0 ] && ok "after the rollback an owner can vote on their own food again (old behaviour)" || bad "rollback did not restore own votes ($out)"
as authenticated "$OWNF" "update community_reviews set vote = 'reject' where reviewer_id = '$OWNF' and item_id = '$V'" >/dev/null
[ "$(val "select vote from community_reviews where reviewer_id='$OWNF' and item_id='$V'")" = "reject" ] && ok "after the rollback a reviewer can rewrite their vote again (policy and privilege restored)" || bad "rollback did not restore the update path"

echo "---"
if [ "$FAILS" -eq 0 ]; then echo "ALL PASSED"; exit 0; else echo "$FAILS FAILED"; exit 1; fi
