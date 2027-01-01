// AS7 (OI-708): the sender tells a definite refusal from an answer nobody got, and the boolean version, which eight
// other functions use, is unchanged. The module reads its credentials when it loads, so each case loads its own copy.
import { assertEquals } from "https://deno.land/std@0.224.0/testing/asserts.ts";

const ENV = ["ONESIGNAL_APP_ID", "ONESIGNAL_REST_API_KEY"];
let copy = 0;

async function ask(credentials: boolean, answer: () => Promise<Response>, more: Record<string, unknown> = {}) {
  const before = ENV.map((k) => Deno.env.get(k));
  const realFetch = globalThis.fetch;
  const o = { warn: console.warn, error: console.error };
  const bodies: unknown[] = [];
  for (const k of ENV) credentials ? Deno.env.set(k, "test") : Deno.env.delete(k);
  try {
    const m = await import(`./send_notification.ts?case=${copy++}`);
    console.warn = console.error = () => {};
    globalThis.fetch = ((_url: unknown, init: RequestInit) => {
      bodies.push(JSON.parse(String(init.body)));
      return answer();
    }) as typeof fetch;
    const push = { userId: "u1", title: "T", message: "M", screen: "/train", ...more };
    return [await m.sendPushNotificationDetailed(push), await m.sendPushNotification(push), bodies] as const;
  } finally {
    globalThis.fetch = realFetch;
    Object.assign(console, o);
    ENV.forEach((k, i) => before[i] === undefined ? Deno.env.delete(k) : Deno.env.set(k, before[i]!));
  }
}

for (const [status, want] of [
  [200, "sent"], [201, "sent"], [400, "refused"], [401, "refused"], [404, "refused"], [408, "unknown"],
  [429, "refused"], [500, "unknown"], [502, "unknown"], [504, "unknown"],
] as const) {
  Deno.test(`sendPushNotification: ${status} is ${want}`, async () => {
    const [detailed, plain, bodies] = await ask(true, () => Promise.resolve(new Response("x", { status })));
    assertEquals([detailed, plain], [want, want === "sent"]);
    assertEquals(bodies.length, 2);
    assertEquals(bodies[0], bodies[1]);
    assertEquals(bodies[0], {
      app_id: "test",
      include_aliases: { external_id: ["u1"] },
      target_channel: "push",
      headings: { en: "T" },
      contents: { en: "M" },
      data: { screen: "/train" },
    });
  });
}

Deno.test("sendPushNotification: a request that throws is unknown, and false", async () => {
  const [detailed, plain] = await ask(true, () => Promise.reject(new TypeError("network")));
  assertEquals([detailed, plain], ["unknown", false]);
});

Deno.test("sendPushNotification: without credentials nothing goes out: refused, and false", async () => {
  const [detailed, plain, bodies] = await ask(false, () => Promise.resolve(new Response("x")));
  assertEquals([detailed, plain, bodies], ["refused", false, []]);
});

Deno.test("the place goes with the screen, and a push for the coach says whose chat it belongs in", async () => {
  const ok = () => Promise.resolve(new Response("x"));
  for (const [more, data] of [
    [{ screen: "/home", spot: "log_weight" }, { screen: "/home", spot: "log_weight" }],
    [{ screen: "/ai_coach" }, { screen: "/ai_coach", chat_for: "u1" }],
    [{ screen: "/ai_coach", rank: "SD1" }, { screen: "/ai_coach", rank: "SD1", chat_for: "u1" }],
    [{ screen: undefined }, undefined],
  ] as const) {
    const [, , bodies] = await ask(true, ok, more);
    assertEquals((bodies[0] as { data?: unknown }).data, data);
  }
});
