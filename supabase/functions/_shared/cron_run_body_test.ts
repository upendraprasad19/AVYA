// OI-538 Landing 4a hermes fold H-4: only an empty body, `{}` or `{"dry_run": <boolean>}` is accepted.
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { parseCronRunBody, readCronRunBody } from "./cron_run_body.ts";

Deno.test("accepted: empty, whitespace, {}, dry_run true / false", () => {
  assertEquals(parseCronRunBody(""), { ok: true, dryRun: false, keys: "<none>" });
  assertEquals(parseCronRunBody(" \n"), { ok: true, dryRun: false, keys: "<none>" });
  assertEquals(parseCronRunBody("{}"), { ok: true, dryRun: false, keys: "<none>" });
  assertEquals(parseCronRunBody('{"dry_run": true}'), { ok: true, dryRun: true, keys: "dry_run" });
  assertEquals(parseCronRunBody('{"dry_run": false}'), { ok: true, dryRun: false, keys: "dry_run" });
});

Deno.test("refused: not JSON, not an object, a non-boolean dry_run, any other key", () => {
  for (const [text, keys] of [
    ["nope", "<unparseable>"],
    ["null", "<none>"],
    ["[]", "<none>"],
    ["[{\"dry_run\": true}]", "<none>"],
    ['"x"', "<none>"],
    ["1", "<none>"],
    ['{"dry_run": "true"}', "dry_run"],
    ['{"dry_run": 1}', "dry_run"],
    ['{"dry_run": null}', "dry_run"],
    ['{"dryrun": true}', "dryrun"],
    ['{"dry_run": true, "force": 1}', "dry_run,force"],
  ] as const) {
    assertEquals(parseCronRunBody(text), { ok: false, keys }, text);
  }
});

Deno.test("the logged key list is bounded and stripped", () => {
  const many = Object.fromEntries(Array.from({ length: 12 }, (_, i) => [`k${i}`, 1]));
  assertEquals(parseCronRunBody(JSON.stringify(many)).keys, "k0,k1,k2,k3,k4,k5,k6,k7,k8,k9");
  const odd = parseCronRunBody(JSON.stringify({ ["a\nb<script>" + "x".repeat(50)]: 1 })).keys;
  assertEquals(odd, "a?b?script?" + "x".repeat(21));
  assertEquals(odd.length, 32);
});

Deno.test("an unreadable body is refused", async () => {
  const req = new Request("https://x.test", { method: "POST", body: "{}" });
  await req.text();
  assertEquals(await readCronRunBody(req), { ok: false, keys: "<unreadable>" });
});
