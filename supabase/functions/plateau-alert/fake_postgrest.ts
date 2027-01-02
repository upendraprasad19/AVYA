// supabase/functions/plateau-alert/fake_postgrest.ts
//
// Test helper (NOT a test: no `_test` suffix) for plateau-alert (OI-538 Landing 4d-iii, plan R8-4d-iii P2): a
// fetch-level fake of PostgREST that the REAL supabase-js client (the version the functions import) runs on, handed to
// `createClient` as `global.fetch` (no `globalThis.fetch` swap). It answers only what plateau-alert sends:
//   GET    with eq / gt / in (quoted values honoured), order, offset + limit;
//   POST   with `on_conflict` + `Prefer: resolution=ignore-duplicates` modelling the table's primary key (a duplicate
//          key returns `[]` under ignore-duplicates, is updated under merge-duplicates, and is a 409 under a plain
//          insert), answering the representation when `return=representation` is asked;
//   DELETE with eq filters.
// Every request is recorded with its headers. `_shared/postgrest_fake_fetch.ts` cannot carry this (no headers, DELETE
// 405, no `in`/`offset`, POST ignores `on_conflict`), and its other users stay untouched.

export type Row = Record<string, unknown>;

export interface Recorded {
  method: string;
  table: string;
  params: Array<[string, string]>;
  prefer: string;
  // deno-lint-ignore no-explicit-any
  body: any;
}

/** A hook run before a request is answered: return a Response to answer it, `"throw"` to reject the fetch. */
export type Hook = (r: Recorded, server: PlateauFakeServer) => Response | "throw" | undefined | Promise<Response | "throw" | undefined>;

export const FAKE_ORIGIN = "https://plateau-fake.supabase.test";

/** Primary keys of the tables the fake knows. */
const PRIMARY_KEYS: Record<string, string[]> = {
  plateau_notices: ["user_id", "lift_key"],
};

/** Splits a PostgREST `in.(...)` list, honouring double-quoted values (`"a,b"`, `\"` inside). */
export function parseInList(v: string): string[] {
  const inner = v.slice(1, -1);
  const out: string[] = [];
  let i = 0;
  while (i < inner.length) {
    if (inner[i] === '"') {
      let s = "";
      i++;
      while (i < inner.length && inner[i] !== '"') {
        if (inner[i] === "\\" && i + 1 < inner.length) i++;
        s += inner[i++];
      }
      i++; // closing quote
      out.push(s);
      if (inner[i] === ",") i++;
    } else {
      const j = inner.indexOf(",", i);
      const end = j === -1 ? inner.length : j;
      out.push(inner.slice(i, end));
      i = end + 1;
    }
  }
  return out;
}

function matches(row: Row, params: Array<[string, string]>): boolean {
  for (const [k, v] of params) {
    if (["select", "order", "offset", "limit", "on_conflict", "columns"].includes(k)) continue;
    const cell = row[k];
    const dot = v.indexOf(".");
    const op = v.slice(0, dot);
    const arg = v.slice(dot + 1);
    if (cell === null || cell === undefined) return false;
    if (op === "eq") {
      if (String(cell) !== arg) return false;
    } else if (op === "gt") {
      if (!(String(cell) > arg)) return false;
    } else if (op === "in") {
      if (!parseInList(arg).includes(String(cell))) return false;
    } else {
      throw new Error(`fake_postgrest: unsupported filter ${k}=${v}`);
    }
  }
  return true;
}

function project(row: Row, select: string | undefined): Row {
  if (!select || select === "*") return { ...row };
  const out: Row = {};
  for (const c of select.split(",").map((s) => s.trim())) out[c] = row[c];
  return out;
}

const json = (status: number, body: unknown) =>
  new Response(body === undefined ? null : JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });

export class PlateauFakeServer {
  readonly tables: Record<string, Row[]>;
  readonly requests: Recorded[] = [];
  hooks: Hook[] = [];
  /** `pushed_at` stamped on an inserted notice row. */
  nowIso = "2031-03-10T13:30:00.000Z";

  constructor(tables: Record<string, Row[]> = {}) {
    this.tables = { plateau_notices: [], subscriptions: [], ...tables };
  }

  /** Writes (POST / DELETE) to a table. */
  writes(table: string, method?: "POST" | "DELETE"): Recorded[] {
    return this.requests.filter((r) => r.table === table && r.method !== "GET" && (!method || r.method === method));
  }

  readonly fetch = async (input: unknown, init?: RequestInit): Promise<Response> => {
    const url = new URL(input instanceof Request ? input.url : String(input));
    const method = (init?.method ?? (input instanceof Request ? input.method : "GET")).toUpperCase();
    const headers = new Headers(init?.headers ?? (input instanceof Request ? input.headers : undefined));
    const m = /^\/rest\/v1\/([a-z_]+)$/.exec(url.pathname);
    if (!m) throw new Error(`fake_postgrest: unexpected request ${method} ${url.pathname}`);
    const table = m[1];
    const rawBody = typeof init?.body === "string" ? init.body : undefined;
    const rec: Recorded = {
      method,
      table,
      params: [...url.searchParams.entries()],
      prefer: headers.get("Prefer") ?? "",
      body: rawBody ? JSON.parse(rawBody) : undefined,
    };
    this.requests.push(rec);
    for (const h of this.hooks) {
      const r = await h(rec, this);
      if (r === "throw") throw new TypeError("fake_postgrest: network error");
      if (r) return r;
    }
    const rows = (this.tables[table] ??= []);
    const get = (k: string) => rec.params.find(([p]) => p === k)?.[1];

    if (method === "GET" || method === "HEAD") {
      let out = rows.filter((r) => matches(r, rec.params));
      const order = get("order");
      if (order) {
        const keys = order.split(",").map((t) => {
          const [col, dir] = t.split(".");
          return { col, desc: dir === "desc" };
        });
        out = [...out].sort((a, b) => {
          for (const k of keys) {
            const x = String(a[k.col]), y = String(b[k.col]);
            if (x !== y) return (x < y ? -1 : 1) * (k.desc ? -1 : 1);
          }
          return 0;
        });
      }
      const offset = Number(get("offset") ?? "0");
      const limit = get("limit");
      out = out.slice(offset, limit === undefined ? undefined : offset + Number(limit));
      return json(200, out.map((r) => project(r, get("select"))));
    }

    if (method === "POST") {
      const items: Row[] = Array.isArray(rec.body) ? rec.body : [rec.body];
      const pk = PRIMARY_KEYS[table];
      const ignore = rec.prefer.includes("resolution=ignore-duplicates");
      const merge = rec.prefer.includes("resolution=merge-duplicates");
      const conflictCols = get("on_conflict")?.split(",") ?? pk;
      const returned: Row[] = [];
      for (const item of items) {
        const row: Row = { ...item };
        if (table === "plateau_notices" && row.pushed_at === undefined) row.pushed_at = this.nowIso;
        const dup = conflictCols ? rows.find((r) => conflictCols.every((c) => r[c] === row[c])) : undefined;
        if (dup) {
          if (ignore) continue;
          if (merge && get("on_conflict")) {
            Object.assign(dup, row);
            returned.push(dup);
            continue;
          }
          return json(409, { code: "23505", message: "duplicate key value violates unique constraint" });
        }
        rows.push(row);
        returned.push(row);
      }
      if (rec.prefer.includes("return=representation")) {
        return json(201, returned.map((r) => project(r, get("select"))));
      }
      return new Response(null, { status: 201 });
    }

    if (method === "DELETE") {
      const keep = rows.filter((r) => !matches(r, rec.params));
      const gone = rows.length - keep.length;
      this.tables[table] = keep;
      return new Response(null, { status: 204, headers: { "X-Deleted": String(gone) } });
    }

    throw new Error(`fake_postgrest: unsupported method ${method}`);
  };
}
