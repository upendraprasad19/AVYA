// OI-606: the per-user read returns exactly the two scores, by name, against the old three-column function and
// the new two-column one (the job spreads it into its coach_memory upsert, so a third key would fail every user
// once plateau_risk_score is dropped).
import { assertEquals, assertRejects } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import { computeSignalsForUser, type RpcClient } from "./signals.ts";

function client(data: unknown, error: unknown = null): RpcClient & { calls: Array<[string, unknown]> } {
  const calls: Array<[string, unknown]> = [];
  return {
    calls,
    rpc(fn, args) {
      calls.push([fn, args]);
      return Promise.resolve({ data, error });
    },
  };
}

Deno.test("the old three-column row: the two scores by name, nothing else", async () => {
  const c = client([{ dropout_risk_score: 0.42, plateau_risk_score: null, pro_upgrade_probability: 0.33 }]);
  const out = await computeSignalsForUser(c, "u1");
  assertEquals(out, { dropout_risk_score: 0.42, pro_upgrade_probability: 0.33 });
  assertEquals(Object.keys(out).sort(), ["dropout_risk_score", "pro_upgrade_probability"]);
  assertEquals(c.calls, [["compute_coach_signals_for_user", { p_user_id: "u1" }]]);
});

Deno.test("the new two-column row: the same answer", async () => {
  const out = await computeSignalsForUser(client([{ dropout_risk_score: 0.42, pro_upgrade_probability: 0.33 }]), "u1");
  assertEquals(out, { dropout_risk_score: 0.42, pro_upgrade_probability: 0.33 });
});

Deno.test("a row with the columns in another order still reads by name", async () => {
  const out = await computeSignalsForUser(client([{ pro_upgrade_probability: 0.66, dropout_risk_score: 0.1 }]), "u1");
  assertEquals(out, { dropout_risk_score: 0.1, pro_upgrade_probability: 0.66 });
});

Deno.test("no row: two nulls; an rpc error throws", async () => {
  assertEquals(await computeSignalsForUser(client([]), "u1"), { dropout_risk_score: null, pro_upgrade_probability: null });
  assertEquals(await computeSignalsForUser(client(null), "u1"), { dropout_risk_score: null, pro_upgrade_probability: null });
  await assertRejects(() => computeSignalsForUser(client(null, new Error("boom")), "u1"));
});
