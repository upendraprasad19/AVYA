#!/usr/bin/env python3
"""LAB ONLY (scale phase 4a-1). Replays the two openings of 2026-12-23 evening against a Supabase with little memory and
a slow disk, with the reload done three ways: the reads, the single statement with 8 s, the single statement with 25 s."""
import itertools, json, pathlib, secrets, subprocess, sys, threading, time, urllib.error, urllib.request

API, ANON, SERVICE = sys.argv[1:4]
F = "ffffffff-0000-4000-8000-00000000000f"
DB = "postgresql://supabase_admin:postgres@127.0.0.1:54322/postgres"
CG = pathlib.Path("/sys/fs/cgroup")


def sh(cmd):
    return subprocess.run(cmd, shell=True, capture_output=True, text=True).stdout.strip()


def sql(*args):
    done = subprocess.run(["psql", DB, "-X", "-q", "-At", "-v", "ON_ERROR_STOP=1", *args], capture_output=True, text=True)
    if done.returncode:
        raise SystemExit("psql: " + done.stderr[-500:])
    return done.stdout.strip()


def call(method, path, body, headers, timeout=150):
    req = urllib.request.Request(API + path, None if body is None else json.dumps(body).encode(), {"Content-Type": "application/json", **headers}, method=method)
    t = time.monotonic()
    try:
        with urllib.request.urlopen(req, timeout=timeout) as a:
            a.read(); return a.status, int((time.monotonic() - t) * 1000), a.headers.get("X-Restore-Source")
    except urllib.error.HTTPError as e:
        e.read(); return e.code, int((time.monotonic() - t) * 1000), None
    except Exception as e:
        return type(e).__name__, int((time.monotonic() - t) * 1000), None


admin = {"apikey": SERVICE, "Authorization": f"Bearer {SERVICE}"}
login = {"email": "f@example.com", "password": secrets.token_hex(16)}
call("POST", "/auth/v1/admin/users", {"id": F, "email_confirm": True, **login}, admin)
sql("-f", str(pathlib.Path(__file__).with_name("memory_lab_seed.sql"))); sql("-c", "ANALYZE")
token = json.loads(urllib.request.urlopen(urllib.request.Request(API + "/auth/v1/token?grant_type=password", json.dumps(login).encode(), {"Content-Type": "application/json", "apikey": ANON})).read())["access_token"]
ME = {"apikey": ANON, "Authorization": f"Bearer {token}"}
print(sh("free -m; swapon --show; uname -r; nproc"))
print("settings:", sql("-c", "select string_agg(name||'='||setting,' ') from pg_settings where name in ('shared_buffers','work_mem','jit')"))
# Step 4c, the simple form: the same answer, but only the last 7 days of everything that is written day by day.
recent = next(pathlib.Path(__file__).resolve().parents[2].glob("supabase/migrations/219_*.sql")).read_text(encoding="utf-8").replace("restore_bundle", "lab_recent")
for old, new, times in (("constant timestamptz := '2020-01-01T00:00:00Z'", "timestamptz := now() - interval '7 days'", 1),
                        ("public.weight_logs r WHERE r.user_id = v_uid AND r.created_at >= v_since", "public.weight_logs r WHERE r.user_id = v_uid AND r.date >= v_since::date", 1),
                        ("public.nutrition_logs r WHERE r.user_id = v_uid AND r.created_at >= v_since", "public.nutrition_logs r WHERE r.user_id = v_uid AND r.date >= v_since::date", 1),
                        ("FROM public.user_schedule_weeks w WHERE w.user_id = v_uid", "FROM public.user_schedule_weeks w WHERE w.user_id = v_uid AND w.week_start >= v_since::date - 7", 1)):
    assert recent.count(old) == times, old
    recent = recent.replace(old, new)
pathlib.Path("/tmp/lab_recent.sql").write_text(recent)
sql("-f", "/tmp/lab_recent.sql"); sql("-c", "ALTER FUNCTION public.lab_recent() SET statement_timeout = '20s'", "-c", "ALTER FUNCTION public.restore_bundle() SET statement_timeout = '20s'")
for fn in ("restore_bundle", "lab_recent"):
    print("size", fn, sql("-c", f"SET ROLE authenticated; SELECT set_config('request.jwt.claims', '{{\"sub\": \"{F}\"}}', false) IS NULL; SELECT length(public.{fn}()::text); SELECT string_agg(key || ' ' || length(value::text), ', ' ORDER BY length(value::text) DESC) FROM json_each(public.{fn}()) WHERE length(value::text) > 3000").replace("\n", " "))
print("statement:", sql("-c", f"SET ROLE authenticated; SELECT set_config('request.jwt.claims', '{{\"sub\": \"{F}\"}}', false) IS NULL; EXPLAIN (ANALYZE, BUFFERS, COSTS OFF) SELECT public.restore_bundle()").replace("\n", " | "))
print("bytes:", sql("-c", f"SET ROLE authenticated; SELECT set_config('request.jwt.claims', '{{\"sub\": \"{F}\"}}', false) IS NULL; SELECT length(public.restore_bundle()::text)").replace("\n", " "))

ids = {n: sh(f"docker inspect -f '{{{{.Id}}}}' supabase_{n}_avya-ci") for n in ("db", "rest", "auth")}
scopes = {n: CG / "system.slice" / f"docker-{i}.scope" for n, i in ids.items()}
# The runner's own swap may be compressed memory (zram): use a file on the disk, and limit that disk.
print(sh("swapoff -a; dd if=/dev/zero of=/labswap bs=1M count=3000 status=none && chmod 600 /labswap && mkswap /labswap && swapon /labswap 2>&1; swapon --show"))
dev = __import__("os").stat("/labswap").st_dev
part = pathlib.Path(f"/sys/dev/block/{__import__('os').major(dev)}:{__import__('os').minor(dev)}").resolve()
major = ((part.parent if (part / "partition").exists() else part) / "dev").read_text().strip()
print("disk of the swap file:", part, major, {n: s.exists() for n, s in scopes.items()})
if "zram" in str(part) or "loop" in str(part):
    raise SystemExit("no real disk under the swap file")
sh("echo +io > /sys/fs/cgroup/cgroup.subtree_control; echo +io > /sys/fs/cgroup/system.slice/cgroup.subtree_control")


def limit(db_mb, iops, mbps):
    for name, mb in {"db": db_mb, "rest": 40, "auth": 30}.items():
        print(name, sh(f"docker update --memory {mb}m --memory-swap {mb + 1024}m supabase_{name}_avya-ci 2>&1"), end=" ")
        try:
            (scopes[name] / "io.max").write_text(f"{major} riops={iops} wiops={iops} rbps={mbps * 1048576} wbps={mbps * 1048576}")
        except OSError as e:
            print("io.max", e, end=" ")
    print("\nio.max:", sh(f"cat {scopes['db']}/io.max"))


def stat(name, key):
    return int(next(l.split()[1] for l in (scopes[name] / "memory.stat").read_text().splitlines() if l.startswith(key + " ")))


def cool():
    """What a quiet hour does on a full server: the pages go to the disk."""
    for s in scopes.values():
        for _ in range(4):
            try:
                (s / "memory.reclaim").write_text("60M")
            except OSError:
                break
    time.sleep(2)


def get(table, extra=""):
    who = "id" if table == "users" else "user_id"
    return ("GET", f"/rest/v1/{table}?select=*&{who}=eq.{F}{extra}", None)


DIRECT = ("POST", "/rest/v1/rpc/restore_bundle", {})
RELOAD = ("POST", "/functions/v1/restore-user-snapshot", {"week_rows": True})
LOG = ("POST", "/functions/v1/log-client-error", {"error_code": "event", "error_message": "op=x", "op_type": "restore_op_done", "retry_count": 0, "client_version": "1.0.0+53", "platform": "android"})
WEB = [(0, get(t)) for t in ("rank_promotions", "subscriptions", "user_profile", "user_progress")] \
    + [(1, get(t)) for t in ("user_profile", "user_profile", "readiness_daily", "users", "rank_promotions")] + [(1.5, RELOAD)] \
    + [(2, get("user_profile"))] + [(3, get(t)) for t in ("user_custom_exercises", "user_custom_foods", "user_preferences", "user_profile")] \
    + [(5, get("user_workout_plan")), (6, get("workout_templates", "&deleted_at=is.null")), (7, get("user_schedule_weeks")), (7, get("users")),
       (11, get("body_measurements")), (11, get("weight_logs")), (15, get("nutrition_logs")), (16, get("nutrition_slot_tombstones"))]
PHONE = [(0, get(t)) for t in ("user_profile", "rank_promotions", "subscriptions", "user_progress")] + [(0.1 * n, LOG) for n in range(8)] \
    + [(1.5, RELOAD)] + [(2, get(t)) for t in ("users", "user_profile", "readiness_daily", "rank_promotions", "progress_photos")] + [(2 + 0.1 * n, LOG) for n in range(6)] \
    + [(8, get(t)) for t in ("user_profile", "workout_templates", "user_workout_plan", "user_custom_exercises", "user_preferences", "user_custom_foods")] \
    + [(9 + 0.2 * n, LOG) for n in range(6)] + [(11, get("user_schedule_weeks")), (12, get("user_progress"))]


def opening(plan):
    results, threads, start = [], [], time.monotonic()

    def one(at, req):
        time.sleep(max(0, start + at - time.monotonic()))
        results.append((req is RELOAD or req is DIRECT, at, *call(*req[:2], req[2], ME), time.monotonic() - start))
    for at, req in plan:
        threads.append(threading.Thread(target=one, args=(at, req))); threads[-1].start()
    for t in threads:
        t.join()
    return results


active = "lab_full"  # what is called restore_bundle right now
SOURCE = {"reads": None, "single trip": "lab_full", "7 days": "lab_recent", "7 days direct": "lab_recent"}


def mode(name):
    global active
    if SOURCE[name] != active:
        if active:
            sql("-c", f"ALTER FUNCTION public.restore_bundle() RENAME TO {active}")
        active = SOURCE[name]
        if active:
            sql("-c", f"ALTER FUNCTION public.{active}() RENAME TO restore_bundle")
    want = 200 if active else 404
    for _ in range(60):
        sql("-c", "NOTIFY pgrst, 'reload schema'"); time.sleep(1)
        if call("POST", "/rest/v1/rpc/restore_bundle", {}, ME)[0] == want:
            break
    call(*RELOAD[:2], RELOAD[2], ME); call(*LOG[:2], LOG[2], ME)  # start the workers


# Does the API take over a time limit that is set on the function? A sleep of 12 s says so.
for lim in ("", "SET statement_timeout = '25s'"):
    sql("-c", f"CREATE OR REPLACE FUNCTION public.lab_sleep() RETURNS json LANGUAGE plpgsql {lim} AS $$ BEGIN PERFORM pg_sleep(12); RETURN '{{}}'; END $$")
    sql("-c", "NOTIFY pgrst, 'reload schema'"); time.sleep(4)
    print("sleep 12 s,", lim or "no own limit", "->", call("POST", "/rest/v1/rpc/lab_sleep", {}, ME)[:2], flush=True)

# What an opening asks for once steps 4a-2 and 4b are built: one reload, nothing twice, reports in one batch.
FEW = [(0, get(t)) for t in ("subscriptions", "rank_promotions")] + [(1, get("readiness_daily")), (1.5, RELOAD), (3, get("user_profile")), (12, get("nutrition_logs"))]


def rounds(title, db_mb, iops, mbps, quiet_hour, scenes, names, times):
    print(f"\n===== {title}: database memory {db_mb} MB, disk {iops} operations and {mbps} MB a second")
    limit(db_mb, iops, mbps)
    table = {}
    order = list(itertools.product(names, scenes))
    for n in range(times):
        # Every pair takes every place equally often: turned by one each time, and backwards every second time round.
        turn = order[n % len(order):] + order[:n % len(order)]
        turn = turn[::-1] if (n // len(order)) % 2 else turn
        for place, (name, (scene, plan)) in enumerate(turn):
            for scene, plan in ((scene, plan),):
                mode(name)  # before every opening, not only before the first scene: the same start for all
                cool() if quiet_hour else time.sleep(5)
                faults = stat("db", "pgmajfault")
                got = opening([(at, DIRECT if req is RELOAD and name == '7 days direct' else req) for at, req in plan]); r = next(x for x in got if x[0]); others = sorted(x[3] for x in got if not x[0])
                bad = {}
                for x in got:
                    if not x[0] and x[2] not in (200, 201, 206):
                        bad[str(x[2])] = bad.get(str(x[2]), 0) + 1
                table.setdefault((scene, name), []).append((r[3] / 1000, r[2] == 200, others[len(others) // 2] / 1000, others[-1] / 1000, sum(bad.values())))
                print(f"{scene:9} | {name:13} | place {place + 1} | reload {r[3]/1000:6.1f} s  {r[2]} {r[4]} | others: middle {others[len(others)//2]/1000:5.1f} s, slowest {others[-1]/1000:5.1f} s, failed {bad or 0} | disk faults {stat('db', 'pgmajfault') - faults} | swap {int((scopes['db'] / 'memory.swap.current').read_text()) >> 20} MB", flush=True)
        if quiet_hour and n == 1 and sum(x[0] for x in table[(scenes[0][0], "reads")]) / 2 < 5:
            raise SystemExit("not like the live server: the reads took under 5 s, so the limits do not bite")
    for (scene, name), rows in table.items():
        ok = [r[0] for r in rows if r[1]]
        print(f"SUM {title} | {scene:9} | {name:10} | reload average {sum(ok)/max(1,len(ok)):5.1f} s, worst {max(ok or [0]):5.1f} s, {len(ok)} of {len(rows)} worked | others: middle {sum(r[2] for r in rows)/len(rows):5.1f} s, slowest {max(r[3] for r in rows):5.1f} s, failed {sum(r[4] for r in rows)}", flush=True)


rounds("today's server", 170, 500, 20, True, (("few", FEW),), ("reads", "single trip", "7 days", "7 days direct"), 12)
