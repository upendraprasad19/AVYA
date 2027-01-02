/**
 * OI-693: `logSet` gained two optional fields (`durationSeconds`, `distanceKm`) and its `reps` became optional, which
 * the converter declares as `nullable: true` and drops from `required`. That is a SHAPE, not a text the parity switch
 * can map back, so with the switch off the model is still offered the two fields.
 *
 * The frozen golden (`parity_texts_pre_3d_iii.json`) records logSet's declaration before the change and is not
 * re-captured: a comparison removes exactly these additions and asserts every other byte. The helper THROWS when any
 * of the four is not as expected, so the exception cannot hide a missing field or a second change of shape.
 */
import type { GeminiFunctionDeclaration } from "../zodToGemini.ts";

export const TIME_FIELDS_TOOL = "logSet";
export const TIME_FIELDS = ["durationSeconds", "distanceKm"] as const;
/** `reps` sat third in the golden's `required` list. */
const REPS_REQUIRED_INDEX = 2;

/**
 * A copy of `decls` with logSet's two new fields removed, `nullable` taken off `reps`, and `reps` back in `required`.
 * Throws when the tool is offered a number of times other than `expect` (default 1; pass 0 for a list without it).
 */
export function withoutLogSetTimeFields(
  decls: GeminiFunctionDeclaration[],
  expect = 1,
): GeminiFunctionDeclaration[] {
  const copy = structuredClone(decls);
  let found = 0;
  for (const d of copy) {
    if (d.name !== TIME_FIELDS_TOOL) continue;
    const props = d.parameters?.properties;
    if (!props) throw new Error(`${TIME_FIELDS_TOOL} has no properties`);
    for (const f of TIME_FIELDS) {
      // deno-lint-ignore no-explicit-any
      if (!props[f] || (props[f] as any).nullable !== true) throw new Error(`${TIME_FIELDS_TOOL}.${f} is not an optional field`);
      delete props[f];
    }
    // deno-lint-ignore no-explicit-any
    const reps = props.reps as any;
    if (!reps || reps.nullable !== true) throw new Error(`${TIME_FIELDS_TOOL}.reps is not optional`);
    delete reps.nullable;
    const required = d.parameters!.required;
    if (!Array.isArray(required) || required.includes("reps") || required.some((r) => (TIME_FIELDS as readonly string[]).includes(r))) {
      throw new Error(`${TIME_FIELDS_TOOL}.required is not the three always-given fields`);
    }
    required.splice(REPS_REQUIRED_INDEX, 0, "reps");
    found++;
  }
  if (found !== expect) throw new Error(`${TIME_FIELDS_TOOL} offered ${found} times, expected ${expect}`);
  return copy;
}
