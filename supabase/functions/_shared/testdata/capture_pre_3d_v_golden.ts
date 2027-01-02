// OI-538 Landing 3d-v: captures, at the base commit (704c3cfe), the two texts
// 3d-v puts behind DISABLE_COACH_CHAT_SUFFIX:
//   - captainPrompt("chat") with DISABLE_COACH_PARITY_TEXT_RULES=true (the
//     manual as before 3d-iii plus today's chat suffix; the (text OFF, suffix
//     ON) cell must equal it byte for byte), and its suffix alone;
//   - ai-media-proxy's persona sentence pair, the first string literals of its
//     system prompt, read from the source (each line a plain "..." literal).
// Run ONCE on the base tree, never to make a red test green:
//   ~/.deno/bin/deno run --allow-all --node-modules-dir=none \
//     supabase/functions/_shared/testdata/capture_pre_3d_v_golden.ts
// Writes _shared/testdata/captain_prompt_chat_pre_3d_v.json. Not a test.

Deno.env.set("DISABLE_COACH_PARITY_TEXT_RULES", "true");
for (const k of [
  "DISABLE_FOOD_TYPE_MANUAL_RULES",
  "DISABLE_DIET_STRATEGY_MANUAL_RULES",
  "DISABLE_DIET_SUPPLEMENTS_MANUAL_RULES",
]) Deno.env.delete(k);

const { captainPrompt, captainManual } = await import("../captain_manual.ts");
const chat = captainPrompt("chat");
const manual = captainManual();
if (!chat.startsWith(manual)) throw new Error("chat prompt does not start with the manual");

const media = await Deno.readTextFile(new URL("../../ai-media-proxy/index.ts", import.meta.url));
const start = media.indexOf("let systemPrompt = asAuthoredPrompt(\n");
const stop = media.indexOf('"\\n\\nIMAGE ANALYSIS INSTRUCTIONS:"', start);
if (start < 0 || stop < 0) throw new Error("media prompt anchors not found");
const lines = media.slice(start, stop).split("\n").slice(1).map((l) => l.trim()).filter((l) => l !== "");
const lead = lines.map((l) => {
  const m = /^("(?:[^"\\]|\\.)*") \+$/.exec(l);
  if (!m) throw new Error(`not a plain literal line: ${l}`);
  return JSON.parse(m[1]) as string;
}).join("");

const out = {
  captured_at: "704c3cfe",
  captain_prompt_chat_text_off: chat,
  chat_suffix_old: chat.slice(manual.length),
  media_reply_lead_old: lead,
};
await Deno.writeTextFile(
  new URL("./captain_prompt_chat_pre_3d_v.json", import.meta.url),
  JSON.stringify(out, null, 1) + "\n",
);
console.log(`wrote captain_prompt_chat_pre_3d_v.json (suffix ${out.chat_suffix_old.length} chars, lead ${lead.length} chars)`);
