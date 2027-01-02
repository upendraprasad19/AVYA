#!/usr/bin/env python3
"""Prove on a real database that an account with a row by every link to a user can be deleted the way the app does it (OI-752).

delete-account ends in the sign-in service's admin call, which runs DELETE FROM auth.users under its own role
(supabase_auth_admin). A check that deletes as the database owner proves nothing about it: that is how migration 181
passed. Here made-up users sign in and get a row in every table that hangs on a user, read from the structure itself, so a
new table is in without anybody thinking of it. Two of them are deleted through the sign-in service: one with every column
filled, one with the required ones only, for a trigger may act on either. Then: nothing of theirs is left but the rows the
structure keeps without a name (ON DELETE SET NULL), and another user has lost nothing.

What it does not show: a trigger that acts on one particular value (a status, a number above a limit), for the rows hold
plain made-up values; two rows of one kind that matter to each other; and rows of the sign-in service that a password
sign-in does not make (a second factor, a Google identity). The rows are written with triggers and foreign keys switched
off, so they say nothing about what the app's own triggers make of a write. The function delete-account itself, which
erases files and cancels a subscription before this last step, does not run here.

Usage: delete_account_check.py <sign-in service url> <service key> <database url (superuser)>
Throwaway database only: it refuses any address that is not this machine.
"""
import json
import secrets
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

# A column whose rule refuses the plain guess below: table.column -> SQL. {id} is the id of the row itself. A column that
# points to a person or to another table needs an entry only where a rule asks for a certain one.
VALUES = {
    "user_session_changes.payload": "jsonb_build_object('id', '{id}')",
    "user_open_days.platform": "'android'",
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
    "missed_workout_questions.week_start": "date_trunc('week', current_date)::date",
    "missed_workout_questions.missed_on": "date_trunc('week', current_date)::date",
    "missed_workout_questions.part_of_day": "'evening'",
    "missed_workout_questions.answer": "'no_time'",
    "missed_workout_questions.outcome": "'not_now'",
    "progress_reviews.period_key": "'free_lifetime'",
    "progress_reviews.review": """'{"headline": {}}'""",
}
# A table that may name a user after the account is gone, and why.
MAY_NAME = {}
# A column that says whose row it is and has no link to the user: the delete does not touch it. Why that is meant.
NO_LINK = {"public.account_deletion_log.deleted_user_id": "the record that this account was deleted",
           "public.billing_stop_jobs.user_id": "a renewal of a deleted account that still has to be stopped; the row goes when it is"}


class Checks:
    """Each thing asked, and whether it held. finish() ends the run red when one did not."""

    def __init__(self):
        self.failed = 0

    def __call__(self, good, what):
        print(("ok    " if good else "FAIL  ") + what)
        self.failed += not good

    def finish(self, all_well):
        if self.failed:
            raise SystemExit(f"{self.failed} problem(s)")
        print(all_well)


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
    if any(urllib.parse.urlsplit(address).hostname not in ("127.0.0.1", "localhost") for address in (auth, database)) or "?" in database:
        raise SystemExit("this machine only")
    check = Checks()

    def sql(text):
        done = subprocess.run(["psql", database, "-X", "-q", "-At", "-v", "ON_ERROR_STOP=1", "-f", "-"], input=text, capture_output=True, text=True)
        if done.returncode:
            raise RuntimeError(done.stderr.strip()[-500:])
        return done.stdout.strip()

    # The sign-in service, the file store and the database's own schemas are not ours: a delete there is theirs to do.
    ours = "('auth', 'storage', 'information_schema') AND n.nspname NOT LIKE 'pg\\_%'"
    # Every foreign key of our tables: table, column, the table and column it points to, what a delete there does.
    # All names come quoted from the database; plain() gives the word back that a row's JSON uses. A partitioned table
    # counts once, not again for each of its parts.
    keys = json.loads(sql(f"""SELECT json_agg(json_build_array(quote_ident(n.nspname) || '.' || quote_ident(t.relname), quote_ident(a.attname),
          quote_ident(rn.nspname) || '.' || quote_ident(r.relname), quote_ident(ra.attname), c.confdeltype, cardinality(c.conkey)))
        FROM pg_constraint c JOIN pg_class t ON t.oid = c.conrelid JOIN pg_namespace n ON n.oid = t.relnamespace
        JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = c.conkey[1]
        JOIN pg_class r ON r.oid = c.confrelid JOIN pg_namespace rn ON rn.oid = r.relnamespace
        JOIN pg_attribute ra ON ra.attrelid = c.confrelid AND ra.attnum = c.confkey[1]
        WHERE c.contype = 'f' AND c.conparentid = 0 AND NOT t.relispartition AND n.nspname NOT IN {ours}"""))
    columns = json.loads(sql(f"""SELECT json_object_agg(t, cols) FROM (SELECT quote_ident(n.nspname) || '.' || quote_ident(c.relname) AS t,
          json_agg(json_build_array(quote_ident(a.attname), format_type(a.atttypid, NULL), a.attnotnull AND NOT a.atthasdef AND a.attidentity = '')) AS cols
        FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
        JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped AND a.attgenerated = ''
        WHERE n.nspname NOT IN {ours} AND c.relkind IN ('r', 'p') AND NOT c.relispartition GROUP BY 1) x"""))
    # What tells one row of a table from another.
    primary = json.loads(sql(f"""SELECT json_object_agg(t, cols) FROM (SELECT quote_ident(n.nspname) || '.' || quote_ident(c.relname) AS t,
          json_agg(quote_ident(a.attname)) AS cols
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
    wide = sorted({k[0] for k in keys if k[5] > 1 and k[0] in owned})
    if wide:
        raise SystemExit(f"a link over two columns, which this script does not fill: {wide}")
    keyless = sorted(set(owned) - set(primary))
    if keyless:
        raise SystemExit(f"a table without a primary key: {keyless}. Give it one; this check tells rows apart by it")

    def plain(name):
        return name[1:-1].replace('""', '"') if name.startswith('"') else name

    def quoted(value):
        return "NULL" if value is None else "'" + str(value).replace("'", "''") + "'"

    def this(table, row):
        return " AND ".join(f"{c} = {quoted(row[plain(c)])}" for c in primary[table])

    loose = [f"{t}.{c}" for t, cols in columns.items() for c, _, _ in cols if plain(c).endswith("user_id")
             and not any(k[0] == t and k[1] == c for k in keys) and f"{t}.{c}" not in NO_LINK]
    check(not loose, "each column that names a user is linked to one" + (f": not {sorted(loose)}. Such a row outlives the account; "
          "link it (ON DELETE CASCADE), or enter it in NO_LINK with the reason" if loose else ""))

    # The app's own limits on a write (daily caps, required fields) are not what is asked here.
    off = "SET session_replication_role = replica; "
    lookups = {}

    def lookup(table, column):
        """A value of a table that hangs on nobody (a list of foods, of ranks): of its first row, or of one made up."""
        if (table, column) not in lookups:
            found = sql(f"SELECT {column} FROM {table} LIMIT 1")
            if not found:
                row = {c: value(table, c, kind) for c, kind, needed in columns[table] if needed or (c == "id" and kind == "uuid")}
                found = sql(f"{off}INSERT INTO {table} ({', '.join(row)}) VALUES ({', '.join(row.values())}) RETURNING {column}")
            lookups[(table, column)] = quoted(found)
        return lookups[(table, column)]

    def value(table, column, kind, made=None, new_id=None):
        """What a column gets that is not the link itself."""
        name = f"{table.removeprefix('public.')}.{column}"
        points = next(((k[2], k[3]) for k in keys if k[0] == table and k[1] == column), None)
        if name in VALUES:
            return VALUES[name].replace("{id}", new_id or "")
        if points and points[0] in people:
            return quoted(users["beside"])  # a second link to a person names somebody else
        if points and made and points[0] in made:
            return quoted(parent(made, points[0])[0][plain(points[1])])
        if points:
            return lookup(*points)
        return f"'{new_id or uuid.uuid4()}'" if column == "id" and kind == "uuid" else guess(kind, column)

    def parent(made, table):
        """The user's own row that others hang on: one that goes with the user, where there is one."""
        return next((m for m in made[table] if m[1]), made[table][0])

    def fill(user, everything):
        """One row for every link to the user, parents first: table -> [(row, whether it goes with the user)]."""
        made, left = {}, set(owned)
        while left:
            ready = [t for t in sorted(left) if not any(k[0] == t and k[2] in left and k[2] != t for k in keys)]
            if not ready:
                raise SystemExit(f"these tables point at each other: {sorted(left)}")
            for table in ready:
                left.discard(table)
                rows_of = []
                for link, to, to_column, kind in owned[table]:
                    held, goes = (user, True) if to in people else (lambda m: (m[0][plain(to_column)], m[1]))(parent(made, to))
                    try:
                        rows_of.append((one_row(made, table, link, quoted(held), everything), goes and kind not in "nd"))
                    except (RuntimeError, LookupError, ValueError) as error:
                        raise SystemExit(f"{table} takes no made-up row by {link}. Where a rule refuses a value, give the column one in VALUES (as table.column, without public):\n{type(error).__name__}: {error}")
                made[table] = rows_of
        return made

    optional = {}  # a column that may stay empty -> whether it took a value, for the user who gets them all

    def one_row(made, table, link, held, everything):
        new_id = str(uuid.uuid4())
        row, spare = {link: held}, {}
        for column, kind, needed in columns[table]:
            if column == link:
                continue
            if needed or (column == "id" and kind == "uuid"):
                row[column] = value(table, column, kind, made, new_id)
            elif everything:
                spare[column] = value(table, column, kind, made, new_id)
        # Signing up makes the first rows of a user: those stay as they are.
        text = sql(f"{off}INSERT INTO {table} AS x ({', '.join(row)}) VALUES ({', '.join(row.values())}) ON CONFLICT DO NOTHING RETURNING to_jsonb(x)")
        text = text or sql(f"SELECT to_jsonb(x) FROM {table} x WHERE {link} = {held} LIMIT 1")
        if not text:
            raise ValueError("a rule that one row for all users breaks: the second user got none")
        made_row = json.loads(text)
        if not spare:
            return made_row
        # One column at a time: a value that its own rule refuses leaves that column empty.
        tries = "".join(f"BEGIN UPDATE {table} SET {c} = {v} WHERE {this(table, made_row)}; EXCEPTION WHEN others THEN NULL; END; " for c, v in spare.items())
        full = json.loads(sql(f"{off}DO $do$ BEGIN {tries}END $do$; SELECT to_jsonb(x) FROM {table} x WHERE {this(table, made_row)}"))
        for column in spare:
            optional[f"{table.removeprefix('public.')}.{column}"] = full[plain(column)] is not None
        return full

    def rows(user, made):
        """table.column -> how many rows hang on this user by it; a link to a row that stays is not one."""
        ask = []
        for table, links in owned.items():
            for column, to, to_column, _ in links:
                held, goes = (user, True) if to in people else (lambda m: (m[0][plain(to_column)], m[1]))(parent(made, to))
                if goes:
                    ask.append(f"SELECT {quoted(f'{table}.{column}')} AS k, count(*) AS n FROM {table} WHERE {column} = {quoted(held)}")
        return json.loads(sql("SELECT json_object_agg(k, n) FROM (" + " UNION ALL ".join(ask) + ") x"))

    def named(user):
        """The tables that still name the user anywhere in a row, linked or not."""
        return sql("SELECT string_agg(t, ', ' ORDER BY t) FROM (" + " UNION ALL ".join(
            f"SELECT {quoted(t)} AS t WHERE EXISTS (SELECT 1 FROM {t} x WHERE x::text LIKE '%{user}%')" for t in columns if t not in MAY_NAME) + ") found")

    admin = {"apikey": service, "Authorization": f"Bearer {service}"}
    users = {}
    for name in ("beside", "full", "bare", "stays"):
        person = {"email": f"{name}-{secrets.token_hex(4)}@example.com", "password": secrets.token_hex(16)}
        status, text = request("POST", f"{auth}/admin/users", admin, {**person, "email_confirm": True})
        if status != 200:
            raise SystemExit(f"no user: {status} {text[:200]}")
        users[name] = json.loads(text)["id"]
        # A person who deletes an account is signed in: the sign-in service then holds a session of theirs.
        for pause in (0, 20, 40):
            time.sleep(pause)
            status, _ = request("POST", f"{auth}/token?grant_type=password", {"apikey": service}, person)
            if status != 429:
                break
        if status != 200:
            raise SystemExit(f"the made-up user cannot sign in: {status}")
    made = {"bare": fill(users["bare"], False), "stays": fill(users["stays"], False), "full": fill(users["full"], True)}

    # The other side of the same two triggers: for the user themself they still work.
    def as_user(role, text):
        claims = json.dumps({"sub": users["stays"], "role": role})
        return sql(f"BEGIN; SET LOCAL ROLE {role}; SET LOCAL request.jwt.claims = '{claims}'; {text}; COMMIT;")

    day = sql("SELECT current_date + 1")  # the filled meals stand on today
    for role, slot in (("authenticated", "breakfast"), ("service_role", "dinner")):
        where = f"user_id = '{users['stays']}' AND date = '{day}' AND meal_type = '{slot}'"
        first = as_user(role, f"INSERT INTO public.nutrition_logs (user_id, date, meal_type) VALUES ('{users['stays']}', '{day}', '{slot}') RETURNING rev")
        item = f"INSERT INTO public.nutrition_log_items (log_id, item_index, food_name) SELECT id, 0, 'rice' FROM public.nutrition_logs WHERE {where}"
        second = as_user(role, f"{item}; SELECT rev FROM public.nutrition_logs WHERE {where}")
        check(int(second) == int(first) + 1, f"{role}: a food added to a meal raises the meal's revision ({first} to {second})")
        as_user(role, f"DELETE FROM public.nutrition_logs WHERE {where}")
        marker = sql(f"SELECT rev FROM public.nutrition_slot_tombstones WHERE {where}")
        check(marker != "" and int(marker) > int(second), f"{role}: a meal taken away leaves a mark for the other devices (revision {marker or 'none'})")

    before = {name: rows(users[name], made[name]) for name in made}
    empty = sorted({t for name in made for t, n in before[name].items() if n < 1})
    check(not empty, f"{len(owned)} tables hang on a user, each holds a row of theirs {empty or ''}")
    refused = sorted(c for c, took in optional.items() if not took)
    check(len(refused) <= len(optional) // 10, f"of {len(optional)} columns that may stay empty {len(optional) - len(refused)} hold a value for one of the users; empty: {', '.join(refused) or 'none'}")

    # What was paid is kept without the person, until eight financial years after that of the last payment have ended
    # (c8d15e): a payment on the web on 1 April, and a Google Play plan that renewed from 2023 to 1 April 2026.
    # A record past its time is thrown away at once: move both on by some years before 1 April 2033.
    paid = {}
    for what, fields, values, until in (
        ("a payment on the web", "start_date, end_date, created_at, razorpay_payment_id",
         "'2024-04-01 06:00+00', '2024-05-01 06:00+00', '2024-04-01 06:00+00', 'pay_made_up'", "2033-03-31"),
        ("a Google Play plan that renewed", "start_date, end_date, created_at, store, store_product_id, store_environment, store_expires_at, store_read_at",
         "'2023-05-01', '2026-05-01 03:00+00', '2023-05-01', 'play', 'avya_pro', 'PRODUCTION', '2026-05-01', now()", "2035-03-31"),
    ):
        row = sql(f"{off}INSERT INTO public.subscriptions (user_id, plan, status, {fields}) VALUES ('{users['full']}', 'monthly', 'expired', {values}) RETURNING id")
        paid[what] = (row, until)

    for name, what in (("full", "every column filled"), ("bare", "the required columns only")):
        status, text = request("DELETE", f"{auth}/admin/users/{users[name]}", admin)
        check(status == 200, f"{what}: the sign-in service deletes the account ({status}{' ' + text[:160] if status != 200 else ''})")
        if status != 200:
            continue  # the reason stands in the database's own log
        check(sql(f"SELECT count(*) FROM auth.users WHERE id = '{users[name]}'") == "0", f"{what}: the account is gone")
        after = rows(users[name], made[name])
        check(not any(after.values()), f"{what}: nothing hangs on the user any more {sorted(t for t, n in after.items() if n) or ''}")
        still = named(users[name])
        check(not still, f"{what}: no table names the user anywhere {still}" + (" (if a row is meant to stay with the name, enter the table in MAY_NAME with the reason)" if still else ""))
        wrong = []
        for table, mine in made[name].items():
            for (column, *_), (row, goes) in zip(owned[table], mine):
                kept = sql(f"SELECT count(*) FROM {table} WHERE {this(table, row)}") == "1"
                if kept == goes:
                    wrong.append(f"{table}.{column} {'stayed' if kept else 'went'}")
        check(not wrong, f"{what}: each row went, or stayed without a name, as its link says {wrong or ''}")
    for what, (row, until) in paid.items():
        kept = sql(f"SELECT keep_until FROM public.payment_records_kept WHERE subscription_id = '{row}'")
        check(kept == until, f"{what}: its record stays until {until} ({kept or 'no record'})")
    check(rows(users["stays"], made["stays"]) == before["stays"], "another user has lost nothing")
    # The same from the SQL editor, whose role may read users: the marker's own question answers there.
    try:
        sql(f"SET ROLE postgres; DELETE FROM auth.users WHERE id = '{users['stays']}'")
        check(not named(users["stays"]), "the database owner deletes an account the same way")
    except RuntimeError as error:
        check(False, f"the database owner deletes an account the same way: {error}")

    check.finish("an account with a row by every link to a user can be deleted")


if __name__ == "__main__":
    if len(sys.argv) != 4:
        raise SystemExit(__doc__)
    main(*sys.argv[1:])
