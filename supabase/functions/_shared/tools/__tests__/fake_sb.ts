// Table-backed fake Supabase client for coach-tool handler tests (L1b).
// Applies eq / in / is(null) / gte / lte / neq filters, order, range and the
// optional {count:"exact"} so the real fetchPagesBounded / fetchAllPages loops
// run against it. Records every filter applied per from() for assertions.

// deno-lint-ignore-file no-explicit-any
export interface FakeCall {
  table: string;
  filters: Array<[string, string, unknown]>;
}

function cmp(a: unknown, b: unknown): number {
  if (typeof a === "number" && typeof b === "number") return a - b;
  const x = String(a), y = String(b);
  return x < y ? -1 : x > y ? 1 : 0;
}

/**
 * One answer of the `rpc` hook (OI-538 Landing 4b-ii-b): rows, an error, or "hang" (a promise that never settles).
 * A function answer receives the call's name, args and its 0-based index among calls to that name.
 */
export type FakeRpcAnswer = { data: unknown; error: unknown } | "hang";
export type FakeRpc = (name: string, args: Record<string, unknown>, nth: number) => FakeRpcAnswer;

export function fakeSb(
  tables: Record<string, any[]>,
  opts: {
    pageCap?: number;
    failTables?: string[];
    hangTables?: string[];
    rpc?: FakeRpc;
    /** OI-538 4e-ii-a1: fail one read by its table and filters (evaluated when the call runs). */
    failIf?: (call: FakeCall) => boolean;
  } = {},
) {
  const calls: FakeCall[] = [];
  const rpcCalls: Array<{ name: string; args: Record<string, unknown> }> = [];
  const client = {
    rpc(name: string, args: Record<string, unknown>) {
      const nth = rpcCalls.filter((c) => c.name === name).length;
      rpcCalls.push({ name, args });
      const answer: FakeRpcAnswer = opts.rpc
        ? opts.rpc(name, args, nth)
        : { data: null, error: { message: `no rpc hook for ${name}` } };
      const p: Promise<unknown> = answer === "hang" ? new Promise(() => {}) : Promise.resolve(answer);
      return Object.assign(p, { limit: () => p });
    },
    from(table: string) {
      const call: FakeCall = { table, filters: [] };
      calls.push(call);
      let wantCount = false;
      let orderCols: Array<[string, boolean]> = [];
      let rangeFrom = 0;
      let rangeTo = Number.MAX_SAFE_INTEGER;
      let limitN: number | null = null;
      const b: any = {};
      const run = () => {
        if (opts.failTables?.includes(table) || opts.failIf?.(call)) {
          return { data: null, error: { message: "injected failure" }, count: null };
        }
        let rows = (tables[table] ?? []).filter((r) =>
          call.filters.every(([op, col, val]) => {
            const v = r[col];
            switch (op) {
              case "eq": return v === val;
              case "neq": return v !== val;
              case "in": return (val as unknown[]).includes(v);
              case "is": return val === null ? (v === null || v === undefined) : v === val;
              case "ilike": return new RegExp("^" + String(val).replace(/[.*+?^${}()|[\]\\]/g, "\\$&").replace(/%/g, ".*") + "$", "i").test(String(v ?? ""));
              // Numbers compare as numbers (diet plan Unit 2b: "90" <= "880" is
              // false as strings); everything else (ISO dates) as strings.
              case "gte": return v !== null && v !== undefined && cmp(v, val) >= 0;
              case "gt": return v !== null && v !== undefined && cmp(v, val) > 0;
              case "lte": return v !== null && v !== undefined && cmp(v, val) <= 0;
              case "lt": return v !== null && v !== undefined && cmp(v, val) < 0;
              case "not_is": return val === null ? !(v === null || v === undefined) : v !== val;
              default: return true;
            }
          })
        );
        for (const [c, asc] of [...orderCols].reverse()) {
          rows = [...rows].sort((a, z) => {
            const x = a[c], y = z[c];
            const r = x < y ? -1 : x > y ? 1 : 0;
            return asc ? r : -r;
          });
        }
        const total = rows.length;
        const cap = opts.pageCap ?? 1000;
        let end = Math.min(rangeTo + 1, rangeFrom + cap);
        if (limitN !== null) end = Math.min(end, rangeFrom + limitN);
        const page = rows.slice(rangeFrom, end);
        return { data: page, error: null, count: wantCount ? total : null };
      };
      b.select = (_c?: string, o?: { count?: string }) => { wantCount = o?.count === "exact"; return b; };
      for (const op of ["eq", "neq", "in", "is", "ilike", "gte", "gt", "lte", "lt"]) {
        b[op] = (col: string, val: unknown) => { call.filters.push([op, col, val]); return b; };
      }
      // `.not(col, "is", null)` only (the deleted-template read); other forms are recorded and ignored.
      b.not = (col: string, op: string, val: unknown) => { call.filters.push(["not_" + op, col, val]); return b; };
      b.order = (c: string, o?: { ascending?: boolean }) => { orderCols.push([c, o?.ascending ?? true]); return b; };
      b.range = (f: number, t: number) => { rangeFrom = f; rangeTo = t; return b; };
      b.limit = (n: number) => { limitN = n; return b; };
      b.maybeSingle = () => {
        if (opts.hangTables?.includes(table)) return new Promise(() => {});
        const r: any = run();
        return Promise.resolve({ data: r.data?.[0] ?? null, error: r.error });
      };
      b.then = (resolve: (r: unknown) => void, reject?: (e: unknown) => void) =>
        opts.hangTables?.includes(table) ? new Promise(() => {}) : Promise.resolve(run()).then(resolve, reject);
      return b;
    },
  };
  return { sb: client, calls, rpcCalls };
}
