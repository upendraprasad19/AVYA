#!/usr/bin/env python3
"""Prove on a real database that an account with rows in EVERY table can be deleted the way the app does it (OI-752).

delete-account ends in the sign-in service's admin call, which runs DELETE FROM auth.users under its own role
(supabase_auth_admin). A check that deletes as the database owner proves nothing about it: that is how migration 181
passed. Here two made-up users get a row in every table that hangs on a user, read from the structure itself, so a new
table is in without anybody thinking of it. One of them is deleted through the sign-in service. Then: nothing of theirs
is left but the rows the structure keeps without a name (ON DELETE SET NULL), and the other user has lost nothing.

Usage: delete_account_check.py <sign-in service url> <service key> <database url (superuser)>
Throwaway database only: it refuses any address that is not this machine.
"""
import json
import secrets
import subprocess
import sys
import urllib.error
import urllib.request
import uuid

# A column whose rule refuses the plain guess below: table.column -> SQL. {id} is the id of the row itself.
VALUES = {
    "user_session_changes.payload": "jsonb_build_object('id', '{id}')",
    "subscription_events.provider": "'revenuecat'",
    "memory_embeddings.embedding": "array_fill(0, ARRAY[(SELECT atttypmod FROM pg_attribute WHERE attrelid = 'public.memory_embeddings'::regclass AND attname = 'embedding')])::vector",
    "community_reviews.item_type": "'food'",
    "community_reviews.vote": "'approve'",
    "rank_promotions.trigger_type": "'signup'",
    "store_reward_deferrals.store": "'play'",
    "user_proposal_decisions.kind": "'not_now'",
    "user_proposal_decisions.code": "'c' || substr(md5(random()::text), 1, 8)",
    "user_stat_snapshots.source": "'manual'",
    "workout_reminder_sends.kind": "'early'",
    "progress_reviews.period_key": "'free_lifetime'",
    "progress_reviews.review": """'{"headline": {}}'""",
}


def request(method, url, headers, body=None):
    req = urllib.request.Request(url, None if body is None else json.dumps(body).encode(), {"Content-Type": "application/json", **headers}, method=method)
    try:
        with urllib.request.urlopen(req, timeout=60) as answer:
            return answer.status, answer.read().decode()
    except urllib.error.HTTPError as error:
        return error.code, error.read().decode()


def guess(kind, column):
    """A plain value of a column's type."""
    if kind.endswith("[]"):
        return "'{}'"
    if kind == "uuid":
        return "gen_random_uuid()"
    if kind in ("text", "character varying", "citext"):
        return f"'t{uuid.uuid4().hex[:10]}'"
    if kind == "jsonb" or kind == "json":
        return "'{}'"
    if kind == "date":
        return "current_date"
    if kind.startswith("time"):
        return "now()" if "stamp" in kind else "'10:00'"
    if kind == "boolean":
        return "false"
    return "1"


def main(auth, service, database):
    if not auth.startswith(("http://127.0.0.1:", "http://localhost:")) or "@127.0.0.1:" not in database:
        raise SystemExit("this machine only")
    problems = []

    def check(good, what):
        print(("ok    " if good else "FAIL  ") + what)
        if not good:
            problems.append(what)

    def sql(text):
        done = subprocess.run(["psql", database, "-X", "-q", "-At", "-v", "ON_ERROR_STOP=1", "-f", "-"], input=text, capture_output=True, text=True)
        if done.returncode:
            raise RuntimeError(done.stderr.strip()[-500:])
        return done.stdout.strip()

    # Every foreign key of the schema: table, column, the table it points to, what a delete there does.
    keys = json.loads(sql("""SELECT json_agg(json_build_array(c.conrelid::regclass::text, a.attname, n.nspname || '.' || r.relname, c.confdeltype))
        FROM pg_constraint c JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = c.conkey[1]
        JOIN pg_class r ON r.oid = c.confrelid JOIN pg_namespace n ON n.oid = r.relnamespace
        WHERE c.contype = 'f' AND c.connamespace = 'public'::regnamespace"""))
    columns = json.loads(sql("""SELECT json_object_agg(t, cols) FROM (SELECT c.oid::regclass::text AS t, json_agg(json_build_array(a.attname,
          format_type(a.atttypid, NULL), a.attnotnull AND NOT a.atthasdef AND a.attidentity = '')) AS cols
        FROM pg_class c JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped AND a.attgenerated = ''
        WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r' GROUP BY 1) x"""))
    people = ("public.users", "auth.users")
    # table -> the columns by which it hangs on a user, straight or over another table of the user. Whatever a delete does
    # there: a link that does nothing is the one that refuses.
    owned = {}
    while True:
        new = {}
        for table, column, to, kind in keys:
            if table not in owned and table != "users" and (to in people or to.removeprefix("public.") in owned):
                new.setdefault(table, []).append((column, to, kind))
        if not new:
            break
        owned.update(new)
    # users itself hangs on the sign-in service's row
    owned["users"] = [("id", "auth.users", "c")]

    def fill(user):
        """One row for every link to the user, parents first; a key to another owned table points to this user's row there."""
        ids, left = {}, set(owned)
        while left:
            ready = [t for t in sorted(left) if not any(k[0] == t and k[2].removeprefix("public.") in left and k[2] != "public." + t for k in keys)]
            if not ready:
                raise SystemExit(f"these tables point at each other: {sorted(left)}")
            for table in ready:
                left.discard(table)
                for link, to, _ in owned[table]:
                    new_id = str(uuid.uuid4())
                    row = {link: f"'{user if to in people else ids[to.removeprefix('public.')][0]}'"}
                    for column, kind, needed in columns[table]:
                        to = next((k[2] for k in keys if k[0] == table and k[1] == column), None)
                        if column in row:
                            continue
                        if column == "id" and kind == "uuid":
                            row[column] = f"'{new_id}'"
                            ids.setdefault(table, []).append(new_id)
                        elif to and to.removeprefix("public.") in ids:
                            row[column] = f"'{ids[to.removeprefix('public.')][0]}'"
                        elif f"{table}.{column}" in VALUES:
                            row[column] = VALUES[f"{table}.{column}"].replace("{id}", new_id)
                        elif to in people and needed:
                            raise SystemExit(f"{table}.{column}: a second link that must name a user; give the check a third user")
                        elif to and needed:
                            row[column] = f"(SELECT {columns[to.removeprefix('public.')][0][0]} FROM {to} LIMIT 1)"
                        elif needed:
                            row[column] = guess(kind, column)
                    # The app's own limits on a write (daily caps, required fields) are not what is asked here. Signing up
                    # makes the first rows of a user: those stay as they are.
                    try:
                        sql(f"SET session_replication_role = replica; INSERT INTO public.{table} ({', '.join(row)}) VALUES ({', '.join(row.values())}) ON CONFLICT DO NOTHING;")
                    except RuntimeError as error:
                        raise SystemExit(f"{table} takes no made-up row; give the column a value in VALUES:\n{error}")
        return ids

    def rows(user, ids):
        """table.column -> how many rows hang on this user by it."""
        ask = {}
        for table, links in owned.items():
            for column, to, _ in links:
                who = user if to in people else ids[to.removeprefix("public.")][0]
                ask[f"{table}.{column}"] = f"(SELECT count(*) FROM public.{table} WHERE {column} = '{who}')"
        return json.loads(sql("SELECT json_build_object(" + ", ".join(f"'{k}', {v}" for k, v in list(ask.items())[:45]) + ")::jsonb || json_build_object("
                              + ", ".join(f"'{k}', {v}" for k, v in list(ask.items())[45:]) + ")::jsonb"))

    def named(user):
        """The tables that still name the user anywhere in a row, linked or not."""
        return sql("SELECT string_agg(t, ', ' ORDER BY t) FROM (" + " UNION ALL ".join(
            f"SELECT '{t}' AS t WHERE EXISTS (SELECT 1 FROM public.{t} x WHERE x::text LIKE '%{user}%')" for t in columns) + ") found")

    admin = {"apikey": service, "Authorization": f"Bearer {service}"}
    users = {}
    for name in ("leaves", "stays"):
        status, text = request("POST", f"{auth}/admin/users", admin, {"email": f"{name}-{secrets.token_hex(4)}@example.com", "password": secrets.token_hex(16), "email_confirm": True})
        if status != 200:
            raise SystemExit(f"no user: {status} {text[:200]}")
        users[name] = json.loads(text)["id"]
    ids = {name: fill(user) for name, user in users.items()}

    # The other side of the same two triggers: for the user themself they still work.
    def as_user(role, text):
        claims = json.dumps({"sub": users["stays"], "role": role})
        return sql(f"BEGIN; SET LOCAL ROLE {role}; SET LOCAL request.jwt.claims = '{claims}'; {text}; COMMIT;")

    for role, slot in (("authenticated", "breakfast"), ("service_role", "dinner")):
        where = f"user_id = '{users['stays']}' AND date = '2026-01-05' AND meal_type = '{slot}'"
        first = as_user(role, f"INSERT INTO public.nutrition_logs (user_id, date, meal_type) VALUES ('{users['stays']}', '2026-01-05', '{slot}') RETURNING rev")
        item = f"INSERT INTO public.nutrition_log_items (log_id, item_index, food_name) SELECT id, 0, 'rice' FROM public.nutrition_logs WHERE {where}"
        second = as_user(role, f"{item}; SELECT rev FROM public.nutrition_logs WHERE {where}")
        check(int(second) == int(first) + 1, f"{role}: a food added to a meal raises the meal's revision ({first} to {second})")
        as_user(role, f"DELETE FROM public.nutrition_logs WHERE {where}")
        marker = sql(f"SELECT rev FROM public.nutrition_slot_tombstones WHERE {where}")
        check(marker != "" and int(marker) > int(second), f"{role}: a meal taken away leaves a mark for the other devices (revision {marker or 'none'})")

    before = {name: rows(user, ids[name]) for name, user in users.items()}
    empty = sorted(t for t, n in before["leaves"].items() if n < 1)
    check(not empty, f"{len(owned)} tables hang on a user, each holds a row of theirs {empty or ''}")

    status, text = request("DELETE", f"{auth}/admin/users/{users['leaves']}", admin)
    check(status == 200, f"the sign-in service deletes the account ({status} {text[:160] if status != 200 else ''})")
    if status != 200:
        raise SystemExit("the reason stands in the database's own log")
    check(sql(f"SELECT count(*) FROM auth.users WHERE id = '{users['leaves']}'") == "0", "the account is gone")
    after = rows(users["leaves"], ids["leaves"])
    check(not any(after.values()), f"nothing hangs on the user any more {sorted(t for t, n in after.items() if n) or ''}")
    check(not named(users["leaves"]), f"no table names the user anywhere {named(users['leaves'])}")
    wrong = []
    for table, made in ids["leaves"].items():
        for (column, _, kind), row in zip(owned[table], made):
            kept = sql(f"SELECT count(*) FROM public.{table} WHERE id = '{row}'") == "1"
            if kept != (kind == "n"):
                wrong.append(f"{table}.{column} {'stayed' if kept else 'went'}")
    check(not wrong, f"each row went, or stayed without a name, as its link says {wrong or ''}")
    check(rows(users["stays"], ids["stays"]) == before["stays"], "the other user has lost nothing")
    # The same from the SQL editor, whose role may read users: the marker's own question answers there.
    try:
        sql(f"SET ROLE postgres; DELETE FROM auth.users WHERE id = '{users['stays']}'")
        check(not named(users["stays"]), "the database owner deletes the other account the same way")
    except RuntimeError as error:
        check(False, f"the database owner deletes the other account the same way: {error}")

    if problems:
        raise SystemExit(f"{len(problems)} problem(s)")
    print("an account with a row in every table can be deleted")


if __name__ == "__main__":
    if len(sys.argv) != 4:
        raise SystemExit(__doc__)
    main(*sys.argv[1:])
