// OI-538 Landing 3d-iii (B-pass seats A and C): captures the ON texts as a
// golden, so a change of MEANING in a new text (a path that still resolves,
// a label swapped) reddens parity_text_rules_test.ts. Re-run it on purpose
// after a reviewed wording change, never to make a red test green blindly:
//   ~/.deno/bin/deno run --allow-all --node-modules-dir=none \
//     supabase/functions/_shared/testdata/capture_on_3d_iii_golden.ts
// Writes _shared/testdata/parity_texts_on_3d_iii.json. Not a test.

import { PARITY_MANUAL_NEW } from "../captain_manual.ts";
import { antiFabricationRule } from "../ai_proxy_prompt_parts.ts";
import { PARITY_TOOL_TEXTS } from "../parity_declarations.ts";

const out = {
  manual_new: PARITY_MANUAL_NEW,
  anti_fabrication_on: antiFabricationRule(true),
  tool_texts: Object.fromEntries(PARITY_TOOL_TEXTS.map((r) => [r.id, r.new])),
};
await Deno.writeTextFile(
  new URL("./parity_texts_on_3d_iii.json", import.meta.url),
  JSON.stringify(out, null, 1) + "\n",
);
console.log("wrote parity_texts_on_3d_iii.json");
