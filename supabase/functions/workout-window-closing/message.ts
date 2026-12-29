import { PARTIAL_DAY_FALLBACK_NAME, type PartialDayInfo } from "../_shared/partial_day_count.ts";
import type { PushScreen } from "../_shared/send_notification.ts";
import { clock12, partialDayLine } from "../_shared/workout_reminder.ts";

export { clock12 };

export function buildWindowClosingMessage(firstName: string | null, workoutName: string): string {
  const greeting = firstName ? `${firstName} — ` : "";
  return `${greeting}haven't seen ${workoutName} logged yet. Still happening? Even 20 mins counts.`;
}

/**
 * The 9 pm line: on a partial day (some, not all planned exercises logged)
 * "<name> — 1 exercise left in <plan day>. Finish up and tap Complete."; any
 * other state is today's "haven't seen it logged" line, byte-identical, with
 * the TEMPLATE name (coach workout parity 2, OI-492).
 */
export function selectWindowClosingMessage(
  pd: PartialDayInfo | null,
  firstName: string | null,
  templateWorkoutName: string,
): string {
  return partialDayLine(pd, firstName) ?? buildWindowClosingMessage(firstName, templateWorkoutName);
}

/**
 * Where the push opens. A partial-day push opens Train (Train shows a partial
 * day and completes it; the 8 pm push already opens /train); the not-trained
 * line keeps /ai_coach. Chosen from the same condition as the message, so the
 * two cannot diverge.
 */
export function windowClosingScreen(pd: PartialDayInfo | null): PushScreen {
  return pd && pd.left >= 1 ? "/train" : "/ai_coach";
}

/**
 * The reminder before the usual training time (AS7; the words are the founder's, 2026-12-23): title
 * `Push Day at 7:00 PM`, body `Don't overthink it, Rahul. Just show up.` On a partial day the body is the partial line
 * of `selectWindowClosingMessage`, and the title takes the same name as that line. `usualMinute` is the user's own time.
 */
export function earlyReminder(
  pd: PartialDayInfo | null,
  firstName: string | null,
  workoutName: string,
  usualMinute: number,
): { title: string; message: string } {
  const partial = pd !== null && pd.left >= 1;
  const name = partial ? pd.workoutName : workoutName;
  return {
    title: `${name === PARTIAL_DAY_FALLBACK_NAME ? "Workout" : name} at ${clock12(usualMinute)}`,
    message: partial
      ? selectWindowClosingMessage(pd, firstName, workoutName)
      : `Don't overthink it${firstName ? `, ${firstName}` : ""}. Just show up.`,
  };
}
