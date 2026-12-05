import { z } from "npm:zod@3.25.76";
import type { ToolDefinition } from "../types.ts";

const schema = z.object({
  exerciseId: z.string().min(1).describe(
    "The exercise in today's workout to replace: its exact name as the snapshot shows it (today's planned exercises are current_plan_summary.weekly_sessions[].exercises[].name, in the session whose dates include today).",
  ),
  newExerciseId: z.string().min(1).describe(
    "The replacement exercise: its exact name (a library exercise the user names, or custom_exercises[].name), or a custom exercise's id. It must exist in the user's exercise library (built-in or custom).",
  ),
  reason: z.string().max(200).optional().describe(
    "Optional brief explanation of why this swap is suggested (shown to the user in the confirmation card). E.g. 'Equipment substitute for home', 'Easier on the shoulder'.",
  ),
});

type SwapExerciseArgs = z.infer<typeof schema>;

export const swapExerciseTool: ToolDefinition<SwapExerciseArgs> = {
  name: "swapExercise",
  family: "workout",
  kind: "write",
  confirmationClass: "reviewable",
  tier: "pro",
  description:
    "Replace one exercise in today's scheduled workout with a different exercise. Use this when the user asks to swap an exercise (e.g. 'swap squats for goblet squats', 'I don't have a barbell, give me a substitute for bench press'). Name each exercise exactly as the snapshot shows it, or as the user named a library exercise — never invent one.",
  selectionHints:
    "Use when user wants to REPLACE an exercise inside today's workout with a different exercise. Distinct from rescheduleWeek (moves an entire day).",
  schema,
  intentBuilder: (args) => ({
    type: "swap_exercise",
    payload: {
      exerciseId: args.exerciseId,
      newExerciseId: args.newExerciseId,
      reason: args.reason ?? null,
    },
    confirmationClass: "reviewable",
    // The client builds a richer preview from local Hive (exercise names from its
    // exercise_library mirror). Server preview is fallback-only.
    previewSummary: `Swap exercise: ${args.exerciseId} → ${args.newExerciseId}`,
  }),
};
