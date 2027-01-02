// OI-753: a deletion that did not happen is heard of (plan docs/plans/delete-account-refusal-heard.md).
import { assert, assertEquals, assertStringIncludes } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { codeOf, countsOf, DELETE_REFUSED_ALERT_SOURCE, errorOf, NOT_FINISHED_AFTER_MS, watchDeletion, whereIsUser } from "./refused.ts";

type Row = { source: string; severity: string; summary: string; suggested_action: string; context_json: Record<string, unknown> };
const never = new Promise<never>(() => {});
const wait = (ms: number) => new Promise((r) => setTimeout(r, ms));

/** `alerts` alone: what is asked of it, and what is written. */
function fake(opts: { open?: unknown; insert?: () => PromiseLike<unknown>; update?: () => PromiseLike<unknown> } = {}) {
  const rows: Row[] = [], asked: string[] = [], settled: string[] = [];
  const read: Record<string, unknown> = {};
  for (const m of ["select", "eq", "is", "gte"]) read[m] = (...a: unknown[]) => (asked.push(`${m} ${a.join(" ")}`), read);
  read.limit = (n: number) => {
    asked.push(`limit ${n}`);
    return "open" in opts ? opts.open : Promise.resolve({ data: [], error: null });
  };
  const db = {
    from: (table: string) => {
      asked.push(`from ${table}`);
      return {
        ...read,
        insert: (row: Row) => (rows.push(row), opts.insert ? opts.insert() : Promise.resolve({ error: null })),
        update: (v: Record<string, unknown>) => {
          settled.push(Object.keys(v).join());
          let n = 0;
          // The third filter is the last one: then it is sent.
          const q = { eq: (...a: unknown[]) => (settled.push(a.join(" ")), ++n < 3 ? q : opts.update ? opts.update() : Promise.resolve({ error: null })) };
          return q;
        },
      };
    },
  };
  return { db, rows, asked, settled };
}

/** Runs [f] with console.error caught: its lines. */
async function said(f: () => Promise<void> | void): Promise<string> {
  const old = console.error, lines: string[] = [];
  console.error = (...a: unknown[]) => void lines.push(a.join(" "));
  try {
    await f();
  } finally {
    console.error = old;
  }
  return lines.join("\n");
}

const about = { userId: "u-1", requestId: "r-1" };

Deno.test("refused: one critical alert with the user, the step, what was done, and the error's code, never its message", async () => {
  const { db, rows, asked } = fake();
  const watch = watchDeletion(db, about);
  watch.at("google_play", { subscription: "cancel_failed:sub_1:502" });
  watch.at("account", { files: countsOf({ avatars: 1, errors: ["avatars_list:u-1/x: row of somebody"] }) });
  const line = await said(() => watch.report("refused", { code: "unexpected_failure", status: 500, message: "row of somebody" }));
  assertEquals(rows.length, 1);
  assertEquals(rows[0].source, DELETE_REFUSED_ALERT_SOURCE);
  assertEquals(rows[0].severity, "critical");
  assertEquals(rows[0].context_json, {
    user_id: "u-1", request_id: "r-1", step: "account", subscription: "cancel_failed:sub_1:502",
    files: { avatars: 1, errors: 1 }, how: "refused", code: "unexpected_failure",
  });
  assertEquals(rows[0].summary, "A user asked us to delete their account and it is still there (request r-1)");
  for (const s of ["context_json->>'request_id' = 'r-1'", "Postgres log", "account_delete_billing", "set resolved_at, and take user_id out"]) {
    assertStringIncludes(rows[0].suggested_action, s);
  }
  assertEquals(DELETE_REFUSED_ALERT_SOURCE, "account_delete_refused");
  assert(!JSON.stringify(rows[0]).includes("row of somebody"));
  assert(!rows[0].summary.includes("u-1"), "the summary is what is sent on: no user in it");
  assertEquals(line, "[delete-account] request_id=r-1 refused step=account alert=sent");
  // The look for one that is open: this source, this user, not resolved.
  assertEquals(asked.filter((a) => !a.startsWith("gte ")), [
    "from alerts", "select id", `eq source ${DELETE_REFUSED_ALERT_SOURCE}`, "eq context_json->>user_id u-1", "eq context_json->>how refused", "is resolved_at ", "limit 1", "from alerts",
  ]);
  const since = Date.parse(asked.find((a) => a.startsWith("gte "))!.split(" ")[2]);
  assert(Math.abs(Date.now() - 24 * 3600 * 1000 - since) < 60_000);
});

Deno.test("one that says the same of this user is open: the second is there too, and pages nobody", async () => {
  const { db, rows } = fake({ open: Promise.resolve({ data: [{ id: 1 }], error: null }) });
  assertStringIncludes(await said(() => watchDeletion(db, about).report("fault", null)), "alert=sent_again");
  assertEquals(rows.map((r) => r.severity), ["warn"]);
});

Deno.test("the look for an open one fails, throws or hangs: the alert is written", async () => {
  for (const open of [Promise.resolve({ data: null, error: { code: "57014" } }), Promise.reject(new TypeError("x")), never]) {
    const { db, rows } = fake({ open });
    await said(() => watchDeletion(db, about, { tripMs: 5 }).report("fault", null));
    assertEquals(rows.map((r) => r.severity), ["critical"]);
  }
});

Deno.test("a report that fails, throws or hangs never throws and never holds the answer", async () => {
  for (
    const [insert, end] of [
      [() => Promise.resolve({ error: { code: "42501" } }), "failed:42501"],
      [() => Promise.resolve({ error: {} }), "failed:unknown"],
      [() => Promise.reject(new TypeError("x")), "failed:TypeError"],
      [() => { throw new RangeError("x"); }, "failed:RangeError"],
      [() => never, "failed:timeout"],
    ] as [() => PromiseLike<unknown>, string][]
  ) {
    assertStringIncludes(await said(() => watchDeletion(fake({ insert }).db, about, { tripMs: 5 }).report("fault", null)), `alert=${end}`);
  }
});

Deno.test("once for a request, and nothing once the account is gone", { sanitizeOps: true }, async () => {
  const a = fake(), b = fake();
  await said(async () => {
    const watch = watchDeletion(a.db, about);
    await Promise.all([watch.report("refused", null), watch.report("fault", null)]);
    await watch.report("fault", null);
    await watch.gone("cancel_failed:sub_1:502", null);
    // With its 140 seconds: a clock left running is a leak that `sanitizeOps` reports.
    const done = watchDeletion(b.db, about);
    await done.gone("no_active_sub", { avatars: 2, errors: [] });
    await done.report("fault", null);
    await done.gone("lookup_failed", null);
  });
  assertEquals([a.rows.length, b.rows.length], [1, 0]);
  assertEquals(b.settled, [], "nothing was late: nothing to settle");
});

Deno.test("neither an end nor a fault: heard of before the app and the gateway give up, without a claim", async () => {
  assertEquals(NOT_FINISHED_AFTER_MS, 140_000, "two requests of three seconds fit in before 150, and a slow deletion before it");
  const { db, rows } = fake();
  const watch = watchDeletion(db, about, { afterMs: 5 });
  watch.at("files");
  await said(async () => {
    await wait(30);
    // What it came to is told as well.
    watch.at("account");
    await watch.report("refused", { code: "unexpected_failure" });
  });
  assertEquals(rows.map((r) => [r.context_json.how, r.context_json.step, r.context_json.code]), [
    ["not_finished", "files", "unknown"], ["refused", "account", "unexpected_failure"],
  ]);
  assertStringIncludes(rows[0].summary, "may be gone or not");
});

Deno.test("an end after the late alert: it waits for that alert, settles it, and only its own", async () => {
  let written = false, writtenFirst = false;
  const { db, rows, settled } = fake({ insert: () => wait(20).then(() => (written = true, { error: null })), update: () => (writtenFirst = written, Promise.resolve({ error: null })) });
  const watch = watchDeletion(db, about, { afterMs: 5 });
  await said(async () => {
    await wait(12);
    await watch.gone("cancelled", { errors: [] });
  });
  assertEquals(rows.length, 1);
  assert(writtenFirst, "an alert that is not there yet cannot be settled");
  assertEquals(settled, ["resolved_at", `source ${DELETE_REFUSED_ALERT_SOURCE}`, "context_json->>request_id r-1", "context_json->>how not_finished"]);
});

Deno.test("the late alert cannot be settled: said, and nothing is thrown or held", async () => {
  for (const [update, code] of [[() => Promise.resolve({ error: { code: "42501" } }), "42501"], [() => never, "timeout"], [() => Promise.reject(new TypeError("x")), "TypeError"]] as [() => PromiseLike<unknown>, string][]) {
    const watch = watchDeletion(fake({ update }).db, about, { afterMs: 1, tripMs: 5 });
    assertStringIncludes(await said(async () => (await wait(8), await watch.gone("cancelled", null))), `not_finished stays open code=${code}`);
  }
});

Deno.test("gone, with a subscription that may run on or files that are left: heard of", async () => {
  for (const [razorpay, files, alerts] of [
    ["cancelled", { avatars: 3, errors: [] }, 0], ["no_active_sub", null, 0],
    ["cancel_failed:sub_1:502", { errors: [] }, 1], ["lookup_failed", { errors: [] }, 1], ["cancelled", { errors: ["u-1/a.jpg: no"] }, 1],
  ] as [string, unknown, number][]) {
    const { db, rows } = fake();
    const watch = watchDeletion(db, about);
    watch.at("account", { subscription: razorpay, files: countsOf(files) });
    await said(() => watch.gone(razorpay, files));
    assertEquals(rows.length, alerts, razorpay);
    if (alerts) {
      assertEquals([rows[0].severity, rows[0].context_json.how, rows[0].context_json.subscription], ["critical", "left_behind", razorpay]);
      assertStringIncludes(rows[0].summary, "is deleted");
      assert(!JSON.stringify(rows[0]).includes("a.jpg"));
    }
  }
});

Deno.test("errorOf: what the call says, what it throws, and a rejection without a reason", async () => {
  const e = { code: "x" };
  assertEquals(await errorOf(() => Promise.resolve({ error: null })), null);
  assertEquals(await errorOf(() => Promise.resolve({ error: e })), e);
  assertEquals(await errorOf(() => Promise.reject(e)), e);
  for (const nothing of [undefined, null]) assert(await errorOf(() => Promise.reject(nothing)) instanceof Error);
});

Deno.test("the code: the error's own, else its status, else its name, else unknown; cut at 60", () => {
  assertEquals(codeOf({ code: "", status: 502, name: "AuthRetryableFetchError" }), "502");
  assertEquals(codeOf({ status: 0, name: "AuthRetryableFetchError" }), "AuthRetryableFetchError");
  assertEquals(codeOf(new TypeError("secret")), "TypeError");
  assertEquals(codeOf(null), "unknown");
  assertEquals(codeOf("text"), "unknown");
  assertEquals(codeOf({ code: "x".repeat(200) }).length, 60);
});

Deno.test("whereIsUser: gone only when the sign-in service says so, there only after its own no", async () => {
  // As the installed client gives it (tried with supabase-js 2.39.3): the name says nothing.
  const no = { status: 500, name: "AuthRetryableFetchError" };
  const answer = (error: { status?: number; code?: string } | null) => () => Promise.resolve({ error });
  assertEquals(await whereIsUser(no, answer({ status: 404, code: "user_not_found" })), "gone");
  for (const own of [no, { status: 403 }, { status: 400 }]) assertEquals(await whereIsUser(own, answer(null)), "there");
  // No answer of the service: the deletion may still go through.
  for (const lost of [{ status: 0, name: "AuthRetryableFetchError" }, { status: 502 }, { status: 504 }, { status: 522 }, new TypeError("x"), null]) {
    assertEquals(await whereIsUser(lost, answer(null)), "unknown");
    assertEquals(await whereIsUser(lost, answer({ status: 404, code: "user_not_found" })), "gone");
  }
  // A gateway without a route answers 404 too.
  for (const e of [{ status: 404 }, { status: 404, code: "x" }, { status: 500 }]) assertEquals(await whereIsUser(no, answer(e)), "unknown");
  assertEquals(await whereIsUser(no, () => Promise.reject(new TypeError("x"))), "unknown");
  assertEquals(await whereIsUser(no, () => never, 5), "unknown");
});

Deno.test("a refusal after the late alert: waits for it, is told, then settles it; one that could not be told leaves it open", async () => {
  for (const [second, settles, open] of [[{ error: null }, true, []], [{ error: null }, true, [{ id: "a" }]], [{ error: { code: "42501" } }, false, []]] as [unknown, boolean, unknown[]][]) {
    const course: string[] = [];
    let n = 0;
    const { db } = fake({
      open: Promise.resolve({ data: open, error: null }),
      insert: () => { const i = ++n; course.push(`begin ${i}`); return wait(20).then(() => (course.push(`end ${i}`), i === 1 ? { error: null } : second)); },
      update: () => (course.push("settled"), Promise.resolve({ error: null })),
    });
    const watch = watchDeletion(db, about, { afterMs: 5 });
    await said(async () => (await wait(12), await watch.report("refused", null)));
    assertEquals(course, ["begin 1", "end 1", "begin 2", "end 2", ...(settles ? ["settled"] : [])]);
  }
});

Deno.test("index.ts: from the confirmation until the account is gone, and not a line longer (source)", async () => {
  const src = (await Deno.readTextFile(new URL("./index.ts", import.meta.url))).replace(/^\s*\/\/.*$/gm, "").replace(/\s+/g, " ");
  const at = (s: string) => { assertEquals(src.split(s).length - 1, 1, s); return src.indexOf(s); };
  const order = [
    at("let watch: "),
    at('"confirmation_token_mismatch", requestId);'),
    at('watch = watchDeletion(admin, { userId, requestId }); watch.at("billing");'),
    at("await stopBilling(userId, () => readBillingFacts(admin, userId), billingDeps);"),
    at('watch.kept(); await alertBilling(admin, "kept",'),
    at("const job = await queueBillingStop(admin, userId, {"),
    at('watch.at("push", states);'),
    at('watch.at("files");'),
    at("await purgeUserStorage("),
    at('watch.at("account", { files: countsOf(purgeStats) });'),
    at("const delErr = await errorOf(() => admin.auth.admin.deleteUser(userId)); if (delErr) {"),
    at("const user = await whereIsUser(delErr, () => admin.auth.admin.getUserById(userId));"),
    at('if (user !== "gone") { const refused = user === "there"; await watch.report(refused ? "refused" : "fault", delErr); ' +
      'return jsonError(500, refused ? "auth_delete_failed" : "internal_error", requestId); } }'),
    at("const settled = Promise.all([watch.gone(razorpayStatus, purgeStats), settleKeptAlert(admin, userId)]);"),
    at("const customerGone = playSettled && await deletePlayCustomer(userId, {"),
    at("if (job) await dropBillingStop(admin, userId, job);"),
    at('.from("account_deletion_log")'),
    at("await settled; return new Response("),
    at('await watch?.report("fault", err); return jsonError(500, "internal_error", requestId);'),
  ];
  assertEquals(order, [...order].sort((a, b) => a - b));
});

Deno.test("kept: the user was told and nothing is erased; no alert of a refusal, none of a long run", async () => {
  const { db, rows } = fake();
  const watch = watchDeletion(db, about, { afterMs: 5 });
  watch.kept();
  await wait(12);
  await watch.report("fault", null);
  await watch.gone("cancel_failed:x", null);
  assertEquals(rows, []);
});
