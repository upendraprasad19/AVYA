import { z } from "npm:zod@3.25.76";
import type { ToolDefinition } from "../types.ts";
import { type ParsedMeal, parseFoodText } from "../../food_parser.ts";
import { istDateStr } from "../../ist_date.ts";
import { sanitizeBlock } from "../../sanitize_for_prompt.ts";
import {
  isSavedFoodLookupDisabled,
  loadSavedFoodCandidates,
  type SavedFoodCandidate,
} from "../../saved_foods.ts";

const schema = z.object({
  description: z.string().min(3).max(500).describe(
    "Free-text description of the meal. Examples: 'dal chawal 2 katoris', 'a plate of biryani and raita', 'paneer tikka 6 pieces with naan'. Be specific about quantities — the parser handles Indian portion units (katori, plate, piece, slice).",
  ),
  // OI-493 Landing A (founder F3, "today only"): the app logs a coach meal on
  // the IST day the intent was created and ignores this field, so a past or
  // future date would silently land on today. Refuse it here, where the model
  // reads the message (tool-loop invalid_args) and can tell the user. Checked
  // at parse time; the client's day comes from the server's createdAt, stamped
  // after the multi-second food parse, so the check stays server-side only.
  date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).refine(
    (d) => d === istDateStr(),
    {
      message:
        "Only today's meals can be logged. Ask the user to add an earlier meal from the Nutrition tab.",
    },
  // .nullish(): zodToGemini marks the field nullable, so the model may send
  // null for "no date" (B-pass seat A); null and absent both mean today.
  ).nullish().describe("Only today's meals can be logged; omit it."),
  mealType: z.enum(["breakfast", "lunch", "dinner", "snacks"]).optional()
    .describe(
      "Omit unless the user named the meal; the app picks it from the time of day.",
    ),
});

type Args = z.infer<typeof schema>;

/** What `buildLogMealIntent` calls out to (injected so a test needs no Gemini and no database). */
export interface LogMealDeps {
  parse: (description: string, candidates: SavedFoodCandidate[]) => Promise<ParsedMeal>;
  loadCandidates: (
    // deno-lint-ignore no-explicit-any
    sb: any,
    userId: string,
    sanitisedText: string,
  ) => Promise<SavedFoodCandidate[]>;
}

/**
 * The `log_meal_by_text` intent for [args] (programme step 7): the user's saved
 * foods the description names are looked up first (bounded, fail-open: a failure
 * is no candidates and today's parse) and handed to the parser, which resolves
 * them. The items of a resolved food carry `quantity_g`, `unknown` and
 * `saved_food_id`; the totals follow the items (`applySavedFoods`).
 */
export async function buildLogMealIntent(
  args: Args,
  // deno-lint-ignore no-explicit-any
  ctx: { userId?: string; sb?: any } | undefined,
  deps: LogMealDeps,
) {
  let candidates: SavedFoodCandidate[] = [];
  try {
    if (!isSavedFoodLookupDisabled()) {
      // The string parseFoodText fences and the model sees (same cap, same sanitiser).
      candidates = await deps.loadCandidates(
        ctx?.sb,
        ctx?.userId ?? "",
        sanitizeBlock(args.description, { maxLen: 2000 }),
      );
    }
  } catch (_) {
    candidates = [];
  }
  const parsed = await deps.parse(args.description, candidates);
  const preview = `${parsed.food_name} — ${Math.round(parsed.total_calories)} kcal`;
  return {
    type: "log_meal_by_text",
    payload: {
      original_description: args.description,
      date: args.date ?? null,
      meal_type: args.mealType ?? null,
      food_name: parsed.food_name,
      total_calories: Math.round(parsed.total_calories),
      total_protein_g: Math.round(parsed.total_protein_g),
      total_carbs_g: Math.round(parsed.total_carbs_g),
      total_fat_g: Math.round(parsed.total_fat_g),
      serving_description: parsed.serving_description,
      confidence: parsed.confidence,
      items: parsed.items,
    },
    confirmationClass: "trivial" as const,
    previewSummary: preview,
  };
}

export const logMealByTextTool: ToolDefinition<Args> = {
  name: "logMealByText",
  family: "nutrition",
  kind: "write",
  confirmationClass: "trivial",
  tier: "free",
  description:
    "Parse a free-text meal description and log it to the user's nutrition for today. Use this when the user says things like 'log [food]', 'I just ate [food]', 'add [food]', or casually reports eating something (e.g. 'had dal chawal', 'just finished lunch — rajma rice'). The system parses Indian dishes, portion sizes (katori, plate, piece), and computes calories/macros. Always trivial-class — the user gets a 5-second auto-confirm card showing the parsed nutrition. Do NOT use this for 'what should I eat' questions (the suggestMeal tool answers that, when it is offered).",
  schema,
  // Async intentBuilder — calls Gemini to parse the description before
  // emitting the log intent. See _shared/food_parser.ts.
  intentBuilder: (args, ctx) =>
    buildLogMealIntent(args, ctx, {
      parse: parseFoodText,
      loadCandidates: loadSavedFoodCandidates,
    }),
};
