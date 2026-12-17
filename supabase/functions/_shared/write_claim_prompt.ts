// supabase/functions/_shared/write_claim_prompt.ts
//
// coach-log-truth (OI-368 / OI-369, plan docs/plans/coach-log-truth.md §2.2):
// the coach must never say something is logged, saved or done before it is.
// Nothing the coach proposes is saved when it replies: a tool proposal waits
// for APPLY, a workout tag for CONFIRM, a water/weight/food/sleep/measurement
// tag for a 5-second countdown. This module holds every prompt piece that
// teaches that, kept OUT of CAPTAIN_MANUAL (which weekly-report imports; this
// module is imported by ai-proxy and ai-media-proxy only).
//
// Kill switch DISABLE_WRITE_CLAIM_RULE (exactly "true" disables): every
// builder then returns today's bytes (golden-pinned against origin/main by
// write_claim_prompt_test.ts), and writeClaimSuffix returns "".
//
// OI-348 Landing 3b (plan docs/plans/oi348-landing3b.md, diagnose b3f7a1):
// with the meal-items rule ON a food tag no longer auto-saves either: the app
// shows one row per food and waits for CONFIRM. ai-proxy's block drops the
// log_food example (the model copied its numbers into a real log) and sends
// food to the logMealByText tool; ai-media-proxy (no tools) keeps the tag
// with an items[] example. Kill switch DISABLE_COACH_MEAL_ITEMS_RULE (exactly
// "true" disables): every builder then returns the bytes it returned before
// (golden testdata/icbf_blocks_pre_meal_items.json).

import type { ToolDefinition } from "./tools/types.ts";
import { waterSizesLine } from "./water_sizes.ts";

/** True only when DISABLE_WRITE_CLAIM_RULE is exactly "true". Read once per request. */
export function isWriteClaimRuleDisabled(
  get: (name: string) => string | undefined = (n) => Deno.env.get(n),
): boolean {
  return get("DISABLE_WRITE_CLAIM_RULE") === "true";
}

/** True only when DISABLE_COACH_MEAL_ITEMS_RULE is exactly "true". Read once per request. */
export function isCoachMealItemsRuleDisabled(
  get: (name: string) => string | undefined = (n) => Deno.env.get(n),
): boolean {
  return get("DISABLE_COACH_MEAL_ITEMS_RULE") === "true";
}

// Exact substrings the meal-items rule rewrites (Landing 3b). The test asserts
// each still exists in its base text, so a later edit fails loudly instead of
// silently skipping a replacement.
const DAL_RICE_TAG =
  '<ICBF_LOG>{"action":"log_food","data":{"food_name":"Dal Rice","meal_type":"lunch","quantity_g":200,"calories_estimate":280,"protein_estimate":9,"carbs_estimate":55,"fat_estimate":3}}</ICBF_LOG>';
/** The ai-proxy block's food example line (a template-literal line). */
export const AI_FOOD_TAG_LINE = DAL_RICE_TAG + "\n";
/** The media block's food example line (a concatenated string). */
export const MEDIA_FOOD_TAG_LINE = "\n" + DAL_RICE_TAG;
export const TAG_RULES_WITH_ATE =
  "(I drank, I weighed, I ate, I slept, my waist is)";
export const TAG_RULES_WITHOUT_ATE = "(I drank, I weighed, I slept, my waist is)";
export const ONE_TAG_LINE = "- One tag per response maximum.";
export const AI_FOOD_TOOL_RULE =
  "\n- Food the user ate is never a tag: call logMealByText with the user's own words, every food and amount they named.";
/** The media block's new food example: every flat key today's app reads, plus items[]. */
export const MEDIA_FOOD_ITEMS_TAG_LINE =
  '\n<ICBF_LOG>{"action":"log_food","data":{"food_name":"Idli and Sambar","quantity_g":270,"calories_estimate":270,"protein_estimate":10,"carbs_estimate":50,"fat_estimate":4,"items":[{"name":"Idli","quantity_g":120,"calories":160,"protein_g":5,"carbs_g":34,"fat_g":1},{"name":"Sambar","quantity_g":150,"calories":110,"protein_g":5,"carbs_g":16,"fat_g":3}]}}</ICBF_LOG>';
export const MEDIA_FOOD_ITEMS_RULES =
  "\n- A food tag lists every food in items, one entry per food, each with your own estimate for the amount the user ate; the totals are the sums. The example's foods and numbers show the format only: never copy them." +
  "\n- Omit meal_type unless the user named the meal.";
export const SUFFIX_FOOD_COUNTDOWN_OLD =
  "A water, weight, food, sleep or measurement tag saves after a 5-second countdown unless the user taps SKIP.";
export const SUFFIX_FOOD_COUNTDOWN_NEW =
  "A water, weight, sleep or measurement tag saves after a 5-second countdown unless the user taps SKIP. A food tag waits for CONFIRM.";
export const SUFFIX_CONFIRM_KINDS_OLD =
  '"Queued. Tap CONFIRM to log it." (a workout tag)';
export const SUFFIX_CONFIRM_KINDS_NEW =
  '"Queued. Tap CONFIRM to log it." (a workout or food tag)';
export const SUFFIX_SKIP_KINDS_OLD =
  "(a water, weight, food, sleep or measurement tag)";
export const SUFFIX_SKIP_KINDS_NEW = "(a water, weight, sleep or measurement tag)";

// OI-538 Landing 3d-v: the workout ask both ICBF blocks make, before and
// after. The old one IS the checklist the chat suffix bans (founder
// observation 1); with `workoutAsk` true (DISABLE_COACH_CHAT_SUFFIX not
// "true") both blocks ask once or point to /LOG. Absent or false = the old
// sentence, so every golden of these builders is unchanged.
export const WORKOUT_ASK_OLD =
  "If user says they finished a workout WITHOUT exercise details, ask them to describe exercises, sets, reps, weights. No tag yet.";
export const WORKOUT_ASK_NEW =
  "If user says they finished a workout WITHOUT exercise details, ask in one short question what they did, or point them to /LOG. No tag yet.";

/** One literal replacement (a function replacer, so no `$` pattern applies). */
function swap(text: string, from: string, to: string): string {
  return text.replace(from, () => to);
}

function mealItemsSuffix(rule: string): string {
  let out = swap(rule, SUFFIX_FOOD_COUNTDOWN_OLD, SUFFIX_FOOD_COUNTDOWN_NEW);
  out = swap(out, SUFFIX_CONFIRM_KINDS_OLD, SUFFIX_CONFIRM_KINDS_NEW);
  return swap(out, SUFFIX_SKIP_KINDS_OLD, SUFFIX_SKIP_KINDS_NEW);
}

const OLD_HEADER = "FITNESS DATA LOGGING — INSTANT:";
const NEW_HEADER =
  "FITNESS DATA LOGGING — A CARD FIRST; NOTHING IS SAVED WHEN YOU REPLY:";

function header(enabled: boolean): string {
  return enabled ? NEW_HEADER : OLD_HEADER;
}

/**
 * The ai-proxy ICBF_LOG tag protocol, moved here verbatim from
 * ai-proxy/index.ts. Only the header line depends on [enabled]. With
 * [opts.mealItems] (Landing 3b) food leaves the tag protocol: the example
 * line goes, "I ate" leaves the tag rule, and food goes to logMealByText.
 * With [opts.workoutAsk] (OI-538 Landing 3d-v) the workout ask is
 * WORKOUT_ASK_NEW.
 */
/**
 * OI-591: the water line both blocks held before (typed sizes; "1 bottle=750ml" while the app's
 * BOTTLE button logs 500 ml). It stays in the blocks so the frozen goldens keep their bytes; with
 * [opts.waterSizes] (the parity-text opt-in: it also carries the OI-604 draft-types swap below)
 * the builders replace it with waterSizesLine(), the app's own sizes (_shared/water_sizes.ts). Callers pass the parity-text switch (DISABLE_COACH_PARITY_TEXT_RULES
 * exactly "true" = this old line).
 */
export const WATER_LINE_OLD = "Water: 2 glasses=500ml, 1 bottle=750ml, 1 cup=250ml, 1 litre=1000ml.";

/**
 * OI-604: the tag draft saves minutes for cardio and no distance for any type
 * (lib/features/ai_coach/services/conversational_log_handler.dart `draftExerciseSets`,
 * `kDraftLoggingTypes`), so with the parity-text opt-in the type sentence says "cardio (minutes)"
 * and the example carries no distance. Each old string occurs once in each block (water_sizes_test.ts).
 */
export const DRAFT_TYPES_SENTENCE_OLD =
  "logging_type: weight_reps (weight+reps), bodyweight_reps (reps only), timed (duration), cardio (time/distance).";
export const DRAFT_TYPES_SENTENCE_NEW =
  "logging_type: weight_reps (weight+reps), bodyweight_reps (reps only), timed (duration), cardio (minutes).";
export const DRAFT_CARDIO_EXAMPLE_OLD = '"logging_type":"cardio","duration_mins":30,"distance_km":5}';
export const DRAFT_CARDIO_EXAMPLE_NEW = '"logging_type":"cardio","duration_mins":30}';

function draftTypesSwap(out: string): string {
  return swap(swap(out, DRAFT_TYPES_SENTENCE_OLD, DRAFT_TYPES_SENTENCE_NEW), DRAFT_CARDIO_EXAMPLE_OLD, DRAFT_CARDIO_EXAMPLE_NEW);
}

export function icbfLogInstructions(
  enabled: boolean,
  opts: { mealItems?: boolean; workoutAsk?: boolean; waterSizes?: boolean } = {},
): string {
  let out = icbfBlock(enabled);
  if (opts.waterSizes === true) out = draftTypesSwap(swap(out, WATER_LINE_OLD, waterSizesLine()));
  if (opts.mealItems === true) {
    out = swap(out, AI_FOOD_TAG_LINE, "");
    out = swap(out, TAG_RULES_WITH_ATE, TAG_RULES_WITHOUT_ATE);
    out = swap(out, ONE_TAG_LINE, ONE_TAG_LINE + AI_FOOD_TOOL_RULE);
  }
  return opts.workoutAsk === true ? swap(out, WORKOUT_ASK_OLD, WORKOUT_ASK_NEW) : out;
}

function icbfBlock(enabled: boolean): string {
  return `
${header(enabled)}
When the user explicitly states they ALREADY completed an action, embed ONE tag at the END of your response:
<ICBF_LOG>{"action":"log_water","data":{"ml":500}}</ICBF_LOG>
<ICBF_LOG>{"action":"log_weight","data":{"weight_kg":73.5}}</ICBF_LOG>
<ICBF_LOG>{"action":"log_food","data":{"food_name":"Dal Rice","meal_type":"lunch","quantity_g":200,"calories_estimate":280,"protein_estimate":9,"carbs_estimate":55,"fat_estimate":3}}</ICBF_LOG>
<ICBF_LOG>{"action":"log_sleep","data":{"duration_hrs":7,"quality":"good"}}</ICBF_LOG>
<ICBF_LOG>{"action":"log_measurement","data":{"type":"waist","value_cm":82}}</ICBF_LOG>
Measurement types: waist, chest, hips, arms. Convert inches to cm (multiply by 2.54).
Water: 2 glasses=500ml, 1 bottle=750ml, 1 cup=250ml, 1 litre=1000ml.
RULES:
- Only for CONFIRMED PAST actions (I drank, I weighed, I ate, I slept, my waist is). NEVER for future plans or questions.
- The tag is stripped server-side — do not mention it in your visible response.
- One tag per response maximum.

WORKOUT LOGGING — MULTI-TURN:
- If user says they finished a workout WITHOUT exercise details, ask them to describe exercises, sets, reps, weights. No tag yet.
- If user provides exercise details, parse them and emit:
<ICBF_LOG>{"action":"confirm_workout_log","data":{"exercises":[{"name":"Bench Press","logging_type":"weight_reps","sets":[{"weight_kg":80,"reps":8}]},{"name":"Push-ups","logging_type":"bodyweight_reps","sets":[{"reps":15}]},{"name":"Plank","logging_type":"timed","sets":[{"duration_secs":60}]},{"name":"Running","logging_type":"cardio","duration_mins":30,"distance_km":5}]}}</ICBF_LOG>
Parse "5x8 at 80kg" as 5 sets of 8 reps at 80kg. logging_type: weight_reps (weight+reps), bodyweight_reps (reps only), timed (duration), cardio (time/distance).
`;
}

/**
 * The ai-media-proxy ICBF substring (from "\n\nFITNESS DATA LOGGING" to the
 * end of its prompt concatenation), moved here verbatim. Only the header
 * line depends on [enabled]. With [opts.mealItems] (Landing 3b) the food
 * example carries items[] and the rules ask for one entry per food; the tag
 * stays the photo path's only meal door (this proxy offers no tools), so
 * "I ate" stays in the tag rule. With [opts.workoutAsk] (OI-538 Landing
 * 3d-v) the workout ask is WORKOUT_ASK_NEW.
 */
export function mediaIcbfLogInstructions(
  enabled: boolean,
  opts: { mealItems?: boolean; workoutAsk?: boolean; waterSizes?: boolean } = {},
): string {
  let out = mediaIcbfBlock(enabled);
  if (opts.waterSizes === true) out = draftTypesSwap(swap(out, WATER_LINE_OLD, waterSizesLine()));
  if (opts.mealItems === true) {
    out = swap(out, MEDIA_FOOD_TAG_LINE, MEDIA_FOOD_ITEMS_TAG_LINE);
    out = swap(out, ONE_TAG_LINE, ONE_TAG_LINE + MEDIA_FOOD_ITEMS_RULES);
  }
  return opts.workoutAsk === true ? swap(out, WORKOUT_ASK_OLD, WORKOUT_ASK_NEW) : out;
}

function mediaIcbfBlock(enabled: boolean): string {
  return "\n\n" + header(enabled) +
    "\nWhen the user explicitly states they ALREADY completed an action, embed ONE tag at the END of your response:" +
    '\n<ICBF_LOG>{"action":"log_water","data":{"ml":500}}</ICBF_LOG>' +
    '\n<ICBF_LOG>{"action":"log_weight","data":{"weight_kg":73.5}}</ICBF_LOG>' +
    '\n<ICBF_LOG>{"action":"log_food","data":{"food_name":"Dal Rice","meal_type":"lunch","quantity_g":200,"calories_estimate":280,"protein_estimate":9,"carbs_estimate":55,"fat_estimate":3}}</ICBF_LOG>' +
    '\n<ICBF_LOG>{"action":"log_sleep","data":{"duration_hrs":7,"quality":"good"}}</ICBF_LOG>' +
    '\n<ICBF_LOG>{"action":"log_measurement","data":{"type":"waist","value_cm":82}}</ICBF_LOG>' +
    "\nMeasurement types: waist, chest, hips, arms. Convert inches to cm (multiply by 2.54)." +
    "\nWater: 2 glasses=500ml, 1 bottle=750ml, 1 cup=250ml, 1 litre=1000ml." +
    "\nRULES:" +
    "\n- Only for CONFIRMED PAST actions (I drank, I weighed, I ate, I slept, my waist is). NEVER for future plans or questions." +
    "\n- The tag is stripped server-side — do not mention it in your visible response." +
    "\n- One tag per response maximum." +
    "\n\nWORKOUT LOGGING — MULTI-TURN:" +
    "\n- If user says they finished a workout WITHOUT exercise details, ask them to describe exercises, sets, reps, weights. No tag yet." +
    "\n- If user provides exercise details, parse them and emit:" +
    '\n<ICBF_LOG>{"action":"confirm_workout_log","data":{"exercises":[{"name":"Bench Press","logging_type":"weight_reps","sets":[{"weight_kg":80,"reps":8}]},{"name":"Push-ups","logging_type":"bodyweight_reps","sets":[{"reps":15}]},{"name":"Plank","logging_type":"timed","sets":[{"duration_secs":60}]},{"name":"Running","logging_type":"cardio","duration_mins":30,"distance_km":5}]}}</ICBF_LOG>' +
    '\nParse "5x8 at 80kg" as 5 sets of 8 reps at 80kg. logging_type: weight_reps (weight+reps), bodyweight_reps (reps only), timed (duration), cardio (time/distance).';
}

/** The rule for ai-proxy, which offers tools (plan §2.2). */
export const WRITE_CLAIM_RULE = `WRITE CLAIMS — NOTHING IS SAVED WHEN YOU REPLY:
- Anything you propose is NOT saved when you reply. What you proposed with a tool waits for the user to tap APPLY on its card. A workout tag waits for CONFIRM. A water, weight, food, sleep or measurement tag saves after a 5-second countdown unless the user taps SKIP. If you used a tool and a tag for the same item, use the APPLY line.
- Never say logged, saved, recorded, added, tracked, locked in, squared away, on the books or done, and never say swapped, paused, switched, moved, rescheduled, marked, completed, updated or all set, about anything you propose in this reply. Say it is queued, in these words: "Queued. Tap APPLY to log it." (a set or meal you proposed with a tool), "Queued. Tap CONFIRM to log it." (a workout tag), "Queued. It logs in 5 seconds unless you tap SKIP." (a water, weight, food, sleep or measurement tag), "Queued. Tap APPLY to confirm." (any other action you proposed with a tool). If you proposed two or more items and all were tool proposals, say "Queued. Tap APPLY on each card." once; if you mixed tools and tags, give each kind its own line. Put the queued line(s) FIRST in your reply (a countdown card starts when it appears). Only when swapWorkoutDays is the only thing you proposed, the DAY SWAP ROUTING sentence "Tap APPLY below to swap them." is your queued line and may come last; with other proposals, the lines above apply. For a template you proposed with a tool, say "Queued. Tap APPLY to save it."
- If the user asked you to log something and you proposed nothing, do not say anything was logged or queued. Say what you still need. For a workout with no sets, and only when the snapshot shows no entry for that exercise today: "Nothing logged yet. Send the sets and I'll queue it." If it does show one, ask only for the new sets.
- If the user asks whether something saved: if the snapshot shows that exact entry, say it is logged. If not, say: "Not in my data yet. If its card is still up, tap APPLY or CONFIRM on it." Do not queue it again unless they ask.
- Say something is logged only when the snapshot or a history tool's result already shows it.`;

/** The rule for ai-media-proxy, which offers no tools: no "tool" anywhere. */
export const MEDIA_WRITE_CLAIM_RULE = `WRITE CLAIMS — NOTHING IS SAVED WHEN YOU REPLY:
- Anything you propose is NOT saved when you reply. A workout tag waits for the user to tap CONFIRM. A water, weight, food, sleep or measurement tag saves after a 5-second countdown unless the user taps SKIP.
- Never say logged, saved, recorded, added, tracked, locked in, squared away, on the books or done, and never say swapped, paused, switched, moved, rescheduled, marked, completed, updated or all set, about anything you propose in this reply. Say it is queued, in these words: "Queued. Tap CONFIRM to log it." (a workout tag), "Queued. It logs in 5 seconds unless you tap SKIP." (a water, weight, food, sleep or measurement tag). If you proposed both kinds, give each its own line. Put the queued line(s) FIRST in your reply (a countdown card starts when it appears).
- If the user asked you to log something and you proposed nothing, do not say anything was logged or queued. Say what you still need. For a workout with no sets, and only when the snapshot shows no entry for that exercise today: "Nothing logged yet. Send the sets and I'll queue it." If it does show one, ask only for the new sets.
- If the user asks whether something saved: if the snapshot shows that exact entry, say it is logged. If not, say: "Not in my data yet. If its card is still up, tap APPLY or CONFIRM on it." Do not queue it again unless they ask.
- Say something is logged only when the snapshot already shows it.`;

/**
 * Appended unconditionally by the caller: "" when disabled, so the OFF prompt
 * is byte-identical (the separator lives inside the suffix).
 */
export function writeClaimSuffix(
  enabled: boolean,
  opts: { tools?: boolean; mealItems?: boolean } = {},
): string {
  if (!enabled) return "";
  const rule = opts.tools === false ? MEDIA_WRITE_CLAIM_RULE : WRITE_CLAIM_RULE;
  return "\n\n" + (opts.mealItems === true ? mealItemsSuffix(rule) : rule);
}

/**
 * True only when DISABLE_COACH_RECENT_ACTIONS_RULE is exactly "true". Read once
 * per request (OI-538 Landing 3c). It silences the guidance below; the
 * snapshot key itself is still sent by the app.
 */
export function isCoachRecentActionsRuleDisabled(
  get: (name: string) => string | undefined = (n) => Deno.env.get(n),
): boolean {
  return get("DISABLE_COACH_RECENT_ACTIONS_RULE") === "true";
}

/**
 * True only for an object snapshot whose `recent_actions` is an array holding
 * at least one entry that is an object with a string `result` (what the app's
 * CoachActionLog writes). Any other shape (a string, an array, null, a
 * non-array value, an empty list, a list of junk) is false (an array has no
 * `recent_actions`). Never throws.
 */
export function hasRecentActions(snapshot: unknown): boolean {
  if (snapshot === null || typeof snapshot !== "object") return false;
  const list = (snapshot as Record<string, unknown>).recent_actions;
  return Array.isArray(list) &&
    list.some((e) =>
      e !== null && typeof e === "object" && !Array.isArray(e) &&
      typeof (e as Record<string, unknown>).result === "string"
    );
}

/**
 * What the app records about the user's last plan changes (OI-538 Landing 3c,
 * app `CoachActionLog`). No word "tool": the media proxy offers none.
 */
export const RECENT_ACTIONS_ADDENDUM = `RECENT ACTIONS — WHAT THE USER'S LAST PLAN CHANGES DID:
- snapshot.recent_actions lists the plan changes the user applied or dismissed in the last 24 hours, newest first. Each entry's result is one of: applied (done; shown is the line the app showed), applied_in_part (some changes were made; not_applied names the days left out and why), changed_not_finished (something changed but none of the offered days were made; not_applied says why), nothing_changed (the user applied it and nothing changed), failed (nothing changed; error says why), declined (the user dismissed it; nothing changed).
- When the user asks about a change an entry lists, say what its result says, in plain words. For applied_in_part and changed_not_finished, name the days left out and the reason from not_applied. For failed, give the error. Never claim more than the entry says. An entry is in the snapshot, so for the change it lists it is the data the write-claims rule above asks for: say what it says instead of "Not in my data yet", and it replaces any earlier "Queued. Tap APPLY" line about that change in this conversation.
- recent_actions lists only plan changes (reschedules, hotel plans, plan rebuilds, goal switches, scheduled templates, injury changes) from the last 24 hours. A change it does not list may still have been applied: for an unlisted change the write-claims rule above applies.`;

/**
 * Appended unconditionally by each proxy after the write-claim suffix: "" unless
 * the write-claim rule is on, this rule's switch is off and the snapshot
 * carries a non-empty `recent_actions`, so every other prompt is byte-identical.
 */
export function recentActionsAddendum(
  writeClaimRuleOn: boolean,
  recentActionsRuleDisabled: boolean,
  present: boolean,
): string {
  if (!writeClaimRuleOn || recentActionsRuleDisabled || !present) return "";
  return "\n\n" + RECENT_ACTIONS_ADDENDUM;
}

/**
 * The ONE call each proxy makes per request (B-pass seat C): reads the switch
 * once, checks the snapshot, and returns the text plus both flags for the
 * size log. Behaviourally tested; each proxy's call text is pinned.
 */
export function recentActionsAddendumFor(
  writeClaimRuleOn: boolean,
  snapshot: unknown,
  get: (name: string) => string | undefined = (n) => Deno.env.get(n),
): { text: string; ruleDisabled: boolean; present: boolean } {
  const ruleDisabled = isCoachRecentActionsRuleDisabled(get);
  const present = hasRecentActions(snapshot);
  return {
    text: recentActionsAddendum(writeClaimRuleOn, ruleDisabled, present),
    ruleDisabled,
    present,
  };
}

/** The note on a queued tool's functionResponse (L1, plan §2.1). */
export const QUEUED_NOTE =
  "NOT saved yet. The user must tap APPLY on the card. Do not say it is logged, saved or done; say it is queued.";

// Exact substrings of the live tool descriptions this module rewrites. The
// test asserts each still exists, so a later edit fails loudly.
export const MEAL_OLD_CARD =
  "Always trivial-class — the user gets a 5-second auto-confirm card showing the parsed nutrition.";
export const MEAL_NEW_CARD =
  "The user gets a card showing the parsed nutrition and must tap APPLY to log it.";
export const MEAL_OLD_LOG = "and log it to the user's nutrition for today";
export const MEAL_NEW_LOG = "and queue it for the user's nutrition today";
export const TEMPLATE_OLD_EXAMPLE =
  "'Saved! Want me to schedule it for Mon/Wed/Fri?'";
export const TEMPLATE_NEW_EXAMPLE =
  "'Queued. Tap APPLY to save it. Want me to schedule it for Mon/Wed/Fri?'";

/**
 * The tool list the model is offered. Enabled: COPIES of logMealByText and
 * scheduleTemplate with their write claims rewritten (a typed meal waits for
 * APPLY; it has no countdown). Disabled: the input array itself, so the
 * declarations are byte-identical.
 */
export function applyWriteClaimDescriptions<T extends ToolDefinition<any>>(
  tools: T[],
  enabled: boolean,
  opts: { mealItems?: boolean } = {},
): T[] {
  if (!enabled) {
    // OI-348 Landing 3b (B-pass F4): with the meal-items rule ON, food goes
    // only through logMealByText and its card waits for APPLY, so its
    // "5-second auto-confirm" line is false even with the write-claim rule
    // off. Only that sentence changes; the meal rule OFF keeps the input
    // array itself.
    if (opts.mealItems !== true) return tools;
    return tools.map((t) =>
      t.name === "logMealByText"
        ? { ...t, description: swap(t.description, MEAL_OLD_CARD, MEAL_NEW_CARD) }
        : t
    );
  }
  return tools.map((t) => {
    if (t.name === "logMealByText") {
      return {
        ...t,
        description: t.description
          .replace(MEAL_OLD_CARD, MEAL_NEW_CARD)
          .replace(MEAL_OLD_LOG, MEAL_NEW_LOG),
      };
    }
    if (t.name === "scheduleTemplate") {
      return {
        ...t,
        description: t.description.replace(
          TEMPLATE_OLD_EXAMPLE,
          TEMPLATE_NEW_EXAMPLE,
        ),
      };
    }
    return t;
  });
}
