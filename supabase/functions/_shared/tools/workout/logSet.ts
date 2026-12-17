import { z } from "npm:zod@3.25.76";
import type { ToolDefinition } from "../types.ts";
import { logSetBoundsError, REPS_TOO_HIGH_MESSAGE } from "../../log_set_bounds.ts";

/** Appended to the reps refusal the model reads; never shown by the app. */
export const LOG_SET_REPS_HINT =
  " (This tool records weight x reps only. A duration in seconds or minutes does not go in reps.)";

// OI-604 (rule 25): the upper bounds are the app's, through the one port `logSetBoundsError` (the
// tool has no logging type, so the null-type rule runs). A field-level maximum would be a second copy.
const schema = z.object({
  exerciseId: z.string().min(1).describe(
    "The exercise being logged: its exact name as the snapshot shows it (a planned exercise: current_plan_summary.weekly_sessions[].exercises[].name; a custom exercise: custom_exercises[].name), or a custom exercise's id.",
  ),
  weightKg: z.number().nonnegative().describe(
    "Weight lifted in kilograms. 0 for bodyweight exercises. Cap 500kg.",
  ),
  reps: z.number().int().min(1).describe(
    "Repetitions per set.",
  ),
  sets: z.number().int().min(1).describe(
    "Number of sets completed at this weight × reps.",
  ),
}).superRefine((v, ctx) => {
  const message = logSetBoundsError({ weightKg: v.weightKg, reps: v.reps, sets: v.sets });
  if (message === null) return;
  // The app's sentence first, then a note for the MODEL only (B-pass 337815f99 finding 2): this tool
  // has no duration field, so minutes or seconds sent as reps are refused above the reps bound.
  const hint = message === REPS_TOO_HIGH_MESSAGE ? LOG_SET_REPS_HINT : "";
  ctx.addIssue({ code: z.ZodIssueCode.custom, message: `${message}${hint}` });
});

type LogSetArgs = z.infer<typeof schema>;

export const logSetTool: ToolDefinition<LogSetArgs> = {
  name: "logSet",
  family: "workout",
  kind: "write",
  confirmationClass: "trivial",
  tier: "free",
  description:
    "Log a completed exercise (sets × reps × weight). Use when the user reports finishing an exercise via chat (e.g. 'log my bench: 80kg 4 sets of 10', 'just did 3x12 squats at 100'). Always parse weight in kg. PR detection happens automatically client-side after logging.",
  selectionHints:
    "Use when user describes completed sets (with weight/reps/duration). Don't use when user is asking to reschedule or swap — those are different tools.",
  schema,
  intentBuilder: (args) => ({
    type: "log_set",
    payload: {
      exerciseId: args.exerciseId,
      weightKg: args.weightKg,
      reps: args.reps,
      sets: args.sets,
    },
    confirmationClass: "trivial",
    previewSummary: `Log: ${args.exerciseId} ${args.weightKg}kg × ${args.reps} × ${args.sets} sets`,
  }),
};
