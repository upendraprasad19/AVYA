// supabase/functions/_shared/plan_change_claim.ts
//
// OI-767 (plan docs/plans/coach-says-and-does.md, 2): "I am modifying your upcoming workouts. Review the changes." with
// no tool called, so with no card and no change: four to five times of twelve about a shoulder or a knee (live,
// 2026-12-27). The prompt forbids it. So the loop reads the answer: a claim without a card is given back to the model
// once, and what still claims it is answered by the code.
//
// Kill switch DISABLE_COACH_PLAN_CLAIM_CHECK (exactly "true" disables).

export const planClaimCheckOff = (get: (name: string) => string | undefined = (n) => Deno.env.get(n)): boolean =>
  get("DISABLE_COACH_PLAN_CLAIM_CHECK") === "true";

const PLAN = "(?:work ?outs?|plan|schedule|sessions?|training|exercises?|movements?|week|days|split|routine)";
/** An "I" that did or does it; not "you can", "I can", nor an offer ("tell me where it hurts and I will adjust it"). */
const I_DO = "\\bi(?:['’]m| am|['’]ve| have)(?: (?:now|also|just|already|going to|gonna))* ";
const CHANGE =
  "(?:adjust|modif(?:y|i)|chang|swap|replac|remov|mov|shift|rearrang|reschedul|rebuil[dt]|updat|rework|clear|reduc|lower|lighten|shorten|tak(?:e|ing)|taken|strip|pull|paus|scal)\\w*";
const CLAIM = new RegExp(
  [
    I_DO + CHANGE + "\\b[^.!?\\n]{0,80}\\b" + PLAN + "\\b",
    "\\byour (?:\\w+ ){0,3}" + PLAN + " (?:has|have) (?:now |just |already )*been (?:adjusted|modified|changed|updated|swapped|rescheduled|shortened|reworked)\\b",
    "\\btap apply\\b",
    "\\breview the (?:\\w+ ){0,3}(?:diff|changes?|modifications?|adjustments?)\\b", "\\bconfirm (?:this|the) (?:change|changes|adjustments?|modifications?)\\b", "\\bhere is the new (?:lay|plan|schedule)\\b",
    // A tool's name written out in place of the call.
    "\\b(?:modifyWorkoutForInjury|swapExercise|rescheduleWeek|shortenWorkout|swapWorkoutDays|generateHotelWorkout|createCustomExercise)\\b",
  ].join("|"),
  "i",
);
/** An answer with a log tag has a card of its own. */
const LOG_TAG = /<ICBF_LOG|\[LOG/i;

/** Whether [text] says that the plan is changed, being changed, or waiting to be confirmed. */
export function claimsPlanChange(text: string): boolean {
  return !LOG_TAG.test(text) && CLAIM.test(text.replace(/[*_`]/g, "").replace(/[ \t]+/g, " "));
}

/** Given to the model in the user's place, once. */
export const NO_TOOL_WAS_CALLED =
  `[A check by the app, not the user's words.] You called no tool in that answer, so nothing is changed or queued, and the user sees no card. If they told of a new pain or injury or asked for a change, and you have a tool for it, call it now; when they did not say how bad it is, take "moderate". If you have none for it, or none is needed, answer their message again: do not say or suggest that anything was, is or will be changed or waits for them, and write no tool's name. If you spoke of a change from an earlier day, say when it was.`;

export const NOTHING_CHANGED_LINE =
  "To be clear: nothing in your plan has changed with this message. To change it, tell me what hurts and how bad it is, or what you want changed.";
