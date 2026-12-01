// OI-553: the Cart Auditor reply in the shape the app's screen reads.
// Run: deno test --no-check --allow-all --node-modules-dir=none supabase/functions/_shared/cart_reply_test.ts

import {
  assert,
  assertEquals,
  assertNotEquals,
  assertStringIncludes,
} from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  CART_MAX_ITEMS,
  CART_MAX_SWAPS,
  CART_PROMPT_NEW,
  cartBodyFor,
  cartPromptFor,
  isCartReplyShapeRuleDisabled,
  normalizeCartReply,
} from "./cart_reply.ts";
import { CART_PROMPT_OLD } from "./cart_reply_legacy.ts";

const here = new URL(".", import.meta.url).pathname;
const golden = JSON.parse(await Deno.readTextFile(`${here}testdata/cart_prompt_pre_oi553.json`));
const fixture = JSON.parse(await Deno.readTextFile(`${here}testdata/cart_reply_fixture.json`));

// deno-lint-ignore no-explicit-any
const norm = (x: unknown) => normalizeCartReply(x) as any;

Deno.test("OFF: the prompt is the pre-OI-553 prompt byte for byte, the body the reply as given", () => {
  assertEquals(CART_PROMPT_OLD, golden.cart_prompt_old);
  assertEquals(cartPromptFor(false), golden.cart_prompt_old);
  const reply = { items: [{ name: "x", is_healthy: true }], summary: { health_score: 70 } };
  assertEquals(cartBodyFor(false, reply), JSON.stringify(reply));
});

Deno.test("ON: the prompt asks for every key the screen reads and none of the old ones", () => {
  assertEquals(cartPromptFor(true), CART_PROMPT_NEW);
  assertNotEquals(CART_PROMPT_NEW, CART_PROMPT_OLD);
  for (const k of ['"items"', '"name"', '"verdict"', '"health_score"', '"swap_suggestions"', '"from"', '"to"', '"reason"']) {
    assertStringIncludes(CART_PROMPT_NEW, k);
  }
  for (const old of ["is_healthy", "summary", "calories_per_serving", "top_suggestion"]) {
    assert(!CART_PROMPT_NEW.includes(old), old);
  }
  assertStringIncludes(CART_PROMPT_NEW, '"good"');
  assertStringIncludes(CART_PROMPT_NEW, '"swap"');
  assertEquals(cartBodyFor(true, fixture.model_new), JSON.stringify(fixture.expected_new));
});

Deno.test("the shared fixture equals what the normaliser produces (both shapes)", () => {
  assertEquals(norm(fixture.model_new), fixture.expected_new);
  assertEquals(norm(fixture.model_old), fixture.expected_old);
});

Deno.test("an old-shape reply: is_healthy -> verdict, summary.health_score -> top level, keys kept", () => {
  const out = norm({
    items: [{ name: "A", is_healthy: true }, { name: "B", is_healthy: false }, { name: "C" }],
    summary: { health_score: 71.4, top_suggestion: "free text" },
  });
  assertEquals(out.items.map((i: { verdict: string }) => i.verdict), ["good", "swap", "swap"]);
  assertEquals(out.health_score, 71);
  assertEquals(out.summary.top_suggestion, "free text"); // kept, not converted (D-1)
  assertEquals(out.swap_suggestions, []);
});

Deno.test("verdict: the item's own good / swap wins over is_healthy, any case, trimmed", () => {
  const out = norm({
    items: [
      { name: "A", verdict: " GOOD ", is_healthy: false },
      { name: "B", verdict: "Swap", is_healthy: true },
      { name: "C", verdict: "great", is_healthy: true },
      { name: "D", verdict: "great" },
      { name: "E", is_healthy: "true" },
    ],
  });
  assertEquals(out.items.map((i: { verdict: string }) => i.verdict), ["good", "swap", "good", "swap", "swap"]);
});

Deno.test("names: trimmed text, a number as its text, else Unknown", () => {
  const out = norm({ items: [{ name: "  Ghee " }, { name: 7 }, { name: "   " }, { name: null }, {}] });
  assertEquals(out.items.map((i: { name: string }) => i.name), ["Ghee", "7", "Unknown", "Unknown", "Unknown"]);
});

Deno.test("items: non-objects dropped, non-array -> [], capped", () => {
  assertEquals(norm({ items: [1, "x", null, [], { name: "ok" }] }).items.length, 1);
  assertEquals(norm({ items: "nope" }).items, []);
  assertEquals(norm({}).items, []);
  const many = Array.from({ length: 100 }, (_, i) => ({ name: `i${i}` }));
  assertEquals(norm({ items: many }).items.length, CART_MAX_ITEMS);
});

Deno.test("health_score: number or numeric text, rounded and clamped; none -> no key", () => {
  assertEquals(norm({ health_score: 150 }).health_score, 100);
  assertEquals(norm({ health_score: -5 }).health_score, 0);
  assertEquals(norm({ health_score: 64.5 }).health_score, 65);
  assertEquals(norm({ health_score: " 40 " }).health_score, 40);
  assertEquals(norm({ health_score: "-3" }).health_score, 0);
  assertEquals(norm({ health_score: "high" }).health_score, undefined);
  assert(!("health_score" in norm({ health_score: "high" })));
  assert(!("health_score" in norm({ health_score: NaN })));
  assert(!("health_score" in norm({ health_score: null, summary: null })));
  assert(!("health_score" in norm({ summary: "80" })));
  assert(!("health_score" in norm({ summary: [80] })));
  assertEquals(norm({ health_score: "x", summary: { health_score: "55" } }).health_score, 55);
  assertEquals(norm({ health_score: 30, summary: { health_score: 90 } }).health_score, 30);
});

Deno.test("swap_suggestions: from and to non-blank, reason text or empty, exact keys, at most 5", () => {
  const out = norm({
    swap_suggestions: [
      { from: " Soda ", to: " Buttermilk ", reason: " less sugar ", extra: 1 },
      { from: "", to: "x" },
      { from: "a", to: "   " },
      { from: "a", to: 3 },
      { from: "Chips", to: "Makhana", reason: 4 },
      "text",
      null,
    ],
  });
  assertEquals(out.swap_suggestions, [
    { from: "Soda", to: "Buttermilk", reason: "less sugar" },
    { from: "Chips", to: "Makhana", reason: "" },
  ]);
  const many = Array.from({ length: 9 }, (_, i) => ({ from: `f${i}`, to: `t${i}`, reason: "r" }));
  assertEquals(norm({ swap_suggestions: many }).swap_suggestions.length, CART_MAX_SWAPS);
  assertEquals(norm({ swap_suggestions: {} }).swap_suggestions, []);
});

Deno.test("a reply that is not a plain object is returned as given; the input is not mutated", () => {
  for (const v of [null, 3, "x", [1, 2], true]) assertEquals(normalizeCartReply(v), v);
  const input = { items: [{ name: " a ", is_healthy: true }], summary: { health_score: "70" } };
  const before = JSON.stringify(input);
  norm(input);
  assertEquals(JSON.stringify(input), before);
});

Deno.test("output invariant over adversarial replies (what the screen casts)", () => {
  const cases: unknown[] = [
    {},
    { items: null, health_score: null, swap_suggestions: null },
    { items: [null, {}, { name: {}, verdict: 3 }], health_score: {}, swap_suggestions: [{}] },
    { items: [{ name: "a", verdict: ["good"] }], health_score: "1e3", summary: { health_score: Infinity } },
    { items: Array.from({ length: 100 }, () => ({ name: 1 })), swap_suggestions: Array(20).fill({ from: "a", to: "b" }) },
    { summary: { health_score: "77.5" } },
  ];
  for (const c of cases) {
    const out = norm(c);
    assert(Array.isArray(out.items));
    for (const i of out.items) {
      assertEquals(typeof i.name, "string");
      assert(i.verdict === "good" || i.verdict === "swap");
    }
    assert(out.items.length <= CART_MAX_ITEMS);
    if ("health_score" in out) {
      assert(Number.isFinite(out.health_score) && out.health_score >= 0 && out.health_score <= 100);
    }
    assert(Array.isArray(out.swap_suggestions) && out.swap_suggestions.length <= CART_MAX_SWAPS);
    for (const s of out.swap_suggestions) {
      assertEquals(Object.keys(s).sort(), ["from", "reason", "to"]);
      for (const k of ["from", "to", "reason"]) assertEquals(typeof s[k], "string");
    }
  }
});

Deno.test("the switch is exactly \"true\"", () => {
  const prev = Deno.env.get("DISABLE_CART_REPLY_SHAPE_RULE");
  try {
    Deno.env.delete("DISABLE_CART_REPLY_SHAPE_RULE");
    assertEquals(isCartReplyShapeRuleDisabled(), false);
    for (const v of ["1", "TRUE", "yes", "true "]) {
      Deno.env.set("DISABLE_CART_REPLY_SHAPE_RULE", v);
      assertEquals(isCartReplyShapeRuleDisabled(), false, v);
    }
    Deno.env.set("DISABLE_CART_REPLY_SHAPE_RULE", "true");
    assertEquals(isCartReplyShapeRuleDisabled(), true);
  } finally {
    if (prev === undefined) Deno.env.delete("DISABLE_CART_REPLY_SHAPE_RULE");
    else Deno.env.set("DISABLE_CART_REPLY_SHAPE_RULE", prev);
  }
});

Deno.test("cart_reply_legacy.ts is imported only by cart_reply.ts", async () => {
  const root = new URL("../", import.meta.url).pathname;
  const importers: string[] = [];
  for await (const f of walk(root)) {
    if (!f.endsWith(".ts") || f.endsWith("cart_reply_legacy.ts")) continue;
    if (f.endsWith("_test.ts") || f.includes("/testdata/")) continue;
    const src = await Deno.readTextFile(f);
    if (/from\s+["'][^"']*cart_reply_legacy\.ts["']/.test(src)) importers.push(f.slice(root.length));
  }
  assertEquals(importers, ["_shared/cart_reply.ts"]);
});

Deno.test("ai-proxy's cart branch reads the switch once and passes it to the prompt and the body", async () => {
  const src = await Deno.readTextFile(new URL("../ai-proxy/index.ts", import.meta.url));
  const start = src.indexOf('if (type === "cart_auditor" && body.image) {');
  assert(start >= 0);
  const end = src.indexOf("// ── Prediction handler", start);
  const branch = src.slice(start, end);
  assertEquals(src.split("isCartReplyShapeRuleDisabled(").length - 1, 1);
  assertStringIncludes(branch, "const cartShapeOn = !isCartReplyShapeRuleDisabled();");
  assertStringIncludes(branch, "cartPromptFor(cartShapeOn)");
  assertStringIncludes(branch, "cartBodyFor(cartShapeOn, parsed)");
  assertStringIncludes(branch, "return new Response(cartBody, {");
  // The body is built before the success stamp.
  assert(branch.indexOf("cartBodyFor(") < branch.indexOf('"success", tokensUsed'));
});

async function* walk(dir: string): AsyncGenerator<string> {
  for await (const e of Deno.readDir(dir)) {
    const p = `${dir}${e.name}`;
    if (e.isDirectory) {
      if (e.name === "node_modules") continue;
      yield* walk(`${p}/`);
    } else yield p;
  }
}
