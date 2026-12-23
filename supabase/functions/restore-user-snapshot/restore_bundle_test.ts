// Behaviour of restore_bundle.ts (scale phase 4a-1): what it asks, and which of its three answers it gives.
// That the database function returns the same rows as the reads is proven on a real database by
// scripts/ci/restore_bundle_check.py.
//
// Run: deno test --no-check --allow-all --node-modules-dir=none supabase/functions/restore-user-snapshot/

import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { askForBundle, bundleBody, isDatabaseTrouble, SHORTEST_BUNDLE } from "./restore_bundle.ts";

const TABLES = JSON.stringify({ user_profile: [{ city: "पुणे 😀" }], filler: "x".repeat(SHORTEST_BUNDLE) });

function ask(answer: () => Promise<Response> | Response, over: Record<string, unknown> = {}) {
  const calls: { url: string; init: RequestInit }[] = [];
  const fetchFn = ((url: string, init: RequestInit) => {
    calls.push({ url, init });
    return Promise.resolve().then(answer);
  }) as unknown as typeof fetch;
  const got = askForBundle({ url: "https://db.test", anonKey: "ANON", token: "USER", lever: undefined, fetchFn, ...over });
  return got.then((answer) => ({ answer, calls }));
}
const say = (status: number, body: unknown) => () =>
  new Response(typeof body === "string" ? body : JSON.stringify(body), { status });

Deno.test("asks once, with the caller's token and never with the service key", async () => {
  const { answer, calls } = await ask(say(200, TABLES));
  assertEquals(answer.kind, "bundle");
  assertEquals(calls.length, 1);
  assertEquals(calls[0].url, "https://db.test/rest/v1/rpc/restore_bundle");
  assertEquals(calls[0].init.method, "POST");
  assertEquals(calls[0].init.body, "{}");
  const h = calls[0].init.headers as Record<string, string>;
  assertEquals([h["apikey"], h["Authorization"]], ["ANON", "Bearer USER"]);
  assert(calls[0].init.signal instanceof AbortSignal);
});

Deno.test("the body has the three keys of the reads path, and the rows as they came", async () => {
  const { answer } = await ask(say(200, TABLES));
  assert(answer.kind === "bundle");
  const text = await new Response(bundleBody(1, "2026-12-23T00:00:00.000Z", answer.tables)).text();
  assertEquals(JSON.parse(text), {
    schema_version: 1,
    generated_at: "2026-12-23T00:00:00.000Z",
    tables: JSON.parse(TABLES),
  });
  assertEquals(Object.keys(JSON.parse(text)), ["schema_version", "generated_at", "tables"]);
});

Deno.test("switched off, or no key: the reads, and nothing is asked", async () => {
  for (const [over, reason] of [[{ lever: "off" }, "switched_off"], [{ anonKey: undefined }, "no_key"], [{ anonKey: "" }, "no_key"]] as const) {
    const { answer, calls } = await ask(say(200, TABLES), over);
    assertEquals(answer, { kind: "reads", reason });
    assertEquals(calls.length, 0);
  }
  // Only exactly `off` switches it off.
  for (const lever of ["", "on", "OFF", "false"]) assertEquals((await ask(say(200, TABLES), { lever })).answer.kind, "bundle");
});

Deno.test("no usable function: the reads", async () => {
  const cases: [number, unknown, string][] = [
    [404, { code: "PGRST202", message: "not found" }, "status_404_PGRST202"],
    [403, { code: "42501" }, "status_403_42501"],
    [401, { code: "PGRST301" }, "status_401_PGRST301"],
    [400, { code: "42703", message: "column does not exist" }, "status_400_42703"],
    [500, { code: "XX000" }, "status_500_XX000"],
    [500, { code: "54000" }, "status_500_54000"],
    // The time limit of one statement: a user with much data must still get a reload.
    [500, { code: "57014", message: "canceling statement due to statement timeout" }, "status_500_57014"],
    [504, { code: "57014" }, "status_504_57014"],
    [500, "not json", "status_500"],
    [400, { code: "a secret, not a code" }, "status_400"],
    [200, { too_large: true }, "too_large"],
    [200, "null", "not_a_bundle"],
    [200, "[" + TABLES + "]", "not_a_bundle"],
    [200, TABLES.slice(0, -1), "not_a_bundle"],
    [200, "", "not_a_bundle"],
  ];
  for (const [status, body, reason] of cases) assertEquals((await ask(say(status, body))).answer, { kind: "reads", reason });
});

Deno.test("the database is in trouble: busy, so the caller does not add 60 requests", async () => {
  const cases: [number, unknown, string][] = [
    [500, { code: "57P01", message: "terminating connection due to administrator command" }, "status_500_57P01"],
    [503, { code: "53300" }, "status_503_53300"],
    [500, { code: "53200" }, "status_500_53200"],
    [503, { code: "PGRST002" }, "status_503_PGRST002"],
    [504, { code: "PGRST003" }, "status_504_PGRST003"],
    [502, "<html>bad gateway</html>", "status_502"],
    [522, "", "status_522"],
  ];
  for (const [status, body, reason] of cases) assertEquals((await ask(say(status, body))).answer, { kind: "busy", reason });
  assertEquals((await ask(() => Promise.reject(new TypeError("connection refused")))).answer, { kind: "busy", reason: "TypeError" });
});

Deno.test("a connection that hangs ends at the limit, also when only the body hangs", async () => {
  const hang = (_: string, init: RequestInit) =>
    new Promise<Response>((_ok, fail) => init.signal!.addEventListener("abort", () => fail(init.signal!.reason)));
  const { answer } = await ask(say(200, ""), { fetchFn: hang as unknown as typeof fetch, timeoutMs: 20 });
  assertEquals(answer, { kind: "busy", reason: "TimeoutError" });

  const server = Deno.serve({ port: 0, onListen: () => {} }, () =>
    new Response(new ReadableStream({ start: (c) => c.enqueue(new TextEncoder().encode("{")) })));
  try {
    const slow = await askForBundle({
      url: `http://127.0.0.1:${(server.addr as Deno.NetAddr).port}`, anonKey: "K", token: "T", lever: undefined, timeoutMs: 200,
    });
    assertEquals(slow, { kind: "busy", reason: "TimeoutError" });
  } finally {
    await server.shutdown().catch(() => {});
  }
});

Deno.test("isDatabaseTrouble", () => {
  assert(isDatabaseTrouble(500, "57P03") && isDatabaseTrouble(503, "") && isDatabaseTrouble(500, "PGRST001"));
  assert(!isDatabaseTrouble(500, "57014") && !isDatabaseTrouble(500, "") && !isDatabaseTrouble(404, "PGRST202") && !isDatabaseTrouble(400, "P0001"));
});
