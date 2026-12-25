#!/usr/bin/env python3
"""Prove on a real database that an account with a row by every link to a user can be deleted the way the app does it (OI-752).

delete-account ends in the sign-in service's admin call, which runs DELETE FROM auth.users under its own role
(supabase_auth_admin). A check that deletes as the database owner proves nothing about it: that is how migration 181
passed. Here two made-up users sign in and get a row in every table that hangs on a user, read from the structure itself,
so a new table is in without anybody thinking of it. One of them is deleted through the sign-in service. Then: nothing of
theirs is left but the rows the structure keeps without a name (ON DELETE SET NULL), and the other user has lost nothing.

What it does not show: a trigger that acts on one particular value (a status, a number above a limit), because the rows
hold plain made-up values, and rows of the sign-in service that a password sign-in does not make (a second factor).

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
# A table that may name a user after the account is gone, and why.
MAY_NAME = {}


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

    # The sign-in service, the file store and the database's own schemas are not ours: a delete there is theirs to do.
    ours = "('auth', 'storage', 'information_schema') AND n.nspname NOT LIKE 'pg\\_%'"
    # Every foreign key of our tables: table, column, the table and column it points to, what a delete there does.
    keys = json.loads(sql(f"""SELECT json_agg(json_build_array(n.nspname || '.' || t.relname, a.attname, rn.nspname || '.' || r.relname, ra.attname,
          c.confdeltype, cardinality(c.conkey)))
        FROM pg_constraint c JOIN pg_class t ON t.oid = c.conrelid JOIN pg_namespace n ON n.oid = t.relnamespace
        JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = c.conkey[1]
        JOIN pg_class r ON r.oid = c.confrelid JOIN pg_namespace rn ON rn.oid = r.relnamespace
        JOIN pg_attribute ra ON ra.attrelid = c.confrelid AND ra.attnum = c.confkey[1]
        WHERE c.contype = 'f' AND n.nspname NOT IN {ours}"""))
    wide = sorted({k[0] for k in keys if k[5] > 1})
    if wide:
        raise SystemExit(f"a link over two columns, which this script does not fill: {wide}")
    columns = json.loads(sql(f"""SELECT json_object_agg(t, cols) FROM (SELECT n.nspname || '.' || c.relname AS t, json_agg(json_build_array(a.attname,
          format_type(a.atttypid, NULL), a.attnotnull AND NOT a.atthasdef AND a.attidentity = '')) AS cols
        FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
        JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped AND a.attgenerated = ''
        WHERE n.nspname NOT IN {ours} AND c.relkind = 'r' GROUP BY 1) x"""))
    # What tells one row of a table from another.
    primary = json.loads(sql(f"""SELECT json_object_agg(t, cols) FROM (SELECT n.nspname || '.' || c.relname AS t, json_agg(a.attname) AS cols
        FROM pg_index i JOIN pg_class c ON c.oid = i.indrelid JOIN pg_namespace n ON n.oid = c.relnamespace
        JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum = ANY(i.indkey)
        WHERE i.indisprimary AND n.nspname NOT IN {ours} GROUP BY 1) x"""))
    people = ("public.users", "auth.users")
    # table -> the columns by which it hangs on a user, straight or over another table of the user. Whatever a delete does
    # there: a link that does nothing is the one that refuses.
    owned = {}
    while True:
        new = {}
        for table, column, to, to_column, kind, _ in keys:
            if table not in owned and table != "public.users" and (to in people or to in owned):
                new.setdefault(table, []).append((column, to, to_column, kind))
        if not new:
            break
        owned.update(new)
    # users itself hangs on the sign-in service's row
    owned["public.users"] = [("id", "auth.users", "id", "c")]

    def quoted(value):
        return "NULL" if value is None else "'" + str(value).replace("'", "''") + "'"

    def whom(user, made, to, to_column):
        """The value a link holds: the user, or the user's own row in the table it points to."""
        return quoted(user if to in people else made[to][0][to_column])

    optional = {}  # a column that may stay empty -> whether it took a value

    def fill(user):
        """One row for every link to the user, parents first; a key to another owned table points to this user's row there."""
        made, left = {}, set(owned)
        while left:
            ready = [t for t in sorted(left) if not any(k[0] == t and k[2] in left and k[2] != t for k in keys)]
            if not ready:
                raise SystemExit(f"these tables point at each other: {sorted(left)}")
            for table in ready:
                left.discard(table)
                for link, to, to_column, _ in owned[table]:
                    try:
                        made.setdefault(table, []).append(one_row(user, made, table, link, to, to_column))
                    except (RuntimeError, LookupError, ValueError) as error:
                        raise SystemExit(f"{table} takes no made-up row by {link}. Give the column a value in VALUES (as table.column, without public):\n{type(error).__name__}: {error}")
        return made

    def one_row(user, made, table, link, to, to_column):
        name, new_id = table.removeprefix("public."), str(uuid.uuid4())
        row, spare = {link: whom(user, made, to, to_column)}, {}
        for column, kind, needed in columns[table]:
            points = next(((k[2], k[3]) for k in keys if k[0] == table and k[1] == column), None)
            if column in row:
                continue
            if column == "id" and kind == "uuid":
                row[column] = f"'{new_id}'"
            elif points and points[0] in people:
                if needed:
                    row[column] = quoted(user)  # a second link that must name somebody: the same person
            elif points and points[0] in made:
                row[column] = whom(user, made, *points)
            elif f"{name}.{column}" in VALUES:
                row[column] = VALUES[f"{name}.{column}"].replace("{id}", new_id)
            elif points:
                if needed:
                    row[column] = f"(SELECT {points[1]} FROM {points[0]} LIMIT 1)"
            elif needed:
                row[column] = guess(kind, column)
            else:
                spare[column] = guess(kind, column)
        # The app's own limits on a write (daily caps, required fields) are not what is asked here. Signing up makes the
        # first rows of a user: those stay as they are.
        off = "SET session_replication_role = replica; "
        text = sql(f"{off}INSERT INTO {table} AS x ({', '.join(row)}) VALUES ({', '.join(row.values())}) ON CONFLICT DO NOTHING RETURNING to_jsonb(x)")
        text = text or sql(f"SELECT to_jsonb(x) FROM {table} x WHERE {link} = {row[link]} LIMIT 1")
        if not text:
            raise ValueError("a rule that one row for all users breaks: the second user got none")
        this = " AND ".join(f"{c} = {quoted(json.loads(text)[c])}" for c in primary[table])
        # The columns that may stay empty: each gets a value too, for a trigger may ask for it; one that its own rule
        # refuses stays empty.
        tries = "".join(f"BEGIN UPDATE {table} SET {c} = {v} WHERE {this}; EXCEPTION WHEN others THEN NULL; END; " for c, v in spare.items())
        full = json.loads(sql(f"{off}DO $do$ BEGIN {tries}END $do$; SELECT to_jsonb(x) FROM {table} x WHERE {this}"))
        for column in spare:
            optional[f"{name}.{column}"] = full[column] is not None
        return full

    def rows(user, made):
        """table.column -> how many rows hang on this user by it."""
        ask = [f"SELECT '{table}.{column}' AS k, count(*) AS n FROM {table} WHERE {column} = {whom(user, made, to, to_column)}"
               for table, links in owned.items() for column, to, to_column, _ in links]
        return json.loads(sql("SELECT json_object_agg(k, n) FROM (" + " UNION ALL ".join(ask) + ") x"))

    def named(user):
        """The tables that still name the user anywhere in a row, linked or not."""
        return sql("SELECT string_agg(t, ', ' ORDER BY t) FROM (" + " UNION ALL ".join(
            f"SELECT '{t}' AS t WHERE EXISTS (SELECT 1 FROM {t} x WHERE x::text LIKE '%{user}%')" for t in columns if t not in MAY_NAME) + ") found")

    admin = {"apikey": service, "Authorization": f"Bearer {service}"}
    users = {}
    for name in ("leaves", "stays"):
        person = {"email": f"{name}-{secrets.token_hex(4)}@example.com", "password": secrets.token_hex(16)}
        status, text = request("POST", f"{auth}/admin/users", admin, {**person, "email_confirm": True})
        if status != 200:
            raise SystemExit(f"no user: {status} {text[:200]}")
        users[name] = json.loads(text)["id"]
        # A person who deletes an account is signed in: the sign-in service then holds a session of theirs.
        status, _ = request("POST", f"{auth}/token?grant_type=password", {"apikey": service}, person)
        if status != 200:
            raise SystemExit(f"the made-up user cannot sign in: {status}")
    made = {name: fill(user) for name, user in users.items()}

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

    before = {name: rows(user, made[name]) for name, user in users.items()}
    empty = sorted(t for t, n in before["leaves"].items() if n < 1)
    check(not empty, f"{len(owned)} tables hang on a user, each holds a row of theirs {empty or ''}")
    refused = sorted(c for c, took in optional.items() if not took)
    print(f"      of {len(optional)} columns that may stay empty {len(optional) - len(refused)} hold a value; empty: {', '.join(refused) or 'none'}")

    status, text = request("DELETE", f"{auth}/admin/users/{users['leaves']}", admin)
    check(status == 200, f"the sign-in service deletes the account ({status} {text[:160] if status != 200 else ''})")
    if status != 200:
        raise SystemExit("the reason stands in the database's own log")
    check(sql(f"SELECT count(*) FROM auth.users WHERE id = '{users['leaves']}'") == "0", "the account is gone")
    after = rows(users["leaves"], made["leaves"])
    check(not any(after.values()), f"nothing hangs on the user any more {sorted(t for t, n in after.items() if n) or ''}")
    still = named(users["leaves"])
    check(not still, f"no table names the user anywhere {still}" + (" (if a row is meant to stay with the name, enter the table in MAY_NAME with the reason)" if still else ""))
    wrong = []
    for table, mine in made["leaves"].items():
        for (column, _, _, kind), row in zip(owned[table], mine):
            this = " AND ".join(f"{c} = {quoted(row[c])}" for c in primary[table])
            kept = sql(f"SELECT count(*) FROM {table} WHERE {this}") == "1"
            if kept != (kind == "n"):
                wrong.append(f"{table}.{column} {'stayed' if kept else 'went'}")
    check(not wrong, f"each row went, or stayed without a name, as its link says {wrong or ''}")
    check(rows(users["stays"], made["stays"]) == before["stays"], "the other user has lost nothing")
    # The same from the SQL editor, whose role may read users: the marker's own question answers there.
    try:
        sql(f"SET ROLE postgres; DELETE FROM auth.users WHERE id = '{users['stays']}'")
        check(not named(users["stays"]), "the database owner deletes the other account the same way")
    except RuntimeError as error:
        check(False, f"the database owner deletes the other account the same way: {error}")

    if problems:
        raise SystemExit(f"{len(problems)} problem(s)")
    print("an account with a row by every link to a user can be deleted")


if __name__ == "__main__":
    if len(sys.argv) != 4:
        raise SystemExit(__doc__)
    main(*sys.argv[1:])
