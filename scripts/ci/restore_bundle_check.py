#!/usr/bin/env python3
"""Prove on a real database that the reload in one statement returns what the 31 reads return (scale phase 4a-1).

restore-user-snapshot is asked twice for the same made-up users (restore_bundle_seed.sql): once with the database
function public.restore_bundle() in place, once without it, when the function falls back to its own reads. Both answers
must hold the same rows, columns, order and values. Then: too much data, a user without rows, who may call it, and a
database that does not answer in time.

Usage: restore_bundle_check.py <api url> <anon key> <service key> <database url (superuser)>
Throwaway database only: it refuses any address that is not this machine.
"""
import datetime
import decimal
import json
import pathlib
import secrets
import subprocess
import sys
import time
import urllib.error
import urllib.request

A, B, C, D, E = (f"{x * 8}-0000-4000-8000-{x.rjust(12, '0')}" for x in "abcde")
# The reads give these no full order; everything else must come in the same order.
NO_ORDER = {"workout_templates", "user_saved_meals", "template_exercises", "nutrition_log_items"}


def request(url, body, headers, timeout=60):
    """(status, headers, text). Never raises for a status."""
    data = json.dumps(body).encode()
    req = urllib.request.Request(url, data, {"Content-Type": "application/json", **headers}, method="POST")
    try:
        with urllib.request.urlopen(req, timeout=timeout) as answer:
            return answer.status, answer.headers, answer.read().decode()
    except urllib.error.HTTPError as error:
        return error.code, error.headers, error.read().decode()


def same_form(value, key=None):
    """Lists without a full order are put in the order of their ids."""
    if isinstance(value, dict):
        return {k: same_form(v, k) for k, v in value.items()}
    if isinstance(value, list):
        items = [same_form(v) for v in value]
        return sorted(items, key=lambda row: row["id"]) if key in NO_ORDER else items
    return value


def differences(one, two, where=""):
    numbers = all(isinstance(v, (int, decimal.Decimal)) and not isinstance(v, bool) for v in (one, two))
    if type(one) is not type(two) and not numbers:
        return [f"{where}: {str(one)[:80]!r} against {str(two)[:80]!r}"]
    if isinstance(one, dict):
        found = [f"{where}.{k}: only in the {'one statement' if k in one else 'reads'}" for k in sorted(set(one) ^ set(two))]
        return found + [d for k in one if k in two for d in differences(one[k], two[k], f"{where}.{k}")]
    if isinstance(one, list):
        if len(one) != len(two):
            return [f"{where}: {len(one)} rows against {len(two)}"]
        return [d for n, (x, y) in enumerate(zip(one, two)) for d in differences(x, y, f"{where}[{n}]")]
    return [] if one == two else [f"{where}: {str(one)[:80]!r} against {str(two)[:80]!r}"]


def empty_columns(tables):
    """Columns that hold null in every row prove nothing, so the made-up rows must fill them."""
    found = []

    def look(rows, name):
        rows = [r for r in rows if r is not None]
        if not rows:
            found.append(f"{name}: no rows")
            return
        for column in rows[0]:
            values = [r[column] for r in rows]
            if all(v is None for v in values):
                found.append(f"{name}.{column}: always null")
            elif column in ("template_exercises", "nutrition_log_items"):
                look([x for v in values for x in v], f"{name}.{column}")
            elif column == "template":
                look(values, f"{name}.template")

    for name, value in tables.items():
        if name != "workout_plan":
            look(value if isinstance(value, list) else [value], name)
    return found


def main(api, anon, service, database):
    if not api.startswith(("http://127.0.0.1:", "http://localhost:")) or "@127.0.0.1:" not in database:
        raise SystemExit("this machine only")
    problems = []

    def check(good, what):
        print(("ok    " if good else "FAIL  ") + what)
        if not good:
            problems.append(what)

    def sql(*args):
        done = subprocess.run(["psql", database, "-X", "-q", "-At", "-v", "ON_ERROR_STOP=1", *args], capture_output=True, text=True)
        if done.returncode:
            raise SystemExit(f"psql: {done.stderr[-600:]}")
        return done.stdout.strip()

    admin = {"apikey": service, "Authorization": f"Bearer {service}"}
    tokens = {}
    for user in (A, B, C, D, E):
        login = {"email": f"{user[0]}@example.com", "password": secrets.token_hex(16)}
        status, _, text = request(f"{api}/auth/v1/admin/users", {"id": user, "email_confirm": True, **login}, admin)
        if status != 200:
            raise SystemExit(f"user {user[0]}: {status} {text[:200]}")
        status, _, text = request(f"{api}/auth/v1/token?grant_type=password", login, {"apikey": anon})
        if status != 200:
            raise SystemExit(f"sign-in {user[0]}: {status}")
        tokens[user] = json.loads(text)["access_token"]
    sql("-f", str(pathlib.Path(__file__).with_name("restore_bundle_seed.sql")))
    sql("-c", "ANALYZE")

    def headers(user):
        return {"apikey": anon, "Authorization": f"Bearer {tokens[user]}"}

    def rpc(auth):
        return request(f"{api}/rest/v1/rpc/restore_bundle", {}, auth)

    def wait_for_rpc(want):
        """The API reloads its picture of the database a moment after a change."""
        for _ in range(60):
            sql("-c", "NOTIFY pgrst, 'reload schema'")
            time.sleep(1)
            if rpc(headers(D))[0] == want:
                return
        raise SystemExit(f"the API never answered {want}")

    def reload_app(user, body, source):
        started = time.monotonic()
        status, head, text = request(f"{api}/functions/v1/restore-user-snapshot", body, headers(user), 150)
        took = int((time.monotonic() - started) * 1000)
        check((status, head.get("X-Restore-Source")) == (200, source), f"{user[0]}: 200 from the {source} ({status}, {took} ms, {len(text)} bytes)")
        answer = json.loads(text, parse_float=decimal.Decimal)
        check(sorted(answer) == ["generated_at", "schema_version", "tables"] and answer["schema_version"] == 1, f"{user[0]}: the envelope")
        age = datetime.datetime.now(datetime.timezone.utc) - datetime.datetime.fromisoformat(answer["generated_at"].replace("Z", "+00:00"))
        check(abs(age.total_seconds()) < 120, f"{user[0]}: generated_at is now")
        return answer["tables"], text

    flag = {"week_rows": True}
    wait_for_rpc(200)
    reload_app(D, flag, "bundle")  # the first call also starts the worker
    one = {A: reload_app(A, flag, "bundle"), B: reload_app(B, flag, "bundle"), C: reload_app(C, flag, "reads"), D: reload_app(D, flag, "bundle"), E: reload_app(E, flag, "bundle")}
    check("NOT-MINE" not in one[A][1], "nothing of B's in A's answer")
    check("TOO-OLD" not in one[A][1], "nothing older than 2020")
    check("server only" not in one[A][1] and "never be sent" not in one[A][1], "no server-only column, no plan_json")
    old, _ = reload_app(A, {}, "reads")
    check(len(old) == 29, "an old app (no week_rows) gets the reads and 29 keys")

    status, _, text = rpc({"apikey": anon, "Authorization": f"Bearer {anon}"})
    check(status in (401, 403, 404), f"without signing in: refused ({status})")
    status, _, text = rpc(admin)
    check(status in (401, 403, 404), f"with the service key: refused ({status})")

    sql("-c", "ALTER FUNCTION public.restore_bundle() RENAME TO restore_bundle_away")
    wait_for_rpc(404)
    for user in (A, B, C, D, E):
        reads, _ = reload_app(user, flag, "reads")
        check(len(reads) == 31, f"{user[0]}: the reads give 31 keys")
        found = differences(same_form(one[user][0]), same_form(reads))
        check(not found, f"{user[0]}: the same rows, columns, order and values")
        for line in found[:25]:
            print("        " + line)
        if user == A:
            empty = empty_columns(reads)
            check(not empty, f"every column of every table holds something {empty[:12] if empty else ''}")
            live = [t["deleted_at"] is None for t in one[A][0]["workout_templates"]]
            check(live == sorted(live, reverse=True), "live templates come before deleted ones")
            inner = [(t["template_exercises"], "order_index") for t in one[A][0]["workout_templates"]]
            inner += [(m["nutrition_log_items"], "item_index") for m in one[A][0]["nutrition_logs"]]
            places = [[row[key] for row in rows] for rows, key in inner]
            check(any(len(p) > 2 for p in places) and all(p == sorted(p) for p in places), "exercises and foods are in their own order")

    # The longer limit of the function reaches the API: 10 s of sleep are cut off without the setting and allowed with it.
    limit = sql("-c", "SELECT s FROM pg_proc, unnest(proconfig) s WHERE proname = 'restore_bundle_away' AND s LIKE 'statement_timeout=%'")
    check(limit == "statement_timeout=20s", f"the function may run 20 s ({limit or 'no limit of its own'})")
    sql("-c", "CREATE FUNCTION public.restore_bundle() RETURNS json LANGUAGE plpgsql AS $$ BEGIN PERFORM pg_sleep(10); RETURN '{}'; END $$")
    wait_for_rpc(500)
    status, _, text = rpc(headers(D))
    check(status == 500 and "57014" in str(text), f"without the setting 10 s are too long ({status})")
    sql("-c", "DROP FUNCTION public.restore_bundle()")
    sql("-c", "CREATE FUNCTION public.restore_bundle() RETURNS json LANGUAGE plpgsql SET statement_timeout = '20s' AS $$ BEGIN PERFORM pg_sleep(10); RETURN '{}'; END $$")
    wait_for_rpc(200)
    started = time.monotonic()
    status, _, _ = rpc(headers(D))
    took = time.monotonic() - started
    check(status == 200 and took > 9, f"the API lets it run past the 8 s of other statements ({status} after {took:.1f} s)")
    sql("-c", "DROP FUNCTION public.restore_bundle()")

    # One statement that needs more than the 8 s it gets without a setting of its own: the reads answer, as they did before (ADR-0017).
    sql("-c", "CREATE FUNCTION public.restore_bundle() RETURNS json LANGUAGE plpgsql AS $$ BEGIN PERFORM pg_sleep(60); RETURN '{}'; END $$")
    wait_for_rpc(500)
    started = time.monotonic()
    slow, _ = reload_app(A, flag, "reads")
    took = time.monotonic() - started
    check(len(slow) == 31 and took > 5, f"a statement over its time limit: everything all the same, after {took:.1f} s")
    sql("-c", "DROP FUNCTION public.restore_bundle()", "-c", "ALTER FUNCTION public.restore_bundle_away() RENAME TO restore_bundle",
        "-c", "NOTIFY pgrst, 'reload schema'")

    if problems:
        raise SystemExit(f"{len(problems)} problem(s)")
    print("the reload in one statement returns what the reads return")


if __name__ == "__main__":
    if len(sys.argv) != 5:
        raise SystemExit(__doc__)
    main(*sys.argv[1:])
