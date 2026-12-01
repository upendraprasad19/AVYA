// OI-538 Landing 4a: the one server reader of the app's schedule (`schedule_day_rows`, migration 194). A fake rpc
// that follows the SQL function's contract (caps, ORDER BY user_id, day, OFFSET / LIMIT at most 1000).
// deno-lint-ignore-file no-explicit-any
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  addDaysToKey,
  loadScheduleDays,
  SCHEDULE_ROWS_MAX_SPAN_DAYS,
  SCHEDULE_ROWS_MAX_USERS,
  SCHEDULE_ROWS_PAGE,
  sliceSpan,
} from "./schedule_rows.ts";

interface Call {
  fn: string;
  args: any;
}

/** All rows the fake database holds: (user, day) -> row. */
function fakeDb(rows: Array<{ user_id: string; day: string; status?: string }>, opts: {
  failOnCall?: number;
  throwOnCall?: number;
  nonArrayOnCall?: number;
  /** What the non-array page holds (default `{ rows: [] }`). */
  nonArrayData?: unknown;
} = {}) {
  const calls: Call[] = [];
  const client = {
    rpc(fn: string, args: any) {
      calls.push({ fn, args });
      const n = calls.length;
      if (opts.throwOnCall === n) throw new Error("boom");
      if (opts.failOnCall === n) return Promise.resolve({ data: null, error: { message: "x" } });
      if (opts.nonArrayOnCall === n) {
        return Promise.resolve({ data: "nonArrayData" in opts ? opts.nonArrayData : { rows: [] }, error: null });
      }
      // The SQL function's own refusals.
      if (args.p_user_ids.length > SCHEDULE_ROWS_MAX_USERS) {
        return Promise.resolve({ data: null, error: { message: "too many users" } });
      }
      const span = (Date.parse(args.p_to) - Date.parse(args.p_from)) / 86_400_000;
      if (span < 0 || span > SCHEDULE_ROWS_MAX_SPAN_DAYS - 1) {
        return Promise.resolve({ data: null, error: { message: "bad span" } });
      }
      const ids = new Set(args.p_user_ids);
      const hit = rows
        .filter((r) => ids.has(r.user_id) && r.day >= args.p_from && r.day <= args.p_to)
        .sort((a, b) => (a.user_id === b.user_id ? (a.day < b.day ? -1 : 1) : (a.user_id < b.user_id ? -1 : 1)));
      const page = hit.slice(args.p_offset, args.p_offset + Math.min(args.p_limit, 1000)).map((r) => ({
        user_id: r.user_id,
        day: r.day,
        type: "workout",
        status: r.status ?? "planned",
        completed_at: null,
        reason: null,
        workout_name: "Push",
      }));
      return Promise.resolve({ data: page, error: null });
    },
  };
  return { client, calls };
}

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

Deno.test("full pages are followed until a short page: every row is read", async () => {
  // 15 users x 70 days = 1050 rows in one 70-day span: one full page of 1000, then 50.
  const users = Array.from({ length: 15 }, (_, i) => uid(i));
  const days = daysFrom("2026-01-01", 70);
  const rows = users.flatMap((u) => days.map((d) => ({ user_id: u, day: d })));
  const { client, calls } = fakeDb(rows);
  const out = await loadScheduleDays(client, users, "2026-01-01", "2026-03-11");
  assertEquals(out.failed, false);
  assertEquals(calls.length, 2);
  assertEquals(calls.map((c) => c.args.p_offset), [0, SCHEDULE_ROWS_PAGE]);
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
  assertEquals(calls.length, 3 * 3);
  assertEquals(calls.every((c) => c.args.p_user_ids.length <= SCHEDULE_ROWS_MAX_USERS), true);
  assertEquals(out.days.size, 250);
  assertEquals(out.days.get(uid(249))?.get("2026-05-01")?.status, "planned");
});

Deno.test("duplicate and empty ids are dropped; no ids or an empty span reads nothing", async () => {
  const { client, calls } = fakeDb([{ user_id: uid(1), day: "2026-01-01" }]);
  const out = await loadScheduleDays(client, [uid(1), uid(1), ""], "2026-01-01", "2026-01-01");
  assertEquals(calls.length, 1);
  assertEquals(calls[0].args.p_user_ids, [uid(1)]);
  assertEquals(out.days.get(uid(1))?.size, 1);
  const none = await loadScheduleDays(client, [], "2026-01-01", "2026-01-01");
  assertEquals(none, { days: new Map(), failed: false });
  const back = await loadScheduleDays(client, [uid(1)], "2026-01-02", "2026-01-01");
  assertEquals(back.failed, false);
  assertEquals(calls.length, 1);
});

for (const [name, opt] of [
  ["a returned error", { failOnCall: 2 }],
  ["a throw", { throwOnCall: 2 }],
  ["a non-array page", { nonArrayOnCall: 2 }],
  // 4a B-pass seat A F2: shapes `for...of` does NOT throw on (a string iterates; a short `length` ends the paging), so
  // only the `!Array.isArray` guard can fail them.
  ["a string page", { nonArrayOnCall: 2, nonArrayData: "abc" }],
  ["an empty string page", { nonArrayOnCall: 2, nonArrayData: "" }],
] as const) {
  Deno.test(`${name} on a later call fails the WHOLE read, rows already read dropped`, async () => {
    const users = Array.from({ length: 150 }, (_, i) => uid(i));
    const rows = users.map((u) => ({ user_id: u, day: "2026-01-01" }));
    const { client } = fakeDb(rows, opt);
    const out = await loadScheduleDays(client, users, "2026-01-01", "2026-01-01");
    assertEquals(out.failed, true);
    assertEquals(out.days.size, 0);
  });
}
