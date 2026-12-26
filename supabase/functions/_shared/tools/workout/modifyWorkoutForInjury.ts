import { z } from "npm:zod@3.25.76";
import type { ToolDefinition } from "../types.ts";
import { countLabel } from "../../count_label.ts";

const schema = z.object({
  bodyPart: z.enum([
    "shoulder",
    "elbow",
    "wrist",
    "lower_back",
    "upper_back",
    "knee",
    "ankle",
    "hip",
    "neck",
    "chest",
    "hamstring",
    "quad",
    "calf",
  ]).describe(
    "Affected body part. Use the closest match — e.g. for biceps tendinitis pick 'elbow', for SI joint pick 'lower_back'.",
  ),
  severity: z.enum(["mild", "moderate", "severe"]).describe(
    "How bad the user says it is. It does NOT change the swaps: mild, moderate and severe get the same swap list, so never say otherwise. When severe, also tell the user to rest that area and see a doctor before training it.",
  ),
  daysAhead: z.number().int().min(1).max(14).optional().describe(
    "How many upcoming scheduled days to modify. Defaults to 7.",
  ),
});

type Args = z.infer<typeof schema>;

export const modifyWorkoutForInjuryTool: ToolDefinition<Args> = {
  name: "modifyWorkoutForInjury",
  family: "workout",
  kind: "write",
  confirmationClass: "destructive",
  tier: "pro",
  description:
    "Modify upcoming scheduled workouts to work around an injury. Use when the user mentions an injury, pain, or limitation (e.g. 'tweaked my shoulder', 'knee acting up', 'pulled my hamstring'). NOT when they only ask you to forget an injury or a pain, or say that it is over. The system swaps exercises that load the affected body part, and those marked unsafe for that injury, for safe substitutes across the next 7 days (default), then saves the injury to the user's profile injuries (quad as knee, calf as ankle, chest and upper back as shoulder; the user can remove it in Edit Profile) so future plans avoid it. Always destructive — review the full diff before confirming.",
  schema,
  intentBuilder: (args) => ({
    type: "modify_workout_for_injury",
    payload: {
      bodyPart: args.bodyPart,
      severity: args.severity,
      daysAhead: args.daysAhead ?? 7,
    },
    confirmationClass: "destructive",
    previewSummary:
      `Modify next ${countLabel(args.daysAhead ?? 7, "day")} for ${args.severity} ${args.bodyPart} injury`,
  }),
};
