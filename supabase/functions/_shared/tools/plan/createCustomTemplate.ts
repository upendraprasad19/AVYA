import { z } from "npm:zod@3.25.76";
import type { ToolDefinition } from "../types.ts";
import { customNameError } from "../../custom_name_rules.ts";
import { dartTrim } from "../../exercise_cues.ts";
import { countLabel } from "../../count_label.ts";

const exerciseSchema = z.object({
  exerciseId: z.string().min(1).describe(
    "The exercise: its exact name as the snapshot shows it (planned: `current_plan_summary.weekly_sessions[].exercises[].name`; custom: `custom_exercises[].name`) or a library exercise the user named, or a custom exercise's id. Never invent one.",
  ),
  exerciseName: z.string().min(1).describe(
    "Display name: the exercise's exact name.",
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
  name: z.string().superRefine((v, ctx) => {
    // OI-604: the app's one name rule (_shared/custom_name_rules.ts), the only bound on a name.
    const e = customNameError(v, "Template");
    if (e) ctx.addIssue({ code: z.ZodIssueCode.custom, message: e });
  }).describe(
    "Name of the split, by what it trains (e.g. 'Upper Body Strength', 'Push Pull Legs'), never the user's name, a date or 'Custom'; if the user gives a name, use theirs. Each day is saved under it with the day name added, e.g. 'Hypertrophy Split - Push Day' (a one-day request is saved under this name alone). A name already in the user's library is refused.",
  ),
  description: z.string().max(200).optional().describe(
    "Optional one-line description of the template's focus.",
  ),
  days: z.array(daySchema).min(1).max(7)
    .superRefine((list, ctx) => {
      // Each day becomes its own template named '<name> - <dayName>', and a
      // name is taken once (the app's name rule, TemplateNames): a repeated
      // day name is refused here so the model can fix it before the user
      // ever sees a card (B-pass seat C finding 4).
      // The key is the app's: a blank day name is saved as "Day N"
      // (`WorkoutRepository.templateDayName`), and two names are the same when
      // `exerciseDuplicateKey` says so (curly apostrophes read straight, every
      // run of spaces one space, trimmed, any case;
      // lib/core/utils/exercise_name_identity.dart). Delta seat finding 1.
      const seen = new Set<string>();
      list.forEach((d, i) => {
        const shown = dartTrim(d.dayName) || `Day ${i + 1}`;
        const key = dartTrim(
          shown
            .replace(/[‘’ʼ]/g, "'")
            .replace(/\s+/g, " ")
            .toLowerCase(),
        );
        if (seen.has(key)) {
          ctx.addIssue({
            code: z.ZodIssueCode.custom,
            message: `day name "${shown}" is used twice; give each day its own name`,
            path: [i, "dayName"],
          });
        }
        seen.add(key);
      });
    })
    .describe(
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
    "Create custom workout templates in the user's library, one per day of a split. Before calling, confirm in ONE short question what you will build: the equipment and days per week the snapshot shows, plus the session length and focus if the user has not said them (for example 'Gym, 4 days a week; how long per session?'). If the user has said, or the snapshot shows, all four, call it without asking. Never a list of separate questions. Each day is saved as its own template ('<name> - <dayName>') and nothing is put on the calendar (use scheduleTemplate next, naming each day's template for its date). Each day is a complete workout with ordered exercises. Name each exercise exactly as the snapshot shows it (planned: `current_plan_summary.weekly_sessions[].exercises[].name`; custom: `custom_exercises[].name` or its id) or as the user named a library exercise — never invent one.",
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
      // A split is saved as one template per day (Landing 2b), so the card
      // says how many templates it makes (B-pass seat C finding 4).
      previewSummary: dayCount === 1
        ? `Create template: ${args.name} (${countLabel(exerciseCount, "exercise")})`
        : `Create ${dayCount} templates: ${args.name} (one per day, ${countLabel(exerciseCount, "exercise")} total)`,
    };
  },
};
