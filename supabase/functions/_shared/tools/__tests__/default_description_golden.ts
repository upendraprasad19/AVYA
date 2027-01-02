/**
 * OI-538 Landing 4c: `zodToGemini` dropped a `.describe()` written AFTER `.default()` (the ZodDefault branch returned
 * the inner schema only). The one field in the tools with that shape is `getNutritionHistory.aggregation`, so its text
 * never reached the model. The converter now keeps it, and every declaration carries that ONE extra description.
 *
 * The frozen goldens (`parity_texts_pre_3d_iii.json`, `tool_declarations_pre_3d_i.json`) record the bytes before the
 * fix and are not re-captured: a comparison removes exactly this node's description (throwing when the node or its
 * text is absent, so the exception cannot hide a missing field) and asserts every other byte. What the text IS, ON and
 * OFF, is asserted by `parity_text_rules_test.ts` (the `getNutritionHistory.aggregation` entry).
 */
import type { GeminiFunctionDeclaration } from "../zodToGemini.ts";

export const DEFAULT_DESCRIBED_TOOL = "getNutritionHistory";
export const DEFAULT_DESCRIBED_FIELD = "aggregation";

/**
 * A copy of `decls` with the description of getNutritionHistory.aggregation removed. Throws when the tool is offered
 * without that text, or offered a number of times other than `expect` (default 1; pass 0 for a list without the tool).
 */
export function withoutDefaultFieldDescription(
  decls: GeminiFunctionDeclaration[],
  expect = 1,
): GeminiFunctionDeclaration[] {
  const copy = structuredClone(decls);
  let found = 0;
  for (const d of copy) {
    if (d.name !== DEFAULT_DESCRIBED_TOOL) continue;
    const node = d.parameters?.properties?.[DEFAULT_DESCRIBED_FIELD];
    if (!node || typeof node.description !== "string" || node.description.length === 0) {
      throw new Error(`${DEFAULT_DESCRIBED_TOOL}.${DEFAULT_DESCRIBED_FIELD} has no description`);
    }
    delete node.description;
    found++;
  }
  if (found !== expect) throw new Error(`${DEFAULT_DESCRIBED_TOOL} offered ${found} times, expected ${expect}`);
  return copy;
}
