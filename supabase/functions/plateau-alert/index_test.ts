// OI-538 Landing 4d-i (diagnose 65d0a1): plateau-alert sends nothing until Landing 4d-iii rebuilds it on the app's
// e1RM plateau scan. Structural pins: a file with no database client, no query, no push sender and no network call
// cannot read a score or send a push, whatever a stored value says (hermes HD F2 / HA F5: pins on one query chain
// could not rule out a second read). The cron auth gate and the cron telemetry stay.

import { assert } from "https://deno.land/std@0.224.0/testing/asserts.ts";

const src = await Deno.readTextFile(new URL("./index.ts", import.meta.url));
// Code only: the header comment names what the job used to do.
const code = src
  .replace(/\/\*[\s\S]*?\*\//g, "")
  .split("\n")
  .filter((l) => !/^\s*\/\//.test(l))
  .join("\n");

Deno.test("plateau-alert has no client, no read, no push and no network call", () => {
  for (const banned of [
    "createClient",
    "supabase-js",
    ".from(",
    ".rpc(",
    "send_notification",
    "sendPush",
    "onesignal",
    "fetch(",
    "paged_fetch",
    "plateau_risk",
    "geminiChat(",
  ]) {
    assert(!code.toLowerCase().includes(banned.toLowerCase()), `plateau-alert/index.ts contains ${banned}`);
  }
  // Every import is one of the two the quiet run needs.
  const imports = [...code.matchAll(/from\s+"([^"]+)"/g)].map((m) => m[1]).sort();
  assert(
    JSON.stringify(imports) === JSON.stringify(["../_shared/cron_auth.ts", "../_shared/cron_telemetry.ts"]),
    `unexpected imports: ${imports.join(", ")}`,
  );
});

Deno.test("plateau-alert keeps the cron auth gate and answers sent 0", () => {
  assert(code.includes("if (!await isAuthorizedCronCall(req))"), "the cron auth gate is gone");
  assert(code.includes('logCronStart("plateau-alert")'), "the cron telemetry start is gone");
  assert(code.includes('logCronEnd(logId, "success"'), "the cron telemetry end is gone");
  assert(code.includes("sent: 0"), "the answer no longer says sent: 0");
  assert(code.includes('logCronEnd(logId, "failed"'), "the failed telemetry row is gone");
  assert(!/request_id[^\n]*err\b[^\n]*JSON|JSON\.stringify\(err/.test(code), "the error reaches the response body");
});
