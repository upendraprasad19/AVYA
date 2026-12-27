// supabase/functions/_shared/plan_change_claim.ts
//
// OI-767 (plan docs/plans/coach-says-and-does.md, 2): "I am modifying your upcoming workouts. Review the changes." with
// no tool called, so with no card and no change: four to five times of twelve about a shoulder or a knee (live,
// 2026-12-27). The prompt forbids it. So the loop reads the answer: a claim without a card is given back to the model
// once, and what still claims it is answered by the code.
//
// Read sentence by sentence. A change of an earlier day ("yesterday I moved ..."), a condition ("once your plan is
// updated") and an offer ("tell me and I will adjust it") are no claims. Hinglish claims are read in one shape only.
// Kill switch DISABLE_COACH_PLAN_CLAIM_CHECK (exactly "true" disables).

export const planClaimCheckOff = (get: (name: string) => string | undefined = (n) => Deno.env.get(n)): boolean =>
  get("DISABLE_COACH_PLAN_CLAIM_CHECK") === "true";

const PLAN = "(?:work ?outs?|plan|schedule|sessions?|training|exercises?|movements?|week|days?|split|routine)";
/** What is changed is not a thought: "I've changed my mind about your plan". */
const NOT_A_THOUGHT = "(?! (?:my|the) (?:mind|advice|answer|view|expectations?|tone|numbers?)\\b)";
/** An "I" that did or does it; not "you can", "I can", nor "I will". */
const I_DO = "\\bi(?:['’]m| am|['’]ve| have)(?: (?:now|also|just|already|going to|gonna))* ";
/** Words that say a change and hardly anything else. */
const CHANGE = "(?:adjust|modif(?:y|i)|chang|swap|replac|remov|rearrang|reschedul|rebuil[dt]|updat|rework|lighten|shorten|strip)\\w*";
const CHANGED = "(?:adjusted|modified|changed|swapped|replaced|removed|rearranged|rescheduled|rebuilt|updated|reworked|lightened|shortened|stripped)";
/** Words with many uses ("moving on", "taking your sleep into account"): only with the plan right behind them. */
const WEAK = "(?:mov(?:e|ed|ing)|shift(?:ed|ing)?|clear(?:ed|ing)?|reduc(?:e|ed|ing)|lower(?:ed|ing)?|paus(?:e|ed|ing)|scal(?:e|ed|ing)(?: (?:back|down))?)";
const THE_PLAN = "(?:your|the|today['’]?s|tomorrow['’]?s|this|next|all|[a-z]+day['’]s) (?:[\\w'’-]+ ){0,3}" + PLAN + "\\b";
const CLAIM = new RegExp(
  [
    I_DO + CHANGE + NOT_A_THOUGHT + "\\b[^\\n]{0,80}\\b" + PLAN + "\\b", "\\bi (?:have |just |also |now )*" + CHANGED + NOT_A_THOUGHT + "\\b[^\\n]{0,80}\\b" + PLAN + "\\b",
    I_DO + WEAK + " " + THE_PLAN, "\\bi (?:just |also |now )*(?:moved|shifted|cleared|reduced|lowered|paused|scaled (?:back|down)) " + THE_PLAN,
    // "I've taken the overhead press out of your workout."
    "\\bi(?:['’]m| am|['’]ve| have)?(?: (?:now|also|just))* (?:tak(?:ing|en)|took|pull(?:ing|ed)) [^\\n]{0,60}\\b(?:out of|from) " + THE_PLAN,
    "\\b(?:while|as) i (?:adjust|modify|change|swap|update|rework|rearrange|move|reschedule) " + THE_PLAN,
    "\\bi(?:['’]m| am|['’]ve| have)?(?: (?:now|also|just))* (?:made|making|applied|applying|queued|queuing|queueing) (?:(?:the|a|an|some|these|those|all|your|that) )?(?:\\w+ )?(?:changes?|adjustments?|modifications?|swaps?)\\b", "\\b(?:changes?|adjustments?|modifications?) (?:are |is |have been |has been )?(?:applied|made|queued)\\b(?! by\\b)",
    "\\byour (?:\\w+ ){0,3}" + PLAN + " (?:has|have) (?:now |just |already )*been " + CHANGED + "\\b", "\\b(?:plan|work ?outs?|schedule|sessions?|routine) (?:is |are )?(?:now |all )?" + CHANGED + "\\b",
    "\\btap apply\\b",
    "\\breview the (?:\\w+ ){0,3}(?:diff|changes?|modifications?|adjustments?)\\b", "\\bconfirm (?:this|the) (?:change|changes|adjustments?|modifications?)\\b", "\\bhere is the new (?:lay|plan|schedule)\\b",
    "\\bmain(?:e|ne) [^\\n]{0,40}\\b" + PLAN + "\\b[^\\n]{0,30}\\b(?:badal|change|update|adjust|swap|modify|hata) ?(?:kar )?(?:diy?a|di|diye|raha|rahi)\\b",
    // A tool's name written out in place of the call.
    "\\b(?:modifyWorkoutForInjury|swapExercise|rescheduleWeek|shortenWorkout|swapWorkoutDays|generateHotelWorkout|createCustomExercise)\\b",
  ].join("|"),
  "i",
);
/** A sentence about another time, a condition, or a no. */
const NOT_NOW = /\b(?:yesterday|last (?:week|time|month|night)|earlier (?:today|this week)|ago|previously)\b|^(?:if|once|when|after|until|unless|before|make sure|nothing|no changes?)\b|\b(?:nothing|not|never|n['’]t|no) (?:\w+ ){0,4}(?:changed?s?|been|modified|updated|adjusted)\b/i;
/** An answer with a log tag has a card of its own. */
const LOG_TAG = /<ICBF_LOG|\[LOG/i;

/** Whether [text] says that the plan is changed, being changed, or waiting to be confirmed. */
export function claimsPlanChange(text: string): boolean {
  if (LOG_TAG.test(text)) return false;
  return text.replace(/[*`]/g, "").replace(/[ \t]+/g, " ").split(/(?<=[.!?])\s+|\n+/).some((s) => CLAIM.test(s) && !NOT_NOW.test(s.trim()));
}

/** Given to the model in the user's place, once. */
export const NO_TOOL_WAS_CALLED =
  `[A check by the app, not the user's words.] You called no tool in that answer, so nothing is changed or queued, and the user sees no card. If they told of a new pain or injury or asked for a change, and you have a tool for it, call it now; when they did not say how bad it is, take "moderate". If you have none for it, or none is needed, answer their message again: do not say or suggest that anything was, is or will be changed or waits for them, and write no tool's name. If you spoke of a change from an earlier day, say when it was.`;

const NOTHING_CHANGED = "To be clear: nothing in your plan has changed with this message.";
export const NOTHING_CHANGED_LINE = `${NOTHING_CHANGED} To change it, tell me what hurts and how bad it is, or what you want changed.`;
/** For who has no tool that works around an injury (PRO): no promise that cannot be kept. */
export const NOTHING_CHANGED_LINE_FREE = `${NOTHING_CHANGED} Leave out what hurts, and see a doctor when it stays.`;
