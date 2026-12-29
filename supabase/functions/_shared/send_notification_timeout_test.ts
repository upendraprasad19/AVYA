// First month 2a-2: a push that gets no answer in time is given up, and reads `unknown` (it may have been taken).
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";

Deno.test("sendPushNotificationDetailed: timeoutMs ends a hung request as unknown; without it no signal is sent", async () => {
  const key = "ONESIGNAL_APP_ID", key2 = "ONESIGNAL_REST_API_KEY";
  const was = [Deno.env.get(key), Deno.env.get(key2)];
  const fetchWas = globalThis.fetch, errorWas = console.error;
  Deno.env.set(key, "test-app");
  Deno.env.set(key2, "test-key");
  console.error = () => {};
  try {
    // The credentials are read when the module loads.
    const { sendPushNotificationDetailed: send } = await import("./send_notification.ts?timeout-test");
    const signals: unknown[] = [];
    globalThis.fetch = ((_url: unknown, init: RequestInit) => {
      signals.push(init.signal);
      return init.signal
        ? new Promise((_, reject) => init.signal!.addEventListener("abort", () => reject(init.signal!.reason)))
        : Promise.resolve(new Response("{}", { status: 200 }));
    }) as typeof fetch;
    const push = { userId: "u", title: "t", message: "m" };
    assertEquals(await send({ ...push, timeoutMs: 20 }), "unknown");
    assertEquals(await send(push), "sent");
    assertEquals(signals[1], undefined);
  } finally {
    globalThis.fetch = fetchWas;
    console.error = errorWas;
    for (const [i, k] of [key, key2].entries()) was[i] === undefined ? Deno.env.delete(k) : Deno.env.set(k, was[i]!);
  }
});
