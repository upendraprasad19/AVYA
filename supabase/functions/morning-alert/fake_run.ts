// The table fake and the request helpers of morning-alert's handler tests (copied from weekly-recalc/index_test.ts by
// OI-538 Landing 4c, a file of their own since first month 2a-2, for handler_test.ts and early_workout_test.ts).
// deno-lint-ignore-file no-explicit-any

export const TEST_CRON_SECRET = "test-cron-secret-12345678901234567890";

export interface FakeQuery {
  table: string;
  select: string;
  filters: Array<[string, string, unknown]>;
}
export interface FakeWrite {
  table: string;
  op: "insert" | "upsert" | "update";
  payload: any;
  filters: Array<[string, string, unknown]>;
}

export function makeFake(tables: Record<string, any[]>, rpcRows: any[] = [], failWhen: (q: FakeQuery) => boolean = () => false,
  rpc?: (name: string, args: Record<string, any>) => Promise<{ data: unknown; error: unknown }> | null) {
  const queries: FakeQuery[] = [];
  const writes: FakeWrite[] = [];
  const tablesClient = {
    from(table: string) {
      const q: FakeQuery = { table, select: "", filters: [] };
      let wantCount = false;
      let head = false;
      let write: FakeWrite | null = null;
      let rangeFrom = 0;
      let rangeTo = Number.MAX_SAFE_INTEGER;
      let limitN: number | null = null;
      const orders: Array<[string, boolean]> = [];
      const b: any = {};
      b.select = (c?: string, o?: { count?: string; head?: boolean }) => {
        q.select = c ?? "";
        wantCount = o?.count === "exact";
        head = o?.head === true;
        return b;
      };
      for (const op of ["eq", "neq", "in", "is", "gt", "gte", "lt", "lte", "not", "contains"]) {
        b[op] = (col: string, ...rest: unknown[]) => {
          q.filters.push([op, col, op === "not" ? rest : rest[0]]);
          return b;
        };
      }
      // `a.is.null,a.eq.false`: the two operators the callers use.
      b.or = (terms: string) => {
        q.filters.push(["or", "", terms.split(",").map((t) => t.split("."))]);
        return b;
      };
      for (const op of ["insert", "upsert", "update"] as const) {
        b[op] = (payload: unknown) => {
          write = { table, op, payload, filters: q.filters };
          writes.push(write);
          return b;
        };
      }
      b.order = (c: string, o?: { ascending?: boolean }) => {
        orders.push([c, o?.ascending ?? true]);
        return b;
      };
      b.range = (f: number, t: number) => {
        rangeFrom = f;
        rangeTo = t;
        return b;
      };
      b.limit = (n: number) => {
        limitN = n;
        return b;
      };
      const run = () => {
        if (failWhen(q)) return { data: null, error: { message: "injected failure" }, count: null };
        if (write) return { data: null, error: null };
        let rows = (tables[table] ?? []).filter((r) =>
          q.filters.every(([op, col, val]) => {
            const v = r[col];
            switch (op) {
              case "eq": return v === val;
              case "neq": return v !== val;
              case "in": return (val as unknown[]).includes(v);
              case "is": return val === null ? v === null || v === undefined : v === val;
              case "gt": return v !== null && v !== undefined && String(v) > String(val);
              case "contains": return Object.keys(val as Record<string, unknown>).every((k) => v?.[k] !== undefined);
              case "gte": return v !== null && v !== undefined && String(v) >= String(val);
              case "lt":
                return v !== null && v !== undefined &&
                  (typeof v === "number" && typeof val === "number" ? v < val : String(v) < String(val));
              case "or":
                return (val as string[][]).some(([c, o, x]) => o === "is" ? (r[c] ?? null) === null : r[c] !== null && r[c] !== undefined && String(r[c]) === x);
              case "lte": return v !== null && v !== undefined && String(v) <= String(val);
              case "not": {
                const [nop, nval] = val as [string, string];
                if (nop !== "in") return true;
                const set = String(nval).replace(/^\(|\)$/g, "").split(",");
                return !set.includes(String(v));
              }
              default: return true;
            }
          })
        );
        for (const [c, asc] of [...orders].reverse()) {
          rows = [...rows].sort((a, z) => (a[c] < z[c] ? -1 : a[c] > z[c] ? 1 : 0) * (asc ? 1 : -1));
        }
        const total = rows.length;
        let end = Math.min(rangeTo + 1, rangeFrom + 1000);
        if (limitN !== null) end = Math.min(end, rangeFrom + limitN);
        return { data: head ? null : rows.slice(rangeFrom, end), error: null, count: wantCount ? total : null };
      };
      b.maybeSingle = () => {
        queries.push(q);
        const r: any = run();
        return Promise.resolve({ data: r.data?.[0] ?? null, error: r.error });
      };
      b.single = b.maybeSingle;
      b.then = (resolve: (r: unknown) => void, reject?: (e: unknown) => void) => {
        queries.push(q);
        return Promise.resolve(run()).then(resolve, reject);
      };
      return b;
    },
  };
  const client: any = {
    ...tablesClient,
    rpc(name: string, args: Record<string, unknown>) {
      queries.push({ table: `rpc:${name}`, select: "", filters: [["rpc", name, args]] });
      const own = rpc?.(name, args);
      if (own) return own;
      const p = Promise.resolve({ data: name === "morning_alert_pick_quarter" && (args.p_offset as number) === 0 ? rpcRows : [], error: null });
      return Object.assign(p, { limit: () => p, range: () => p });
    },
  };
  return { sb: client, queries, writes };
}

export async function withFetchStub<T>(fn: (urls: string[]) => Promise<T>): Promise<T> {
  const orig = globalThis.fetch;
  const urls: string[] = [];
  globalThis.fetch = ((input: unknown) => {
    urls.push(typeof input === "string" ? input : input instanceof Request ? input.url : String(input));
    return Promise.resolve(new Response("[]", { status: 201 }));
  }) as typeof fetch;
  try {
    return await fn(urls);
  } finally {
    globalThis.fetch = orig;
  }
}

export function assertNoStrayRequests(urls: string[]) {
  for (const u of urls) {
    if (!u.includes("/rest/v1/cron_call_log")) throw new Error(`unexpected outbound request: ${u}`);
    if (u.toLowerCase().includes("onesignal")) throw new Error(`push sent: ${u}`);
  }
}

export async function withCronSecret<T>(fn: () => Promise<T>): Promise<T> {
  const prev = Deno.env.get("CRON_SECRET");
  Deno.env.set("CRON_SECRET", TEST_CRON_SECRET);
  try {
    return await fn();
  } finally {
    if (prev === undefined) Deno.env.delete("CRON_SECRET");
    else Deno.env.set("CRON_SECRET", prev);
  }
}

export async function quiet<T>(fn: () => Promise<T>): Promise<{ out: T; logs: string[]; errors: string[] }> {
  const logs: string[] = [];
  const errors: string[] = [];
  const o = { log: console.log, warn: console.warn, error: console.error };
  console.log = (...a: unknown[]) => void logs.push(a.join(" "));
  console.warn = () => {};
  console.error = (...a: unknown[]) => void errors.push(a.join(" "));
  try {
    return { out: await fn(), logs, errors };
  } finally {
    console.log = o.log;
    console.warn = o.warn;
    console.error = o.error;
  }
}
