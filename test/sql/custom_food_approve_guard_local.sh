#!/usr/bin/env bash
# Local rehearsal of the community-approval guard (programme step 4c, OI-588) in a
# throwaway supabase/postgres container. Never touches prod.
#
# Fixture: the live tables' shape for the columns that matter (community_reviews with
# its UNIQUE (reviewer_id, item_type, item_id); user_custom_foods; user_custom_exercises),
# the PRE-state function auto_approve_community_item() and the trigger
# trg_auto_approve_community exactly as read live on 2026-12-05 (SECURITY DEFINER,
# search_path public, ACL {postgres=X/postgres,service_role=X/postgres}). Then the
# migration file is applied VERBATIM (one transaction, as apply_migration does) and each case runs.
#
# Usage: bash test/sql/custom_food_approve_guard_local.sh   (exit 0 = every case passed)
#   F=<path> overrides the file under test (the mutation proof points it at a mutated
#   copy: one WHERE term dropped at a time). The default is the applied migration file
#   (repointed in the apply commit, which also deleted the draft).
set -u -o pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
F="${F:-$HERE/../../supabase/migrations/201_custom_food_approve_guard_security_definer.sql}"
C="cfag-pgtest-$$"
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

docker rm -f "$C" >/dev/null 2>&1 || true
docker run -d --name "$C" -e POSTGRES_PASSWORD=pw "$IMG" >/dev/null || { echo "could not start the container"; exit 2; }
for i in $(seq 1 60); do
  docker exec "$C" pg_isready -U postgres >/dev/null 2>&1 && break
  sleep 1
done
# The supabase image restarts postgres once during its init: pg_isready can answer
# BEFORE that restart (one run in four failed with "relation community_reviews does not
# exist"). Wait out the restart, then require a real query to succeed.
sleep 3
for i in $(seq 1 30); do
  docker exec "$C" psql -U postgres -X -q -t -A -c 'select 1' >/dev/null 2>&1 && break
  sleep 1
done
sleep 1

pg <<'SQL'
CREATE TABLE public.user_custom_foods (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL DEFAULT 'f',
  calories_per_100g numeric,
  protein_per_100g numeric,
  carbs_per_100g numeric,
  fat_per_100g numeric,
  weight_unit text CHECK (weight_unit IS NULL OR weight_unit IN ('g', 'ml')),
  submitted_to_db boolean DEFAULT false,
  approved boolean DEFAULT false
);
CREATE TABLE public.user_custom_exercises (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  approved_for_library boolean DEFAULT false
);
CREATE TABLE public.community_reviews (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  reviewer_id uuid,  -- live: nullable, FK users(id) ON DELETE SET NULL (read 2026-12-05); UNIQUE treats NULLs as distinct
  item_type text NOT NULL,
  item_id uuid NOT NULL,
  vote text NOT NULL CHECK (vote IN ('approve', 'reject')),
  UNIQUE (reviewer_id, item_type, item_id)
);
-- The live redundant-update trigger (built-in whole-row comparison).
CREATE TRIGGER trg_suppress_redundant_updates BEFORE UPDATE ON public.user_custom_foods
  FOR EACH ROW EXECUTE FUNCTION suppress_redundant_updates_trigger();

-- PRE-state: the live function text, owner, ACL and trigger (read 2026-12-05).
CREATE OR REPLACE FUNCTION public.auto_approve_community_item()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  approve_count int;
  v_item_type text;
  v_item_id uuid;
BEGIN
  v_item_type := NEW.item_type;
  v_item_id := NEW.item_id;

  IF NEW.vote = 'approve' THEN
    SELECT count(*) INTO approve_count
    FROM community_reviews
    WHERE item_type = v_item_type AND item_id = v_item_id AND vote = 'approve';

    IF approve_count >= 10 THEN
      IF v_item_type = 'food' THEN
        UPDATE user_custom_foods SET approved = true WHERE id = v_item_id AND approved = false;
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

-- n distinct reviewers vote 'approve', one INSERT each (the trigger fires per vote).
CREATE FUNCTION public.cast_votes(p_type text, p_id uuid, n int) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  FOR i IN 1..n LOOP
    INSERT INTO community_reviews (reviewer_id, item_type, item_id, vote)
    VALUES (gen_random_uuid(), p_type, p_id, 'approve');
  END LOOP;
END $f$;
SQL

# PRE-state measurements.
ACL_BEFORE="$(val "select proacl::text from pg_proc where proname='auto_approve_community_item'")"
TRG_BEFORE="$(val "select pg_get_triggerdef(oid) from pg_trigger where tgname='trg_auto_approve_community'")"
OWNER_BEFORE="$(val "select proowner::regrole::text from pg_proc where proname='auto_approve_community_item'")"

# The defect, shown on the PRE-state function: a withdrawn food is approved by the 10th vote.
pg -c "insert into user_custom_foods (id, submitted_to_db, calories_per_100g, protein_per_100g, carbs_per_100g, fat_per_100g) values ('00000000-0000-0000-0000-0000000000a1', false, 100, 5, 20, 3)" >/dev/null
pg -c "select cast_votes('food', '00000000-0000-0000-0000-0000000000a1', 10)" >/dev/null
[ "$(val "select approved from user_custom_foods where id='00000000-0000-0000-0000-0000000000a1'")" = "t" ] \
  && ok "PRE: the old function approves a WITHDRAWN food at the 10th vote (the defect)" \
  || bad "PRE: the defect did not reproduce on the old function"
pg -c "delete from community_reviews; delete from user_custom_foods;" >/dev/null

# Apply the migration file verbatim, as one transaction.
if pg -1 < "$F" >/dev/null 2>&1; then ok "the migration applies cleanly"; else bad "the migration failed to apply"; fi

# Function shape: SECURITY DEFINER, search_path, owner, ACL, trigger binding unchanged.
[ "$(val "select prosecdef from pg_proc where proname='auto_approve_community_item'")" = "t" ] && ok "still SECURITY DEFINER" || bad "SECURITY DEFINER lost"
[ "$(val "select proconfig::text from pg_proc where proname='auto_approve_community_item'")" = "{search_path=public}" ] && ok "search_path=public kept" || bad "search_path lost"
[ "$(val "select proacl::text from pg_proc where proname='auto_approve_community_item'")" = "$ACL_BEFORE" ] && ok "ACL unchanged ($ACL_BEFORE)" || bad "ACL changed"
[ "$ACL_BEFORE" = "{postgres=X/postgres,service_role=X/postgres}" ] && ok "the fixture ACL is the LIVE literal (read 2026-12-05)" || bad "the fixture ACL drifted from the live literal"
[ "$(val "select proowner::regrole::text from pg_proc where proname='auto_approve_community_item'")" = "$OWNER_BEFORE" ] && ok "owner unchanged" || bad "owner changed"
[ "$(val "select has_function_privilege('anon', 'public.auto_approve_community_item()', 'execute')")" = "f" ] && ok "anon cannot execute" || bad "anon can execute"
[ "$(val "select has_function_privilege('authenticated', 'public.auto_approve_community_item()', 'execute')")" = "f" ] && ok "authenticated cannot execute" || bad "authenticated can execute"
[ "$(val "select pg_get_triggerdef(oid) from pg_trigger where tgname='trg_auto_approve_community'")" = "$TRG_BEFORE" ] && ok "trigger binding unchanged" || bad "trigger binding changed"

mkfood() { # id submitted cal prot carbs fat unit approved
  pg -c "insert into user_custom_foods (id, submitted_to_db, calories_per_100g, protein_per_100g, carbs_per_100g, fat_per_100g, weight_unit, approved) values ('$1', $2, $3, $4, $5, $6, $7, $8)" >/dev/null
}
appr() { val "select approved from user_custom_foods where id='$1'"; }
G1=00000000-0000-0000-0000-0000000000b1

# A submitted, fully known food: not at 9, yes at the 10th.
mkfood $G1 true 100 5 20 3 NULL false
pg -c "select cast_votes('food', '$G1', 9)" >/dev/null
[ "$(appr $G1)" = "f" ] && ok "9 approve votes do not approve" || bad "approved at 9"
pg -c "select cast_votes('food', '$G1', 1)" >/dev/null
[ "$(appr $G1)" = "t" ] && ok "the 10th approve vote approves a submitted, known g food" || bad "not approved at 10"

# Each guard term, one at a time (a food that fails ONLY that term).
i=2
check_no() { # label id
  pg -c "select cast_votes('food', '$2', 10)" >/dev/null
  [ "$(appr $2)" = "f" ] && ok "10 votes do NOT approve $1" || bad "approved despite: $1"
}
W=00000000-0000-0000-0000-0000000000c1; mkfood $W false 100 5 20 3 NULL false; check_no "a withdrawn food (submitted_to_db false)" $W
N1=00000000-0000-0000-0000-0000000000c2; mkfood $N1 true NULL 5 20 3 NULL false; check_no "a null calories food" $N1
N2=00000000-0000-0000-0000-0000000000c3; mkfood $N2 true 100 NULL 20 3 NULL false; check_no "a null protein food" $N2
N3=00000000-0000-0000-0000-0000000000c4; mkfood $N3 true 100 5 NULL 3 NULL false; check_no "a null carbs food" $N3
N4=00000000-0000-0000-0000-0000000000c5; mkfood $N4 true 100 5 20 NULL NULL false; check_no "a null fat food" $N4
NS=00000000-0000-0000-0000-0000000000c7; mkfood $NS NULL 100 5 20 3 NULL false; check_no "a food with a NULL submitted_to_db" $NS

# A 'g' unit, a NULL unit and an ml unit all approve (programme step 6e: an ml food is shareable; the migration is the twin of the client's customFoodShareable, not of promote-community-item isPromotableFood); a NULL approved is matched (IS NOT TRUE).
ML=00000000-0000-0000-0000-0000000000c6; mkfood $ML true 100 5 20 3 "'ml'" false
pg -c "select cast_votes('food', '$ML', 10)" >/dev/null
[ "$(appr $ML)" = "t" ] && ok "an ml food is approved" || bad "an ml food was not approved"
GU=00000000-0000-0000-0000-0000000000d1; mkfood $GU true 100 5 20 3 "'g'" false
pg -c "select cast_votes('food', '$GU', 10)" >/dev/null
[ "$(appr $GU)" = "t" ] && ok "an explicit g food is approved" || bad "a g food was not approved"
NA=00000000-0000-0000-0000-0000000000d2; mkfood $NA true 100 5 20 3 NULL NULL
pg -c "select cast_votes('food', '$NA', 10)" >/dev/null
[ "$(appr $NA)" = "t" ] && ok "a NULL approved food is approved (IS NOT TRUE)" || bad "a NULL approved food was missed"
# A KNOWN zero is known (B-pass seat 3, P2): water, oil, a zero-carb food. A guard written as `> 0` instead of
# `IS NOT NULL` passed every earlier case because each fixture food had positive values.
ZV=00000000-0000-0000-0000-0000000000d3; mkfood $ZV true 0 0 0 0 NULL false
pg -c "select cast_votes('food', '$ZV', 10)" >/dev/null
[ "$(appr $ZV)" = "t" ] && ok "a food whose four values are a known 0 is approved (0 is known, only NULL is unknown)" || bad "a known-zero food was not approved"
ZF=00000000-0000-0000-0000-0000000000d4; mkfood $ZF true 100 5 20 0 NULL false
pg -c "select cast_votes('food', '$ZF', 10)" >/dev/null
[ "$(appr $ZF)" = "t" ] && ok "a food with a known 0 fat is approved" || bad "a known-0-fat food was not approved"
# Dropping `approved IS NOT TRUE` altogether is a no-op here (re-setting true is suppressed by the redundant-update
# trigger), so no case can see it: only the whole-text pin test (custom_food_approve_guard_migration_pin_test.dart) does.

# Re-share: a withdrawn food already holding 10 votes is approved by the NEXT approve vote.
RS=00000000-0000-0000-0000-0000000000e1
mkfood $RS true 100 5 20 3 NULL false
pg -c "update user_custom_foods set submitted_to_db = false where id='$RS'" >/dev/null
pg -c "select cast_votes('food', '$RS', 10)" >/dev/null
[ "$(appr $RS)" = "f" ] && ok "10 votes on a withdrawn food: still not approved" || bad "re-share setup approved early"
pg -c "update user_custom_foods set submitted_to_db = true where id='$RS'" >/dev/null
[ "$(appr $RS)" = "f" ] && ok "re-sharing alone approves nothing (no vote, no trigger)" || bad "approved without a vote"
pg -c "select cast_votes('food', '$RS', 1)" >/dev/null
[ "$(appr $RS)" = "t" ] && ok "the NEXT approve vote of a new reviewer approves the re-shared food" || bad "re-shared food not approved by the next vote"

# SCOPING (B-pass seat 2): the votes of ONE item approve that item and nothing else. A valid unapproved
# bystander food and a second exercise exist while the votes land.
SA=00000000-0000-0000-0000-0000000000a1; SB=00000000-0000-0000-0000-0000000000a2
mkfood $SA true 100 5 20 3 NULL false; mkfood $SB true 100 5 20 3 NULL false
pg -c "select cast_votes('food', '$SA', 10)" >/dev/null
[ "$(appr $SA)" = "t" ] && [ "$(appr $SB)" = "f" ] && ok "10 votes approve THAT food only (a valid bystander food stays unapproved)" || bad "the food UPDATE is not scoped to the item (SA=$(appr $SA) SB=$(appr $SB))"
E1=00000000-0000-0000-0000-0000000000b1; E2=00000000-0000-0000-0000-0000000000b2
pg -c "insert into user_custom_exercises (id) values ('$E1'), ('$E2')" >/dev/null
pg -c "select cast_votes('exercise', '$E1', 10)" >/dev/null
[ "$(val "select approved_for_library from user_custom_exercises where id='$E1'")" = "t" ] && [ "$(val "select approved_for_library from user_custom_exercises where id='$E2'")" = "f" ] && ok "10 votes approve THAT exercise only" || bad "the exercise UPDATE is not scoped to the item"

# Only APPROVE votes count: 9 rejects and 1 approve are 10 rows but ONE approve.
RC=00000000-0000-0000-0000-0000000000a3; mkfood $RC true 100 5 20 3 NULL false
for k in $(seq 1 9); do pg -c "insert into community_reviews (reviewer_id, item_type, item_id, vote) values (gen_random_uuid(), 'food', '$RC', 'reject')" >/dev/null; done
pg -c "select cast_votes('food', '$RC', 1)" >/dev/null
[ "$(appr $RC)" = "f" ] && ok "9 rejects + 1 approve do not approve (only approve rows are counted)" || bad "reject rows were counted"

# A REJECT vote never triggers an approval, even on a re-shared food that already holds 10 approve rows.
RR=00000000-0000-0000-0000-0000000000a4; mkfood $RR false 100 5 20 3 NULL false
pg -c "select cast_votes('food', '$RR', 10)" >/dev/null
pg -c "update user_custom_foods set submitted_to_db = true where id='$RR'" >/dev/null
pg -c "insert into community_reviews (reviewer_id, item_type, item_id, vote) values (gen_random_uuid(), 'food', '$RR', 'reject')" >/dev/null
[ "$(appr $RR)" = "f" ] && ok "a reject vote on a re-shared food with 10 approve rows approves nothing" || bad "a reject vote approved a food"

# The exercise branch is unchanged.
EX=00000000-0000-0000-0000-0000000000f1
pg -c "insert into user_custom_exercises (id) values ('$EX')" >/dev/null
pg -c "select cast_votes('exercise', '$EX', 10)" >/dev/null
[ "$(val "select approved_for_library from user_custom_exercises where id='$EX'")" = "t" ] && ok "the exercise branch still approves at 10" || bad "the exercise branch broke"

# A reject vote never approves; the same reviewer cannot vote twice (the UNIQUE the plan relies on).
RJ=00000000-0000-0000-0000-0000000000f2; mkfood $RJ true 100 5 20 3 NULL false
for k in $(seq 1 10); do pg -c "insert into community_reviews (reviewer_id, item_type, item_id, vote) values (gen_random_uuid(), 'food', '$RJ', 'reject')" >/dev/null; done
[ "$(appr $RJ)" = "f" ] && ok "10 reject votes approve nothing" || bad "rejects approved a food"
pg -c "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('11111111-1111-1111-1111-111111111111', 'food', '$RJ', 'approve')" >/dev/null
if pg -c "insert into community_reviews (reviewer_id, item_type, item_id, vote) values ('11111111-1111-1111-1111-111111111111', 'food', '$RJ', 'approve')" >/dev/null 2>&1; then bad "the same reviewer voted twice"; else ok "the same reviewer cannot vote twice (UNIQUE)"; fi

# A deleted account keeps its vote with a NULL reviewer (live FK ON DELETE SET NULL), and UNIQUE treats NULLs as
# distinct: ten such approve rows still approve a valid food. Unchanged by the migration (B-pass seat 3, P2); pinned so
# a later "count only non-null reviewers" change is a decision, not an accident.
NR=00000000-0000-0000-0000-0000000000f3; mkfood $NR true 100 5 20 3 NULL false
for k in $(seq 1 10); do pg -c "insert into community_reviews (reviewer_id, item_type, item_id, vote) values (NULL, 'food', '$NR', 'approve')" >/dev/null; done
[ "$(appr $NR)" = "t" ] && ok "ten approve rows whose reviewer account was deleted (NULL) still approve a valid food" || bad "NULL-reviewer approve rows were not counted"

# Header: the four tags are present (nothing else enforces them: migration CLAUDE.md).
for tag in 'Intent:' 'Destructive?:' 'Rollback strategy:' 'Linked diagnose-doc:'; do
  grep -q "^-- $tag" "$F" && ok "header tag $tag" || bad "header tag $tag missing"
done

# The inline rollback block restores the pre-state text exactly: uncomment it and apply.
RB="$(awk '/^-- Rollback \(inline, run by hand\)/{f=1; next} f' "$F" | sed 's/^-- \{0,1\}//')"
[ -n "$RB" ] && ok "the migration carries a rollback block" || bad "no rollback block"
if [ -n "$RB" ] && printf '%s\n' "$RB" | pg -1 >/dev/null 2>&1; then ok "the rollback block applies"; else bad "the rollback block failed"; fi
WD=00000000-0000-0000-0000-0000000000a9; mkfood $WD false 100 5 20 3 NULL false
pg -c "select cast_votes('food', '$WD', 10)" >/dev/null
[ "$(appr $WD)" = "t" ] && ok "after the rollback the old behaviour is back (a withdrawn food is approved)" || bad "the rollback did not restore the old function"
[ "$(val "select proacl::text from pg_proc where proname='auto_approve_community_item'")" = "$ACL_BEFORE" ] && ok "the rollback keeps the ACL" || bad "the rollback changed the ACL"

echo "---"
if [ "$FAILS" -eq 0 ]; then echo "ALL PASSED"; exit 0; else echo "$FAILS FAILED"; exit 1; fi
