import { z } from "npm:zod@3.25.76";
import { ISO_DATE, isRealCalendarDate, REAL_DATE_MESSAGE } from "../iso_date.ts";
import type { ToolDefinition } from "../types.ts";
import { goalLabel } from "./goalLabels.ts";
import { countLabel } from "../../count_label.ts";

const schema = z.object({
  newGoal: z.enum([
    "build_muscle",
    "lose_fat",
    "general_fitness",
  ]).describe(
    "New primary fitness goal. The user's profile is permanently updated to this; their plan is regenerated to match.",
  ),
  weeks: z.number().int().min(1).max(12).optional().describe(
    "Optional: weeks of new plan to generate (defaults to 4). Same semantics as regeneratePlanBlock.",
  ),
  startDate: z.string().regex(ISO_DATE, "must be YYYY-MM-DD")
    .refine(isRealCalendarDate, { message: REAL_DATE_MESSAGE }).optional().describe(
    "Optional start date for the regenerated plan (defaults to today).",
  ),
});

type Args = z.infer<typeof schema>;

export const switchGoalTool: ToolDefinition<Args> = {
  name: "switchGoal",
  family: "plan",
  kind: "write",
  confirmationClass: "destructive",
  tier: "pro",
  description:
    "Permanently change the user's primary fitness goal AND regenerate their plan to match. Use when the user explicitly says 'switch to [goal]', 'change my goal to [goal]', 'I want to focus on [goal] now'. The supported goals are build_muscle (Build), lose_fat (Cut) and general_fitness (Maintain); there is no other goal. A user who wants strength training chooses Build with the Strength focus, which they set in Edit Profile: say so instead of calling this tool with another goal. The user's profile is updated and the next 4 weeks (default) of scheduled workouts are regenerated. Always destructive — the diff sheet shows both the goal change AND the new first-week workout structure.",
  schema,
  intentBuilder: (args) => ({
    type: "switch_goal",
    payload: {
      new_goal: args.newGoal,
      weeks: args.weeks ?? 4,
      start_date: args.startDate ?? null,
    },
    confirmationClass: "destructive",
    previewSummary: `Switch goal \u2192 ${goalLabel(args.newGoal)} + regenerate ${
      countLabel(args.weeks ?? 4, "week")
    }`,
  }),
};
