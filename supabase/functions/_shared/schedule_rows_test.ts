// OI-538 Landing 4a: the one server reader of the app's schedule (`schedule_day_rows`, migration 196). A fake rpc
// that follows the SQL function's contract (caps, ORDER BY user_id, day, OFFSET / LIMIT at most 1000). Hermes folds
// H-6 / FR2-F3 / FR2-F5: the loader advances by rows received, stops only on an empty page, caps its calls, keeps at
// most 4 in flight and retries a failed read once.
// deno-lint-ignore-file no-explicit-any
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  addDaysToKey,
  loadScheduleDays as loadScheduleDaysReal,
  loadScheduleRequests,
  SCHEDULE_ROWS_CONCURRENCY,
  SCHEDULE_ROWS_MAX_SPAN_DAYS,
  SCHEDULE_ROWS_MAX_USERS,
  SCHEDULE_ROWS_PAGE,
  SCHEDULE_ROWS_RETRY_MS,
  scheduleCallCap,
  sliceSpan,
} from "./schedule_rows.ts";

/** The loader with no wait before its retry (the real wait is pinned on its own below). */
// deno-lint-ignore no-explicit-any
const loadScheduleDays = (sb: any, ids: string[], from: string, to: string) =>
  loadScheduleDaysReal(sb, ids, from, to, { retryDelayMs: 0 });

interface Call {
  fn: string;
  args: any;
}

/** All rows the fake database holds: (user, day) -> row. */
function fakeDb(rows: Array<{ user_id: string; day: string; status?: string; template_id?: string }>, opts: {
  /** Every call from this one on (1-based) fails in the given way, the retry's calls too. */
  failFromCall?: number;
  /** Only calls up to this one (1-based) fail: the retry then succeeds. */
  failUntilCall?: number;
  mode?: "error" | "throw" | "throwNull" | "nonArray";
  /** What the non-array page holds (default `{ rows: [] }`). */
  nonArrayData?: unknown;
  /** The server's own page cap (a PostgREST clamp below 1000). */
  serverCap?: number;
  /** Ignore `p_offset` (a broken response): always the first page. */
  ignoreOffset?: boolean;
  /** Each call waits this long (ms), to observe calls in flight. */
  delayMs?: number;
} = {}) {
  const calls: Call[] = [];
  let inFlight = 0;
  let maxInFlight = 0;
  const failing = (n: number) =>
    (opts.failFromCall !== undefined && n >= opts.failFromCall) ||
    (opts.failUntilCall !== undefined && n <= opts.failUntilCall);
  const client = {
    async rpc(fn: string, args: any) {
      calls.push({ fn, args });
      const n = calls.length;
      inFlight++;
      maxInFlight = Math.max(maxInFlight, inFlight);
      try {
        if (opts.delayMs) await new Promise((r) => setTimeout(r, opts.delayMs));
        return answer(n, args);
      } finally {
        inFlight--;
      }
    },
  };
  function answer(n: number, args: any) {
      if (failing(n)) {
        if (opts.mode === "throw") throw new Error("boom");
        // deno-lint-ignore no-throw-literal
        if (opts.mode === "throwNull") throw null;
        if (opts.mode === "nonArray") return { data: "nonArrayData" in opts ? opts.nonArrayData : { rows: [] }, error: null };
        return { data: null, error: { message: "secret detail", code: "PGRST116" } };
      }
      // The SQL function's own refusals.
      if (args.p_user_ids.length > SCHEDULE_ROWS_MAX_USERS) {
        return { data: null, error: { message: "too many users" } };
      }
      const span = (Date.parse(args.p_to) - Date.parse(args.p_from)) / 86_400_000;
      if (span < 0 || span > SCHEDULE_ROWS_MAX_SPAN_DAYS - 1) {
        return { data: null, error: { message: "bad span" } };
      }
      const ids = new Set(args.p_user_ids);
      const hit = rows
        .filter((r) => ids.has(r.user_id) && r.day >= args.p_from && r.day <= args.p_to)
        .sort((a, b) => (a.user_id === b.user_id ? (a.day < b.day ? -1 : 1) : (a.user_id < b.user_id ? -1 : 1)));
      const off = opts.ignoreOffset ? 0 : args.p_offset;
      const page = hit.slice(off, off + Math.min(args.p_limit, 1000, opts.serverCap ?? 1000)).map((r) => ({
        user_id: r.user_id,
        day: r.day,
        type: "workout",
        status: r.status ?? "planned",
        completed_at: null,
        reason: null,
        workout_name: "Push",
        template_id: r.template_id ?? null,
      }));
      return { data: page, error: null };
  }
  return { client, calls, maxInFlight: () => maxInFlight };
}

/** Captures console.error while `fn` runs. */
async function errorsOf<T>(fn: () => Promise<T>): Promise<{ out: T; errors: string[] }> {
  const errors: string[] = [];
  const orig = console.error;
  console.error = (...a: unknown[]) => errors.push(a.map(String).join(" "));
  try {
    return { out: await fn(), errors };
  } finally {
    console.error = orig;
  }
}

const count = (out: { days: Map<string, Map<string, unknown>> }) => {
  let n = 0;
  for (const m of out.days.values()) n += m.size;
  return n;
};

const uid = (i: number) => `00000000-0000-0000-0000-${String(i).padStart(12, "0")}`;

function daysFrom(from: string, n: number): string[] {
  return Array.from({ length: n }, (_, i) => addDaysToKey(from, i));
}

Deno.test("sliceSpan: at most 70 days per slice, inclusive, contiguous", () => {
  assertEquals(sliceSpan("2026-01-01", "2026-01-01"), [["2026-01-01", "2026-01-01"]]);
  assertEquals(sliceSpan("2026-01-01", "2026-03-11"), [["2026-01-01", "2026-03-11"]]); // 70 days
  assertEquals(sliceSpan("2026-01-01", "2026-03-12"), [["2026-01-01", "2026-03-11"], ["2026-03-12", "2026-03-12"]]);
  assertEquals(sliceSpan("2026-01-02", "2026-01-01"), []);
  assertEquals(sliceSpan("2026-1-1", "2026-01-01"), []);
  const s = sliceSpan("2024-12-01", "2026-11-30");
  for (let i = 0; i < s.length; i++) {
    const [a, b] = s[i];
    assert((Date.parse(b) - Date.parse(a)) / 86_400_000 <= 69);
    if (i > 0) assertEquals(a, addDaysToKey(s[i - 1][1], 1));
  }
  assertEquals(s[0][0], "2024-12-01");
  assertEquals(s[s.length - 1][1], "2026-11-30");
});

Deno.test("pages are followed until an EMPTY page: every row is read", async () => {
  // 15 users x 70 days = 1050 rows in one 70-day span: a full page of 1000, then 50, then an empty page.
  const users = Array.from({ length: 15 }, (_, i) => uid(i));
  const days = daysFrom("2026-01-01", 70);
  const rows = users.flatMap((u) => days.map((d) => ({ user_id: u, day: d })));
  const { client, calls } = fakeDb(rows);
  const out = await loadScheduleDays(client, users, "2026-01-01", "2026-03-11");
  assertEquals(out.failed, false);
  assertEquals(calls.length, 3);
  assertEquals(calls.map((c) => c.args.p_offset), [0, SCHEDULE_ROWS_PAGE, 1050]);
  assertEquals(calls.every((c) => c.fn === "schedule_day_rows" && c.args.p_limit === SCHEDULE_ROWS_PAGE), true);
  let n = 0;
  for (const m of out.days.values()) n += m.size;
  assertEquals(n, 1050);
});

Deno.test("an exact multiple of the page asks once more and gets an empty page", async () => {
  const users = Array.from({ length: 20 }, (_, i) => uid(i));
  const days = daysFrom("2026-01-01", 50);
  const rows = users.flatMap((u) => days.map((d) => ({ user_id: u, day: d }))); // 1000
  const { client, calls } = fakeDb(rows);
  const out = await loadScheduleDays(client, users, "2026-01-01", "2026-02-19");
  assertEquals(out.failed, false);
  assertEquals(calls.length, 2);
  let n = 0;
  for (const m of out.days.values()) n += m.size;
  assertEquals(n, 1000);
});

Deno.test("users are chunked by 100 and a long span is sliced; the function never refuses", async () => {
  const users = Array.from({ length: 250 }, (_, i) => uid(i));
  const rows = users.map((u) => ({ user_id: u, day: "2026-05-01" }));
  const { client, calls } = fakeDb(rows);
  const out = await loadScheduleDays(client, users, "2026-01-01", "2026-06-30"); // 181 days -> 3 slices
  assertEquals(out.failed, false);
  // 3 chunks x 3 slices; the slice holding 2026-05-01 takes a page and an empty page, the others one empty page.
  assertEquals(calls.length, 3 * (1 + 2 + 1));
  assertEquals(calls.every((c) => c.args.p_user_ids.length <= SCHEDULE_ROWS_MAX_USERS), true);
  assertEquals(out.days.size, 250);
  assertEquals(out.days.get(uid(249))?.get("2026-05-01")?.status, "planned");
});

Deno.test("duplicate and empty ids are dropped; no ids or an empty span reads nothing", async () => {
  const { client, calls } = fakeDb([{ user_id: uid(1), day: "2026-01-01" }]);
  const out = await loadScheduleDays(client, [uid(1), uid(1), ""], "2026-01-01", "2026-01-01");
  assertEquals(calls.length, 2);
  assertEquals(calls[0].args.p_user_ids, [uid(1)]);
  assertEquals(out.days.get(uid(1))?.size, 1);
  const none = await loadScheduleDays(client, [], "2026-01-01", "2026-01-01");
  assertEquals(none, { days: new Map(), failed: false });
  const back = await loadScheduleDays(client, [uid(1)], "2026-01-02", "2026-01-01");
  assertEquals(back.failed, false);
  assertEquals(calls.length, 2);
});

for (const [name, opt] of [
  ["a returned error", { failFromCall: 2, mode: "error" }],
  ["a throw", { failFromCall: 2, mode: "throw" }],
  ["a non-array page", { failFromCall: 2, mode: "nonArray" }],
  // 4a B-pass seat A F2: shapes `for...of` does NOT throw on (a string iterates; a short `length` ends the paging), so
  // only the `!Array.isArray` guard can fail them.
  ["a string page", { failFromCall: 2, mode: "nonArray", nonArrayData: "abc" }],
  ["an empty string page", { failFromCall: 2, mode: "nonArray", nonArrayData: "" }],
] as const) {
  Deno.test(`${name} on a later call, on both attempts, fails the WHOLE read, rows already read dropped`, async () => {
    const users = Array.from({ length: 150 }, (_, i) => uid(i));
    const rows = users.map((u) => ({ user_id: u, day: "2026-01-01" }));
    const { client } = fakeDb(rows, opt as any);
    const { out } = await errorsOf(() => loadScheduleDays(client, users, "2026-01-01", "2026-01-01"));
    assertEquals(out.failed, true);
    assertEquals(out.days.size, 0);
  });
}

Deno.test("FR2-F3: a read that fails once is retried once and then succeeds: every row is read", async () => {
  const users = Array.from({ length: 150 }, (_, i) => uid(i));
  const rows = users.map((u) => ({ user_id: u, day: "2026-01-01" }));
  // 150 users = 2 tasks; call 1 fails, so attempt 1 fails; attempt 2's calls all succeed.
  const { client, calls } = fakeDb(rows, { failUntilCall: 1, mode: "error" });
  const { out, errors } = await errorsOf(() => loadScheduleDays(client, users, "2026-01-01", "2026-01-01"));
  assertEquals(out.failed, false);
  assertEquals(out.days.size, 150);
  assertEquals(errors.filter((e) => e.includes("attempt 1 of 2")).length, 1);
  assert(calls.length >= 1 + 4, `the second attempt re-reads everything (${calls.length} calls)`);
});

Deno.test("FR2-F3: the retry happens only once: two failing attempts = failed, no third", async () => {
  const rows = [{ user_id: uid(1), day: "2026-01-01" }];
  const { client, calls } = fakeDb(rows, { failFromCall: 1, mode: "error" });
  const { out } = await errorsOf(() => loadScheduleDays(client, [uid(1)], "2026-01-01", "2026-01-01"));
  assertEquals(out.failed, true);
  assertEquals(calls.length, 2);
});

Deno.test("FR2-F3: the retry waits SCHEDULE_ROWS_RETRY_MS (2 s) by default", async () => {
  assertEquals(SCHEDULE_ROWS_RETRY_MS, 2000);
  const rows = [{ user_id: uid(1), day: "2026-01-01" }];
  const { client } = fakeDb(rows, { failUntilCall: 1, mode: "error" });
  const t0 = Date.now();
  const { out } = await errorsOf(() => loadScheduleDaysReal(client, [uid(1)], "2026-01-01", "2026-01-01", { retryDelayMs: 150 }));
  assertEquals(out.failed, false);
  assert(Date.now() - t0 >= 140, "the retry waited");
});

Deno.test("seat D4: a failed call logs the error's code only, never its message", async () => {
  const { client } = fakeDb([{ user_id: uid(1), day: "2026-01-01" }], { failFromCall: 1, mode: "error" });
  const { errors } = await errorsOf(() => loadScheduleDays(client, [uid(1)], "2026-01-01", "2026-01-01"));
  assert(errors.some((e) => e.includes("code=PGRST116")), errors.join("|"));
  assertEquals(errors.some((e) => e.includes("secret detail")), false);
});

Deno.test("H-6: a server cap below 1000 neither skips nor ends the read: the offset advances by rows received", async () => {
  const users = Array.from({ length: 30 }, (_, i) => uid(i));
  const days = daysFrom("2026-01-01", 40);
  const rows = users.flatMap((u) => days.map((d) => ({ user_id: u, day: d }))); // 1200
  const { client, calls } = fakeDb(rows, { serverCap: 500 });
  const out = await loadScheduleDays(client, users, "2026-01-01", "2026-02-09");
  assertEquals(out.failed, false);
  assertEquals(count(out), 1200);
  assertEquals(calls.map((c) => c.args.p_offset), [0, 500, 1000, 1200]);
});

Deno.test("FR2-F5: a response that ignores the offset cannot loop: the call cap fails the read", async () => {
  const rows = [{ user_id: uid(1), day: "2026-01-01" }];
  const { client, calls } = fakeDb(rows, { ignoreOffset: true });
  const { out } = await errorsOf(() => loadScheduleDays(client, [uid(1)], "2026-01-01", "2026-01-01"));
  assertEquals(out.failed, true);
  const cap = scheduleCallCap(1, "2026-01-01", "2026-01-01");
  assertEquals(cap, 2);
  assertEquals(calls.length, 2 * cap, "each of the two attempts stops at the cap");
});

Deno.test("FR2-F5: the cap fits the most rows a (chunk, slice) can hold: 100 users x 70 days x 7 week rows", async () => {
  assertEquals(scheduleCallCap(100, "2026-01-01", "2026-03-11"), 49 + 1);
  assertEquals(scheduleCallCap(1, "2026-01-01", "2026-01-07"), 1 + 1);
  // A full read at the cap's own bound succeeds (the cap is never below the real page count).
  const users = Array.from({ length: 100 }, (_, i) => uid(i));
  const days = daysFrom("2026-01-01", 70);
  const rows = users.flatMap((u) => days.map((d) => ({ user_id: u, day: d }))); // 7000 = one row per day
  const { client, calls } = fakeDb(rows);
  const out = await loadScheduleDays(client, users, "2026-01-01", "2026-03-11");
  assertEquals(out.failed, false);
  assertEquals(count(out), 7000);
  assertEquals(calls.length, 8);
});

Deno.test("H-6: at most 4 calls are in flight", async () => {
  const users = Array.from({ length: 1000 }, (_, i) => uid(i)); // 10 chunks = 10 tasks
  const rows = users.map((u) => ({ user_id: u, day: "2026-01-01" }));
  const { client, maxInFlight } = fakeDb(rows, { delayMs: 5 });
  const out = await loadScheduleDays(client, users, "2026-01-01", "2026-01-01");
  assertEquals(out.failed, false);
  assertEquals(out.days.size, 1000);
  assertEquals(SCHEDULE_ROWS_CONCURRENCY, 4);
  assertEquals(maxInFlight(), 4);
});

Deno.test("H-2a: template_id comes back verbatim; absent = null", async () => {
  const t = "tmpl_0f1e2d3c-4b5a-6978-8a9b-0c1d2e3f4a5b";
  const { client } = fakeDb([{ user_id: uid(1), day: "2026-01-01", template_id: t }, { user_id: uid(1), day: "2026-01-02" }]);
  const out = await loadScheduleDays(client, [uid(1)], "2026-01-01", "2026-01-02");
  assertEquals(out.days.get(uid(1))?.get("2026-01-01")?.template_id, t);
  assertEquals(out.days.get(uid(1))?.get("2026-01-02")?.template_id, null);
});

Deno.test("H-6: each request reads its own span", async () => {
  const rows = [{ user_id: uid(1), day: "2026-01-05" }, { user_id: uid(2), day: "2026-01-20" }];
  const { client, calls } = fakeDb(rows);
  const out = await loadScheduleRequests(client, [
    { userIds: [uid(1)], fromIST: "2026-01-01", toIST: "2026-01-30" },
    { userIds: [uid(2)], fromIST: "2026-01-15", toIST: "2026-01-30" },
  ], { retryDelayMs: 0 });
  assertEquals(out.failed, false);
  assertEquals(new Set(calls.map((c) => `${c.args.p_user_ids[0]}:${c.args.p_from}`)), new Set([`${uid(1)}:2026-01-01`, `${uid(2)}:2026-01-15`]));
  assertEquals(out.days.get(uid(2))?.get("2026-01-20")?.status, "planned");
});

Deno.test("two listed weeks overlapping one day: the row the SQL sends LAST (the later week) is the day's row", async () => {
  // `schedule_day_rows` orders by (user_id, day, week_start), so with two overlapping listed weeks the earlier week's
  // row comes first and the later week's second; the app's restore merges listed weeks in week_start order and the
  // later one overwrites (B-pass A5, case C15). The fake's sort is stable, so this input order is the wire order.
  const rows = [
    { user_id: uid(1), day: "2026-11-30", status: "skipped" }, // earlier listed week
    { user_id: uid(1), day: "2026-11-30", status: "planned" }, // later listed week
    { user_id: uid(1), day: "2026-12-01", status: "skipped" },
  ];
  const { client } = fakeDb(rows);
  const out = await loadScheduleDays(client, [uid(1)], "2026-11-30", "2026-12-01");
  assertEquals(out.failed, false);
  assertEquals(out.days.get(uid(1))?.get("2026-11-30")?.status, "planned");
  assertEquals(out.days.get(uid(1))?.get("2026-12-01")?.status, "skipped");
});

Deno.test("seat C F5: a call rejected with a literal null still fails the whole read", async () => {
  const users = Array.from({ length: 150 }, (_, i) => uid(i));
  const rows = users.map((u) => ({ user_id: u, day: "2026-01-01" }));
  const { client } = fakeDb(rows, { failFromCall: 2, mode: "throwNull" });
  const { out } = await errorsOf(() => loadScheduleDays(client, users, "2026-01-01", "2026-01-01"));
  assertEquals(out.failed, true);
  assertEquals(out.days.size, 0);
});
