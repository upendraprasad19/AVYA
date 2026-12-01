// OI-538 Landing 3d-iii commit 1: the anti-fabrication rule moved out of
// ai-proxy/index.ts unchanged; commit 2 gave it the parity switch (OFF = this
// golden; the ON text is tested in parity_text_rules_test.ts). The golden was sliced byte for byte from
// ai-proxy/index.ts at the base commit (testdata/capture_pre_3d_iii_goldens.ts).

import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { antiFabricationRule } from "./ai_proxy_prompt_parts.ts";

const golden = JSON.parse(
  await Deno.readTextFile(new URL("./testdata/parity_texts_pre_3d_iii.json", import.meta.url)),
);

Deno.test("antiFabricationRule(false) equals the pre-3d-iii literal byte for byte", () => {
  assertEquals(golden.captured_at_base, "db5ca20c");
  assertEquals(antiFabricationRule(false), golden.anti_fabrication.text);
});

Deno.test("ai-proxy appends antiFabricationRule() once, after the prompt and before the write-claim suffix", async () => {
  const src = await Deno.readTextFile(new URL("../ai-proxy/index.ts", import.meta.url));
  assertEquals(src.split("antiFabricationRule(").length - 1, 1);
  assertEquals(
    src.includes(
      'systemPrompt = dayInjection + systemPrompt + "\\n\\n" + antiFabricationRule(parityTextOn) + writeClaimSuffix(',
    ),
    true,
  );
  assertEquals(src.includes("const antiFabricationRule"), false);
});
