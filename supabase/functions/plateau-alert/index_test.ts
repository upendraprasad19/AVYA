// plateau-alert: the plateau push, once per lift per plateau (OI-538 Landing 4d-iii, diagnose 4d3a1f).
//
// The REAL handler on the REAL supabase-js client (2.39.3, the functions' version) over `fake_postgrest.ts`, which
// models `plateau_notices`'s primary key. The scan, the library read, the preference read, the push sender, the clock
// and the cron-log end are seams; auth runs for real on CRON_SECRET; `logCronStart` finds no env and returns null.

import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.39.3";
import {
  handler,
  istDayOrdinal,
  noticeClears,
  type PlateauAlertDeps,
  PUSH_SCREEN,
  PUSH_TITLE,
  rotatedUsers,
} from "./index.ts";
import { FAKE_ORIGIN, parseInList, PlateauFakeServer, type Row } from "./fake_postgrest.ts";
import {
  type FlatLift,
  type LibraryRow,
  type PlateauLift,
  type PlateauScanResult,
  plateauNoticeText,
} from "../_shared/plateau_scan.ts";
import type { PrefsLookup } from "../_shared/notification_prefs.ts";

const SECRET = "test-cron-secret-plateau-1234567890abcdef";
const U1 = "11111111-1111-4111-8111-111111111111";
const U2 = "22222222-2222-4222-8222-222222222222";
const U3 = "33333333-3333-4333-8333-333333333333";
const LIB: LibraryRow[] = [{ id: "lib-1", name: "Squat" }];

/** 19:00 IST on 2031-03-<day> (the cron's tick); day 10 = 2031-03-10. */
function tick(day: number): Date {
  return new Date(Date.UTC(2031, 2, day, 13, 30));
}
function key(day: number): string {
  return `2031-03-${String(day).padStart(2, "0")}`;
}

function lift(name: string, o: Partial<PlateauLift> = {}): PlateauLift {
  return {
    name,
    sessions: 4,
    spanDays: 35,
    evaluated: true,
    flatRaw: true,
    lastDate: "2031-03-08",
    compound: true,
    bestE1rm: 100.25,
    ...o,
  };
}
function flatOf(l: PlateauLift): FlatLift {
  return { name: l.name, sessions: l.sessions, spanDays: l.spanDays, bestE1rm: l.bestE1rm, lastDate: l.lastDate };
}
/** An ok scan: `lifts` as given, `flat` = the given names (in that order). */
function scanOk(lifts: PlateauLift[], flatNames: string[] = []): PlateauScanResult {
  const byName = new Map(lifts.map((l) => [l.name, l]));
  return { status: "ok", fatigue: false, lifts, flat: flatNames.map((n) => flatOf(byName.get(n)!)) };
}

interface Push {
  userId: string;
  title: string;
  message: string;
  screen: string;
}
interface Ended {
  status: string;
  // deno-lint-ignore no-explicit-any
  opts: any;
}

interface Kit {
  server: PlateauFakeServer;
  pushes: Push[];
  ended: Ended[];
  scanned: string[];
  deps: (day: number, over?: Partial<PlateauAlertDeps>) => PlateauAlertDeps;
}

function kit(opts: {
  pro?: string[];
  notices?: Row[];
  scan: (userId: string, today: string) => PlateauScanResult | Promise<PlateauScanResult>;
  prefs?: (ids: string[]) => PrefsLookup;
  push?: (p: Push) => Promise<boolean>;
}): Kit {
  const server = new PlateauFakeServer({
    subscriptions: (opts.pro ?? [U1]).map((u, i) => ({
      id: `sub-${i}`,
      user_id: u,
      status: "active",
      end_date: "2099-01-01T00:00:00+00:00",
    })),
    plateau_notices: [...(opts.notices ?? [])],
  });
  const pushes: Push[] = [];
  const ended: Ended[] = [];
  const scanned: string[] = [];
  const deps = (day: number, over: Partial<PlateauAlertDeps> = {}): PlateauAlertDeps => {
    server.nowIso = tick(day).toISOString();
    return {
      createAdmin: () =>
        createClient(FAKE_ORIGIN, "service-role-key", {
          global: { fetch: server.fetch },
          auth: { persistSession: false, autoRefreshToken: false },
        }),
      fetchPrefs: async (_db, ids) => (opts.prefs ? opts.prefs(ids) : { prefs: new Map(), degraded: false }),
      sendPush: async (p) => {
        pushes.push(p);
        return opts.push ? await opts.push(p) : true;
      },
      now: () => tick(day),
      loadLibrary: async () => LIB,
      // As `loadPlateauScan`: a null library is unavailable.
      scan: async (_db, userId, today, library) => {
        scanned.push(userId);
        if (library === null) return { status: "unavailable", reason: "library" };
        return await opts.scan(userId, today);
      },
      logCronEnd: async (_id: unknown, status: string, o?: unknown) => {
        ended.push({ status, opts: o });
      },
      ...over,
    } as PlateauAlertDeps;
  };
  return { server, pushes, ended, scanned, deps };
}

// deno-lint-ignore no-explicit-any
async function run(deps: PlateauAlertDeps, body = "{}"): Promise<any> {
  const prev = Deno.env.get("CRON_SECRET");
  Deno.env.set("CRON_SECRET", SECRET);
  const o = { log: console.log, warn: console.warn, error: console.error };
  console.log = () => {};
  console.warn = () => {};
  console.error = () => {};
  try {
    const res = await handler(
      new Request("https://example.test/plateau-alert", {
        method: "POST",
        headers: { Authorization: `Bearer ${SECRET}`, "Content-Type": "application/json" },
        body,
      }),
      deps,
    );
    return { status: res.status, body: await res.json() };
  } finally {
    console.log = o.log;
    console.warn = o.warn;
    console.error = o.error;
    if (prev === undefined) Deno.env.delete("CRON_SECRET");
    else Deno.env.set("CRON_SECRET", prev);
  }
}

const notice = (userId: string, liftKey: string, day: number): Row => ({
  user_id: userId,
  lift_key: liftKey,
  pushed_at: tick(day).toISOString(),
});
const liftKeys = (k: Kit, userId = U1) =>
  k.server.tables.plateau_notices.filter((r) => r.user_id === userId).map((r) => r.lift_key).sort();

// ── the once-per-lift rule ─────────────────────────────────────────────────────────────────────────────────────────

Deno.test("two flat lifts: day 1 the first in the scan's order, day 2 the second, day 3 none", async () => {
  // `flat` puts Squat before Bench (span), so the pick follows the scan's order, not the alphabet.
  const lifts = [lift("Squat", { spanDays: 42 }), lift("Bench")];
  const k = kit({ scan: () => scanOk(lifts, ["Squat", "Bench"]) });
  await run(k.deps(10));
  await run(k.deps(11));
  const r3 = await run(k.deps(12));
  assertEquals(k.pushes.map((p) => p.message.split(":")[0]), ["Squat", "Bench"]);
  assertEquals(r3.body.no_new_lift, 1);
  assertEquals(liftKeys(k), ["Bench", "Squat"]);
});

Deno.test("a second run the same day pushes nothing (the day rule), and writes no claim", async () => {
  const lifts = [lift("Squat"), lift("Bench")];
  const k = kit({ scan: () => scanOk(lifts, ["Squat", "Bench"]) });
  await run(k.deps(10));
  const before = k.server.writes("plateau_notices", "POST").length;
  const r = await run(k.deps(10));
  assertEquals(k.pushes.length, 1);
  assertEquals(r.body.day_rule, 1);
  assertEquals(k.server.writes("plateau_notices", "POST").length, before);
});

Deno.test("pushed and still flat 30 days later: no repeat", async () => {
  const k = kit({ notices: [notice(U1, "Squat", 1)], scan: () => scanOk([lift("Squat")], ["Squat"]) });
  const r = await run(k.deps(31));
  assertEquals(k.pushes.length, 0);
  assertEquals(r.body.no_new_lift, 1);
  assertEquals(liftKeys(k), ["Squat"]);
});

Deno.test("evaluated and not flat clears only that lift's row; when it stalls again it pushes", async () => {
  const k = kit({
    notices: [notice(U1, "Squat", 1), notice(U1, "Bench", 2)],
    scan: (_u, today) =>
      today === key(10)
        ? scanOk([lift("Squat", { flatRaw: false }), lift("Bench")], ["Bench"])
        : scanOk([lift("Squat"), lift("Bench")], ["Squat", "Bench"]),
  });
  const r = await run(k.deps(10));
  assertEquals(r.body.cleaned, 1);
  assertEquals(liftKeys(k), ["Bench"]);
  assertEquals(k.pushes.length, 0);
  await run(k.deps(11));
  assertEquals(k.pushes.map((p) => p.message.split(":")[0]), ["Squat"]);
});

Deno.test("no e1RM session in the window (no entry): the row is cleared", async () => {
  const k = kit({ notices: [notice(U1, "Squat", 1)], scan: () => scanOk([]) });
  await run(k.deps(70));
  assertEquals(liftKeys(k), []);
});

Deno.test("flat but gated (stale or under fatigue: evaluated, flatRaw, not in `flat`): the row is kept", async () => {
  const k = kit({ notices: [notice(U1, "Squat", 1)], scan: () => scanOk([lift("Squat", { lastDate: "2031-02-01" })]) });
  await run(k.deps(10));
  assertEquals(liftKeys(k), ["Squat"]);
  const f = kit({
    notices: [notice(U1, "Squat", 1)],
    scan: () => ({ status: "ok", fatigue: true, lifts: [lift("Squat")], flat: [] }),
  });
  await run(f.deps(10));
  assertEquals(liftKeys(f), ["Squat"]);
});

Deno.test("an unavailable scan keeps every row and pushes nothing", async () => {
  const k = kit({ notices: [notice(U1, "Squat", 1)], scan: () => ({ status: "unavailable", reason: "read_failed" }) });
  const r = await run(k.deps(10));
  assertEquals(liftKeys(k), ["Squat"]);
  assertEquals(r.body.scan_unavailable, 1);
  assertEquals(k.server.writes("plateau_notices").length, 0);
});

Deno.test("not evaluated: kept while trained within the recency cut (a sparse trainer), cleared after a real break", async () => {
  // Sparse trainer: the window dips to 2 sessions but the last one is recent -> kept, so no re-push when it is
  // evaluated and flat again (R10-5).
  const sparse = kit({
    notices: [notice(U1, "Squat", 1)],
    scan: (_u, today) =>
      today === key(10)
        ? scanOk([lift("Squat", { evaluated: false, flatRaw: false, sessions: 2, lastDate: "2031-03-05" })])
        : scanOk([lift("Squat")], ["Squat"]),
  });
  await run(sparse.deps(10));
  assertEquals(liftKeys(sparse), ["Squat"]);
  await run(sparse.deps(11));
  assertEquals(sparse.pushes.length, 0);
  // A real break: last trained 20 days ago -> cleared; trained again and flat -> pushes.
  const brk = kit({
    notices: [notice(U1, "Squat", 1)],
    scan: (_u, today) =>
      today === key(25)
        ? scanOk([lift("Squat", { evaluated: false, flatRaw: false, sessions: 2, lastDate: "2031-03-05" })])
        : scanOk([lift("Squat")], ["Squat"]),
  });
  await run(brk.deps(25));
  assertEquals(liftKeys(brk), []);
  await run(brk.deps(26));
  assertEquals(brk.pushes.length, 1);
});

Deno.test("a row stamped today is never cleared, even with no entry", async () => {
  const k = kit({ notices: [notice(U1, "Squat", 10)], scan: () => scanOk([]) });
  await run(k.deps(10));
  assertEquals(liftKeys(k), ["Squat"]);
});

Deno.test("cleanup deletes one row by its exact key: a name with , ( ) \" removes only that row", async () => {
  const odd = 'Bench, (Close) "Grip"';
  const k = kit({
    notices: [notice(U1, odd, 1), notice(U1, "Bench", 1), notice(U2, odd, 1)],
    pro: [U1],
    scan: () => scanOk([lift("Bench")]),
  });
  await run(k.deps(10));
  assertEquals(liftKeys(k), ["Bench"]);
  assertEquals(liftKeys(k, U2), [odd]);
  const del = k.server.writes("plateau_notices", "DELETE");
  assertEquals(del.length, 1);
  assertEquals(del[0].params, [["user_id", `eq.${U1}`], ["lift_key", `eq.${odd}`]]);
});

// ── preferences and order ──────────────────────────────────────────────────────────────────────────────────────────

Deno.test("an opted-out user: the row still clears, no claim is written, nothing is pushed", async () => {
  const k = kit({
    notices: [notice(U1, "Bench", 1)],
    scan: () => scanOk([lift("Squat")], ["Squat"]),
    prefs: () => ({ prefs: new Map([[U1, { plateau_alert: { enabled: false } }]]), degraded: false }),
  });
  const r = await run(k.deps(10));
  assertEquals(liftKeys(k), []);
  assertEquals(k.server.writes("plateau_notices", "POST").length, 0);
  assertEquals(k.pushes.length, 0);
  assertEquals(r.body.opted_out, 1);
});

Deno.test("a degraded preference read: cleanup ran, no claim, no push, the run is failed", async () => {
  const k = kit({
    notices: [notice(U1, "Bench", 1)],
    scan: () => scanOk([lift("Squat")], ["Squat"]),
    prefs: () => ({ prefs: new Map(), degraded: true }),
  });
  await run(k.deps(10));
  assertEquals(liftKeys(k), []);
  assertEquals(k.server.writes("plateau_notices", "POST").length, 0);
  assertEquals(k.pushes.length, 0);
  assertEquals(k.ended[0].status, "failed");
});

Deno.test("a free user (expired, or active with a past end date) is never scanned or pushed", async () => {
  const k = kit({ pro: [U1], scan: () => scanOk([lift("Squat")], ["Squat"]) });
  k.server.tables.subscriptions.push(
    { id: "sub-x", user_id: U2, status: "expired", end_date: "2099-01-01T00:00:00+00:00" },
    { id: "sub-y", user_id: U3, status: "active", end_date: "2020-01-01T00:00:00+00:00" },
  );
  await run(k.deps(10));
  assertEquals(k.scanned, [U1]);
  assertEquals(k.pushes.map((p) => p.userId), [U1]);
});

// ── claim and send ─────────────────────────────────────────────────────────────────────────────────────────────────

Deno.test("the push: the app's notice text, title 'Plateau check', tap target /ai_coach; the claim's wire shape", async () => {
  const squat = lift("Squat", { spanDays: 36, bestE1rm: 112.3 });
  const k = kit({ scan: () => scanOk([squat], ["Squat"]) });
  const r = await run(k.deps(10));
  assertEquals(k.pushes, [{ userId: U1, title: PUSH_TITLE, message: plateauNoticeText(flatOf(squat)), screen: PUSH_SCREEN }]);
  assertEquals(PUSH_TITLE, "Plateau check");
  assertEquals(PUSH_SCREEN, "/ai_coach");
  assertEquals(k.pushes[0].message, "Squat: no real progress over your last 5 weeks (est. 1RM ~112.5 kg). Time to adjust!");
  const post = k.server.writes("plateau_notices", "POST");
  assertEquals(post.length, 1);
  assert(post[0].params.some(([p, v]) => p === "on_conflict" && v === "user_id,lift_key"));
  assert(post[0].prefer.includes("resolution=ignore-duplicates"), post[0].prefer);
  assert(post[0].prefer.includes("return=representation"), post[0].prefer);
  assertEquals(post[0].body, { user_id: U1, lift_key: "Squat" });
  assertEquals(r.body.sent, 1);
  assertEquals(k.ended[0].status, "success");
});

Deno.test("a failed claim write: no push", async () => {
  const k = kit({ scan: () => scanOk([lift("Squat")], ["Squat"]) });
  k.server.hooks.push((r) =>
    r.method === "POST" ? new Response(JSON.stringify({ message: "boom" }), { status: 500 }) : undefined
  );
  const r = await run(k.deps(10));
  assertEquals(k.pushes.length, 0);
  assertEquals(r.body.claim_failed, 1);
});

Deno.test("a lost claim (another run holds the lift): no push and no fall-through to the next lift", async () => {
  const k = kit({ scan: () => scanOk([lift("Squat"), lift("Bench")], ["Squat", "Bench"]) });
  k.server.hooks.push((r, s) => {
    if (r.method === "POST") s.tables.plateau_notices.push(notice(U1, "Squat", 10)); // the other run's claim
    return undefined;
  });
  const r = await run(k.deps(10));
  assertEquals(k.pushes.length, 0);
  assertEquals(r.body.claim_lost, 1);
  assertEquals(k.server.writes("plateau_notices", "POST").length, 1);
});

Deno.test("a push that fails or throws releases the claim (the lift can push another day)", async () => {
  for (const mode of ["false", "throw"]) {
    const k = kit({
      scan: () => scanOk([lift("Squat")], ["Squat"]),
      push: async () => {
        if (mode === "throw") throw new Error("sender threw");
        return false;
      },
    });
    const r = await run(k.deps(10));
    assertEquals(liftKeys(k), [], mode);
    assertEquals(r.body.push_failed, 1, mode);
    assertEquals(r.body.user_failed, 0, mode);
  }
});

Deno.test("two overlapping runs (held at a barrier after their reads): exactly one push", async () => {
  let arrived = 0;
  let release!: () => void;
  const gate = new Promise<void>((r) => (release = r));
  const k = kit({
    scan: async () => {
      if (++arrived === 2) release();
      await gate;
      return scanOk([lift("Squat")], ["Squat"]);
    },
  });
  const [a, b] = await Promise.all([run(k.deps(10)), run(k.deps(10))]);
  assertEquals(k.pushes.length, 1);
  assertEquals(a.body.sent + b.body.sent, 1);
  assertEquals(a.body.claim_lost + b.body.claim_lost, 1);
});

// ── the run ────────────────────────────────────────────────────────────────────────────────────────────────────────

Deno.test("dry_run: no write at all (no cleanup, no claim), no push, a success row marked dry_run", async () => {
  const k = kit({ notices: [notice(U1, "Bench", 1)], scan: () => scanOk([lift("Squat")], ["Squat"]) });
  const r = await run(k.deps(10), '{"dry_run": true}');
  assertEquals(k.server.requests.filter((q) => q.method !== "GET").length, 0);
  assertEquals(k.pushes.length, 0);
  assertEquals(liftKeys(k), ["Bench"]);
  assertEquals([r.body.dry_run, r.body.would_send, r.body.would_clean], [true, 1, 1]);
  assertEquals(k.ended[0].status, "success");
  assert(String(k.ended[0].opts.errorSummary).startsWith("dry_run"));
});

Deno.test("a failed notices read: nothing scanned, cleaned or pushed; the run is failed", async () => {
  const k = kit({ notices: [notice(U1, "Bench", 1)], scan: () => scanOk([lift("Squat")], ["Squat"]) });
  k.server.hooks.push((r) =>
    r.method === "GET" && r.table === "plateau_notices"
      ? new Response(JSON.stringify({ message: "boom" }), { status: 500 })
      : undefined
  );
  const r = await run(k.deps(10));
  assertEquals(k.scanned, []);
  assertEquals(k.pushes.length, 0);
  assertEquals(r.body.notices_read_failed, 1);
  assertEquals(k.ended[0].status, "failed");
});

Deno.test("a failed PRO read fails the run (never 'nobody is PRO')", async () => {
  const k = kit({ scan: () => scanOk([lift("Squat")], ["Squat"]) });
  k.server.hooks.push((r) =>
    r.table === "subscriptions" ? new Response(JSON.stringify({ message: "boom" }), { status: 500 }) : undefined
  );
  const r = await run(k.deps(10));
  assertEquals(r.status, 500);
  assertEquals(k.ended[0].status, "failed");
  assertEquals(k.pushes.length, 0);
});

Deno.test("a failed library read: every user scan_unavailable, the run is failed", async () => {
  const k = kit({ pro: [U1, U2], scan: () => scanOk([lift("Squat")], ["Squat"]) });
  const r = await run(k.deps(10, { loadLibrary: async () => null }));
  assertEquals(r.body.scan_unavailable, 2);
  assertEquals(r.body.library_read_failed, true);
  assertEquals(k.ended[0].status, "failed");
});

Deno.test("every reached user's scan unavailable (library fine): the run is failed; one ok user keeps it success", async () => {
  const k = kit({ pro: [U1, U2], scan: () => ({ status: "unavailable", reason: "read_failed" }) });
  await run(k.deps(10));
  assertEquals(k.ended[0].status, "failed");
  const m = kit({
    pro: [U1, U2],
    scan: (u) => (u === U1 ? { status: "unavailable", reason: "read_failed" } : scanOk([])),
  });
  await run(m.deps(10));
  assertEquals(m.ended[0].status, "success");
});

Deno.test("dry_run on a failing read: the row stays success, the response names the would-be status", async () => {
  const k = kit({ scan: () => scanOk([lift("Squat")], ["Squat"]), prefs: () => ({ prefs: new Map(), degraded: true }) });
  const r = await run(k.deps(10), '{"dry_run": true}');
  assertEquals(k.ended[0].status, "success");
  assertEquals(r.body.would_status, "failed");
});

Deno.test("the day stamp is the NEWEST row: an older row beside one stamped today still blocks a push", async () => {
  const k = kit({
    notices: [notice(U1, "Bench", 1), notice(U1, "Deadlift", 10)],
    scan: () => scanOk([lift("Bench"), lift("Deadlift"), lift("Squat")], ["Squat"]),
  });
  const r = await run(k.deps(10));
  assertEquals(k.pushes.length, 0);
  assertEquals(r.body.day_rule, 1);
});

Deno.test("a throw inside one user's turn: the other users are still processed", async () => {
  const k = kit({
    pro: [U1, U2],
    scan: (u) => {
      if (u === U1) throw new Error("boom");
      return scanOk([lift("Squat")], ["Squat"]);
    },
  });
  const r = await run(k.deps(10));
  assertEquals(r.body.user_failed, 1);
  assertEquals(k.pushes.map((p) => p.userId), [U2]);
});

Deno.test("a budget cut on two consecutive days reaches a different tail", async () => {
  const firstScanned: string[] = [];
  for (const day of [10, 11]) {
    const k = kit({ pro: [U1, U2, U3], scan: () => scanOk([]) });
    let t = 0;
    const r = await run(k.deps(day, { clockMs: () => t++, budgetMs: 2 }));
    assert(r.body.users_not_reached > 0, JSON.stringify(r.body));
    firstScanned.push(k.scanned[0]);
  }
  assert(firstScanned[0] !== firstScanned[1], firstScanned.join(","));
});

Deno.test("the budget spent before any user: the run is failed, nobody reached", async () => {
  const k = kit({ pro: [U1, U2], scan: () => scanOk([lift("Squat")], ["Squat"]) });
  let t = 0;
  const r = await run(k.deps(10, { clockMs: () => (t += 10), budgetMs: 0 }));
  assertEquals([r.body.reached, r.body.users_not_reached], [0, 2]);
  assertEquals(k.ended[0].status, "failed");
  assertEquals(k.pushes.length, 0);
});

Deno.test("a budget cut between chunks counts every user of the unread chunks", async () => {
  const k = kit({ pro: [U1, U2, U3], scan: () => scanOk([]) });
  let t = 0;
  // Calls: the deadline (0), chunk 1 check (1), U-a (2), chunk 2 check (3 > 2) -> cut: two users not reached.
  const r = await run(k.deps(10, { clockMs: () => t++, budgetMs: 2, chunkSize: 1 }));
  assertEquals([r.body.reached, r.body.users_not_reached], [1, 2]);
});

Deno.test("every reached user's turn throwing: the run is failed", async () => {
  const k = kit({
    pro: [U1, U2],
    scan: () => {
      throw new Error("boom");
    },
  });
  const r = await run(k.deps(10));
  assertEquals(r.body.user_failed, 2);
  assertEquals(k.ended[0].status, "failed");
});

Deno.test("no reached user got a scan (one unavailable, one throwing): the run is failed", async () => {
  const k = kit({
    pro: [U1, U2],
    scan: (u) => {
      if (u === U1) return { status: "unavailable", reason: "read_failed" };
      throw new Error("boom");
    },
  });
  const r = await run(k.deps(10));
  assertEquals([r.body.scan_unavailable, r.body.user_failed], [1, 1]);
  assertEquals(k.ended[0].status, "failed");
});

Deno.test("pure helpers: rotation, ordinal, the clear rule", () => {
  assertEquals(rotatedUsers([], "2031-03-10"), []);
  const d = "2031-03-10";
  const n = istDayOrdinal(d) % 3;
  assertEquals(rotatedUsers([U3, U1, U2], d)[0], [U1, U2, U3][n]);
  assertEquals(parseInList('("a,b",c,"d\\"e")'), ["a,b", "c", 'd"e']);
  const row = { lift_key: "Squat", pushed_at: tick(1).toISOString() };
  assertEquals(noticeClears(row, [], d), true);
  assertEquals(noticeClears(row, [lift("Squat")], d), false);
  assertEquals(noticeClears(row, [lift("Squat", { flatRaw: false })], d), true);
  assertEquals(noticeClears(row, [lift("Squat", { evaluated: false, flatRaw: false, lastDate: "2031-02-24" })], d), false);
  assertEquals(noticeClears(row, [lift("Squat", { evaluated: false, flatRaw: false, lastDate: "2031-02-23" })], d), true);
  assertEquals(noticeClears({ ...row, pushed_at: tick(10).toISOString() }, [], d), false);
});

Deno.test("source pins: the old score and the one-slot dedup are not read; one PRO predicate; the prefs guard", async () => {
  const src = (await Deno.readTextFile(new URL("./index.ts", import.meta.url)))
    .replace(/\/\*[\s\S]*?\*\//g, "")
    .replace(/^\s*\/\/.*$/gm, "");
  for (const banned of ["plateau_risk_score", "proactive_dedup", 'from("subscriptions")', "shouldSendProactive"]) {
    assert(!src.includes(banned), banned);
  }
  assert(src.includes("fetchProUserIdsOrThrow("));
  assert(src.includes('isNotificationEnabled(prefs.prefs, userId, "plateau_alert")'));
  assert(src.includes("plateauNoticeText(pick)"));
});
