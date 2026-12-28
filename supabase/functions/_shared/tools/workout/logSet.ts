import { z } from "npm:zod@3.25.76";
import type { ToolDefinition } from "../types.ts";
import { logSetBoundsError, REPS_TOO_HIGH_MESSAGE, REPS_TOO_LOW_MESSAGE } from "../../log_set_bounds.ts";
import { countLabel } from "../../count_label.ts";

/** Appended to the reps refusal the model reads; never shown by the app. */
export const LOG_SET_REPS_HINT =
  " (A duration does not go in reps: seconds per set go in durationSeconds.)";

/**
 * OI-781: "I weigh 75 kg today and my shoulder hurts" came here as one set of 75 kg, was refused for its repetitions, and
 * the coach asked the user for sets and reps (live, 2026-12-28). Behind the refusal of ONE set that is only a weight.
 */
export const LOG_SET_BODY_WEIGHT_HINT =
  " (A weight alone is no set. If the user told you what they weigh themselves, this is not a lift: do not ask for sets or reps, log it with the log_weight tag in your answer.)";

/** OI-693: a number the model fills with 0 is "not given"; only a value above 0 counts. */
const given = (n: number | null | undefined): n is number => typeof n === "number" && n > 0;
const nonZero = (n: number | null | undefined): number | undefined => (typeof n === "number" && n !== 0 ? n : undefined);

// OI-604 (rule 25): the upper bounds are the app's, through the one port `logSetBoundsError` (the
// tool has no logging type, so the null-type rule runs). A field-level maximum would be a second copy.
const schema = z.object({
  exerciseId: z.string().min(1).describe(
    "The exercise being logged: its exact name as the snapshot shows it (a planned exercise: current_plan_summary.weekly_sessions[].exercises[].name; a custom exercise: custom_exercises[].name), or a custom exercise's id.",
  ),
  weightKg: z.number().nonnegative().describe(
    "Weight lifted in kilograms. 0 for bodyweight exercises. Cap 500kg.",
  ),
  reps: z.number().int().min(0).optional().describe(
    "Repetitions per set; omit for a timed or cardio log.",
  ),
  durationSeconds: z.number().int().min(0).optional().describe(
    "Seconds per set, for a timed hold or a cardio session. A walk, run or ride is ONE set: sets 1, weightKg 0, no reps.",
  ),
  distanceKm: z.number().nonnegative().optional().describe(
    "Kilometres per set, for a walk, run, ride or carry (40 metres is 0.04). Omit when there is none.",
  ),
  sets: z.number().int().min(1).describe(
    "Number of sets completed at this weight × reps.",
  ),
}).superRefine((v, ctx) => {
  // OI-693: a call with no duration and no distance above 0 takes the path it always took, and the
  // rule's own reps floor is what refuses a call that gives nothing to log. A call that carries one
  // hands the rule every non-zero number (a 0 there is "not given").
  const message = !given(v.durationSeconds) && !given(v.distanceKm)
    ? logSetBoundsError({ weightKg: v.weightKg, reps: v.reps ?? 0, sets: v.sets })
    : logSetBoundsError({ weightKg: v.weightKg, reps: nonZero(v.reps), durationSec: nonZero(v.durationSeconds), distanceKm: nonZero(v.distanceKm), sets: v.sets });
  if (message === null) return;
  // The app's sentence first, then a note for the MODEL only (B-pass 337815f99 finding 2): minutes or
  // seconds sent as reps are refused above the reps bound, and the note says where a duration goes.
  const onlyAWeight = message === REPS_TOO_LOW_MESSAGE && !given(v.reps) && given(v.weightKg) && v.sets === 1;
  const hint = message === REPS_TOO_HIGH_MESSAGE ? LOG_SET_REPS_HINT : onlyAWeight ? LOG_SET_BODY_WEIGHT_HINT : "";
  ctx.addIssue({ code: z.ZodIssueCode.custom, message: `${message}${hint}` });
});

/** The duration part of the preview: whole minutes when the seconds divide by 60, else seconds. */
const durationText = (sec: number): string => (sec % 60 === 0 ? `${sec / 60} min` : `${sec} s`);

/**
 * The fallback line of a log card (the app's tool card builds its own from the payload). A call with
 * no duration and no distance prints the line it always printed; otherwise only the parts above 0.
 */
export function logSetPreview(args: LogSetArgs): string {
  if (!given(args.durationSeconds) && !given(args.distanceKm)) {
    return `Log: ${args.exerciseId} ${args.weightKg}kg × ${args.reps ?? 0} × ${countLabel(args.sets, "set")}`;
  }
  const parts: string[] = [];
  if (given(args.weightKg)) parts.push(`${args.weightKg}kg`);
  if (given(args.reps)) parts.push(countLabel(args.reps, "rep"));
  if (given(args.durationSeconds)) parts.push(durationText(args.durationSeconds));
  if (given(args.distanceKm)) parts.push(`${args.distanceKm} km`);
  return `Log: ${args.exerciseId} ${parts.join(" · ")} × ${countLabel(args.sets, "set")}`;
}

type LogSetArgs = z.infer<typeof schema>;

export const logSetTool: ToolDefinition<LogSetArgs> = {
  name: "logSet",
  family: "workout",
  kind: "write",
  confirmationClass: "trivial",
  tier: "free",
  description:
    "Log a completed exercise (sets × reps × weight, or a duration and/or a distance for a timed or cardio exercise). Use when the user reports finishing an exercise via chat (e.g. 'log my bench: 80kg 4 sets of 10', 'just did 3x12 squats at 100'). Always parse weight in kg. PR detection happens automatically client-side after logging.",
  selectionHints:
    "Use when user describes completed sets (with weight/reps/duration). Don't use when user is asking to reschedule or swap — those are different tools.",
  schema,
  intentBuilder: (args) => ({
    type: "log_set",
    payload: {
      exerciseId: args.exerciseId,
      weightKg: args.weightKg,
      // Always the four keys an older app build reads; a reps-less log carries 0, which that build
      // refuses with the rule's own sentence instead of storing an empty set.
      reps: args.reps ?? 0,
      sets: args.sets,
      ...(given(args.durationSeconds) ? { durationSeconds: args.durationSeconds } : {}),
      ...(given(args.distanceKm) ? { distanceKm: args.distanceKm } : {}),
    },
    confirmationClass: "trivial",
    previewSummary: logSetPreview(args),
  }),
};
