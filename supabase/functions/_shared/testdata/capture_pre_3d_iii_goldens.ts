// OI-538 Landing 3d-iii: captures the OFF goldens BEFORE the first text edit.
// Run once at the base commit (it was run at db5ca20c):
//   ~/.deno/bin/deno run --allow-all --node-modules-dir=none \
//     supabase/functions/_shared/testdata/capture_pre_3d_iii_goldens.ts <base-sha>
// Writes _shared/testdata/parity_texts_pre_3d_iii.json:
//   - manual: captainManual() under the 8 combinations of the three existing
//     switches (food type, diet strategy, diet supplements);
//   - anti_fabrication: ai-proxy's literal, sliced byte for byte from
//     `git show <base>:supabase/functions/ai-proxy/index.ts`;
//   - declarations: toolToFunctionDeclaration of every tool after
//     applyWriteClaimDescriptions in both states (mealItems both), and the
//     tool names allTools(isPro, caps) offers for isPro true/false x caps
//     all/none.
// Not a test; the tests read the JSON.

import { toolToFunctionDeclaration } from "../tools/zodToGemini.ts";

Deno.env.set("GEMINI_API_KEY", "test-key-not-a-real-secret");
const base = Deno.args[0];
if (!base) throw new Error("usage: capture_pre_3d_iii_goldens.ts <base-sha>");

const SWITCHES = [
  "DISABLE_FOOD_TYPE_MANUAL_RULES",
  "DISABLE_DIET_STRATEGY_MANUAL_RULES",
  "DISABLE_DIET_SUPPLEMENTS_MANUAL_RULES",
] as const;

async function sha256(text: string): Promise<string> {
  const d = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

const { captainManual } = await import("../captain_manual.ts");
const manual: Record<string, { sha256: string; text: string }> = {};
for (let mask = 0; mask < 8; mask++) {
  const key = SWITCHES.map((_, i) => (mask >> i) & 1).join("");
  SWITCHES.forEach((name, i) => {
    if ((mask >> i) & 1) Deno.env.set(name, "true");
    else Deno.env.delete(name);
  });
  const text = captainManual();
  manual[key] = { sha256: await sha256(text), text };
}
SWITCHES.forEach((name) => Deno.env.delete(name));

const git = new Deno.Command("git", {
  args: ["show", `${base}:supabase/functions/ai-proxy/index.ts`],
  stdout: "piped",
});
const src = new TextDecoder().decode((await git.output()).stdout);
const open = "const antiFabricationRule = `";
const start = src.indexOf(open);
if (start < 0 || src.indexOf(open, start + 1) >= 0) {
  throw new Error("expected exactly one antiFabricationRule literal");
}
const textStart = start + open.length;
const textEnd = src.indexOf("`;", textStart);
const anti = src.slice(textStart, textEnd);
if (anti.includes("${")) throw new Error("the literal interpolates");

const { allTools } = await import("../tools/registry.ts");
const { applyWriteClaimDescriptions } = await import("../write_claim_prompt.ts");
const ALL_CAPS = new Set(["swap_workout_days", "request_completion_tile"]);
const declarations: Record<string, unknown> = {};
for (const wc of [true, false]) {
  for (const mi of [false, true]) {
    declarations[`write_claim_${wc}_meal_items_${mi}`] = applyWriteClaimDescriptions(
      allTools(true, ALL_CAPS),
      wc,
      { mealItems: mi },
    ).map(toolToFunctionDeclaration);
  }
}
const offered: Record<string, string[]> = {};
for (const isPro of [true, false]) {
  for (const [capsName, caps] of [["all", ALL_CAPS], ["none", new Set<string>()]] as const) {
    offered[`pro_${isPro}_caps_${capsName}`] = allTools(isPro, caps).map((t) => t.name);
  }
}

const out = {
  captured_at_base: base,
  switches: SWITCHES,
  manual,
  anti_fabrication: { sha256: await sha256(anti), text: anti },
  declarations,
  offered,
};
const path = new URL("./parity_texts_pre_3d_iii.json", import.meta.url);
await Deno.writeTextFile(path, JSON.stringify(out, null, 1) + "\n");
console.log(`wrote ${path.pathname}`);
