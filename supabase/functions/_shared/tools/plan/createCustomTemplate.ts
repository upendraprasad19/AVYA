import { z } from "npm:zod@3.25.76";
import type { ToolDefinition } from "../types.ts";

const exerciseSchema = z.object({
  exerciseId: z.string().min(1).describe(
    "Exercise ID. Use the exact `exercise_id` from `snapshot.today_workout.exercises[]` OR `snapshot.custom_exercises[]` for user-created customs. Never invent IDs.",
  ),
  exerciseName: z.string().min(1).describe(
    "Display name (must match the exerciseId's actual name in the user's library).",
  ),
  sets: z.number().int().min(1).max(10).describe(
    "Number of sets (1-10).",
  ),
  reps: z.string().min(1).describe(
    "Reps prescription. Can be a single number ('10'), a range ('8-12'), or 'AMRAP'.",
  ),
  restSeconds: z.number().int().min(0).max(600).optional().describe(
    "Rest between sets in seconds (0-600). Defaults to 60 if omitted.",
  ),
  durationSeconds: z.number().int().min(5).max(3600).optional().describe(
    "For timed exercises (plank, hold). Set instead of reps when the movement is held for time.",
  ),
});

const daySchema = z.object({
  dayName: z.string().min(1).max(40).describe(
    "Day name (e.g. 'Push Day', 'Lower Body A', 'Pull Day'). Each day is saved as its own template, named '<name> - <dayName>', which the user (or scheduleTemplate) schedules by its own id. Give each day a different name.",
  ),
  exercises: z.array(exerciseSchema).min(1).max(15).describe(
    "Exercises for this day (1-15). Order matters — first exercise is performed first.",
  ),
});

const schema = z.object({
  name: z.string().min(3).max(60).describe(
    "Name of the split. Each day is saved under it with the day name added, e.g. 'Hypertrophy Split - Push Day' (a one-day request is saved under this name alone). A name already in the user's library is refused.",
  ),
  description: z.string().max(200).optional().describe(
    "Optional one-line description of the template's focus.",
  ),
  days: z.array(daySchema).min(1).max(7).describe(
    "Per-day structure (1-7 days). Each day is a complete workout and is saved as its own template. Nothing is put on the calendar — use scheduleTemplate, naming each day's own template for its date.",
  ),
  assignedDays: z.array(z.number().int().min(1).max(7)).max(7).optional()
    .describe(
      "Optional default weekday assignments (1=Mon, 7=Sun). Length should match `days.length`. Used by the Train UI's calendar overlay; does NOT auto-schedule.",
    ),
});

type Args = z.infer<typeof schema>;

export const createCustomTemplateTool: ToolDefinition<Args> = {
  name: "createCustomTemplate",
  family: "plan",
  kind: "write",
  confirmationClass: "destructive",
  tier: "pro",
  description:
    "Create custom workout templates in the user's library, one per day of a split. Use AFTER gathering requirements through multi-turn dialog — ALWAYS ask the user about (a) equipment available, (b) preferred session length, (c) target muscles or focus, and (d) how many days per week BEFORE calling this tool. Each day is saved as its own template ('<name> - <dayName>') and nothing is put on the calendar (use scheduleTemplate next, naming each day's template for its date). Each day is a complete workout with ordered exercises. Reference existing exercise IDs from `snapshot.today_workout.exercises[].exercise_id` or `snapshot.custom_exercises[].id` — never invent IDs.",
  schema,
  intentBuilder: (args) => {
    const dayCount = args.days.length;
    const exerciseCount = args.days.reduce(
      (s, d) => s + d.exercises.length,
      0,
    );
    return {
      type: "create_custom_template",
      payload: {
        name: args.name,
        description: args.description ?? null,
        days: args.days,
        assigned_days: args.assignedDays ?? [],
      },
      confirmationClass: "destructive",
      previewSummary: `Create template: ${args.name} (${dayCount} day${
        dayCount === 1 ? "" : "s"
      }, ${exerciseCount} exercises total)`,
    };
  },
};
