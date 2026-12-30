// Behavioural proof of `aiAccessFor`: the four answers, and that a PRO account asks for no date.
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { aiAccessFor, freeAiEnded } from "./ai_access.ts";

const UID = "11111111-2222-3333-4444-555555555555";
const END = "2027-01-24T18:30:00+00:00";
const at = (iso: string) => new Date(iso);

type Reply = { data: unknown; error: unknown };

function stub(o: { subs?: Reply; end?: Reply | (() => never) }) {
  const asked: unknown[] = [];
  const reply = (r: Reply) => {
    const q: Record<string, unknown> = {};
    for (const m of ["select", "eq", "gt"]) q[m] = () => q;
    q.limit = () => Promise.resolve(r);
    return q;
  };
  return {
    asked,
    from: (t: string) => {
      if (t === "subscriptions") return reply(o.subs ?? { data: [], error: null });
      throw new Error(`unexpected table ${t}`);
    },
    rpc: (name: string, args: unknown) => {
      asked.push([name, args]);
      if (typeof o.end === "function") o.end();
      return Promise.resolve(o.end ?? { data: END, error: null });
    },
  };
}

Deno.test("a free account: open until the end, ended from that moment", async () => {
  const c = stub({});
  assertEquals(await aiAccessFor(c, UID, at("2027-01-24T18:29:59Z")), "open");
  assertEquals(await aiAccessFor(c, UID, at("2027-01-24T18:30:00Z")), "ended");
  assertEquals(c.asked[0], ["free_ai_ends_at", { p_uid: UID }]);
});

Deno.test("PRO, also with two active rows: never asks for a date", async () => {
  const c = stub({ subs: { data: [{ user_id: UID }, { user_id: UID }], error: null } });
  assertEquals(await aiAccessFor(c, UID, at("2030-01-01T00:00:00Z")), "pro");
  assertEquals(c.asked, []);
});

Deno.test("no date (also what the database answers while the stop is off): open", async () => {
  assertEquals(await aiAccessFor(stub({ end: { data: null, error: null } }), UID), "open");
});

Deno.test("any read that fails: unknown", async () => {
  const bad = { data: null, error: { code: "57014" } };
  const late = at("2030-01-01T00:00:00Z");
  assertEquals(await aiAccessFor(stub({ subs: bad }), UID, late), "unknown");
  assertEquals(await aiAccessFor(stub({ end: bad }), UID, late), "unknown");
  assertEquals(await aiAccessFor(stub({ end: { data: "soon", error: null } }), UID, late), "unknown");
  assertEquals(await aiAccessFor(stub({ end: { data: 1, error: null } }), UID, late), "unknown");
  assertEquals(await aiAccessFor(stub({ end: { data: undefined, error: null } }), UID, late), "unknown");
  assertEquals(await aiAccessFor(stub({ end: () => { throw new TypeError("net"); } }), UID, late), "unknown");
});

Deno.test("freeAiEnded: true for an ended account alone; a failed read is not an end", async () => {
  const late = at("2030-01-01T00:00:00Z");
  assertEquals(await freeAiEnded(stub({}), UID, late), true);
  assertEquals(await freeAiEnded(stub({}), UID, at("2027-01-01T00:00:00Z")), false);
  assertEquals(await freeAiEnded(stub({ subs: { data: [{ user_id: UID }], error: null } }), UID, late), false);
  assertEquals(await freeAiEnded(stub({ end: { data: null, error: { code: "57014" } } }), UID, late), false);
});
