// supabase/functions/_shared/plan_change_claim.ts
//
// OI-767 (plan docs/plans/coach-says-and-does.md, 2): "I am modifying your upcoming workouts. Review the changes." with
// no tool called, so with no card and no change: four to five times of twelve about a shoulder or a knee (live,
// 2026-12-27). The prompt forbids it. So the loop reads the answer: a claim without a card is given back to the model
// once, and what still claims it is answered by the code.
//
// Read sentence by sentence. A change of an earlier day ("yesterday I moved ..."), a condition ("once your plan is
// updated") and an offer ("tell me and I will adjust it") are no claims. Hinglish claims are read in one shape only.
//
// The model also writes the call into a log tag (`<ICBF_LOG>{"action":"modifyWorkoutForInjury"...}`; live, three of five,
// 2026-12-27). The app makes a card of its own six log tags only and drops any other, so such a tag is no card.
// Kill switch DISABLE_COACH_PLAN_CLAIM_CHECK (exactly "true" disables).

export const planClaimCheckOff = (get: (name: string) => string | undefined = (n) => Deno.env.get(n)): boolean =>
  get("DISABLE_COACH_PLAN_CLAIM_CHECK") === "true";

const PLAN = "(?:work ?outs?|plan|schedule|sessions?|training|exercises?|movements?|week|days?|split|routine)";
/** What is changed is not a thought: "I've changed my mind about your plan". */
const NOT_A_THOUGHT = "(?! (?:my|the) (?:mind|advice|answer|view|expectations?|tone|numbers?|recommendations?|suggestions?|idea|approach|order|notes?|target|understanding|record)\\b)(?! that with\\b)";
/** An "I" that did or does it; not "you can", "I can", nor "I will". */
const I_DO = "\\bi(?:['’]m| am|['’]ve| have)(?: (?:now|also|just|already|going to|gonna|gone ahead and))* ";
/** Words that say a change and hardly anything else. */
const CHANGE = "(?:adjust|modif(?:y|i)|chang|swap|replac|remov|rearrang|reschedul|rebuil[dt]|updat|rework|lighten|shorten|strip|drop|adapt|regenerat)\\w*";
const CHANGED = "(?:adjusted|modified|changed|swapped|replaced|removed|rearranged|rescheduled|rebuilt|updated|reworked|lightened|shortened|stripped|dropped)";
/** Words with many uses ("moving on", "taking your sleep into account"): only with the plan right behind them. */
const WEAK = "(?:mov(?:e|ed|ing)|shift(?:ed|ing)?|clear(?:ed|ing)?|reduc(?:e|ed|ing)|lower(?:ed|ing)?|paus(?:e|ed|ing)|cut|cutting|set|setting|put|(?:scal(?:e|ed|ing)|dial(?:l?ed|l?ing)?)(?: (?:back|down))?)";
const THE_PLAN = "(?:your|the|today['’]?s|tomorrow['’]?s|this|next|all|[a-z]+day['’]s) (?:[\\w'’-]+ ){0,3}" + PLAN + "\\b";
const CLAIM = new RegExp(
  [
    I_DO + CHANGE + NOT_A_THOUGHT + "\\b[^\\n]{0,80}\\b" + PLAN + "\\b", "\\bi (?:have |just |also |now )*" + CHANGED + NOT_A_THOUGHT + "\\b[^\\n]{0,80}\\b" + PLAN + "\\b",
    I_DO + WEAK + " " + THE_PLAN, "\\bi (?:just |also |now )*(?:moved|shifted|cleared|reduced|lowered|paused|cut|set|put|(?:scaled|dial(?:l?ed)?) (?:back|down)) " + THE_PLAN,
    // "I swapped the overhead press for lateral raises": no word of the plan, the change all the same.
    "\\bi(?:['’]ve| have)?(?: (?:now|also|just|gone ahead and))* (?:swapped|replaced) (?!that\\b|(?:the|my) order\\b)[^.!?\\n]{3,60} (?:for|with|by)\\b",
    // The subject dropped, and a promise without a condition.
    "^(?:done[,.!]? |ok(?:ay)?,? |now )?(?:modifying|adjusting|swapping|updating|rescheduling|changing|reworking|rearranging) " + THE_PLAN + "(?![^\\n]{0,30} (?:is|are|can|may|might|would|will) )",
    "^(?:done[,.!]? |ok(?:ay)?,? |so )?(?:i(?:['’]ll| will)|let me)(?: now| just| also| go ahead and)* (?:modify|adjust|adapt|swap|change|update|rework|rebuild|rearrange|reschedule|lighten|move) " + THE_PLAN + "(?!.*\\b(?:if|once|when|after|tell me|let me know)\\b)",
    // "I've taken the overhead press out of your workout."
    "\\bi(?:['’]m| am|['’]ve| have)?(?: (?:now|also|just))* (?:tak(?:ing|en)|took|cut(?:ting)?|pull(?:ing|ed)) [^\\n]{0,60}\\b(?:out of|from) " + THE_PLAN,
    "\\b(?:while|as) i (?:adjust|modify|change|swap|update|rework|rearrange|move|reschedule) " + THE_PLAN,
    "\\bi(?:['’]m| am|['’]ve| have)?(?: (?:now|also|just))* (?:made|making|applied|applying|queued|queuing|queueing) (?:(?:the|a|an|some|these|those|all|your|that) )?(?:\\w+ )?(?:changes?|adjustments?|modifications?|swaps?)\\b(?! to my\\b)", "\\b(?:changes?|adjustments?|modifications?) (?:are |is |have been |has been )?(?:applied|made|queued)\\b(?! by\\b)",
    "\\byour (?:\\w+ ){0,3}" + PLAN + " (?:has been|have been|was|were) (?:now |just |already )*" + CHANGED + "\\b", "\\b(?:plan|work ?outs?|schedule|sessions?|routine) (?:is |are )?(?:now |all )?" + CHANGED + "\\b", "\\b(?:plan|work ?outs?|sessions?) (?:is|are) now (?:\\w+ )?(?:lighter|shorter)\\b",
    "\\bi(?:['’]ve| have)? (?:put|set) (?:\\w+ ){1,3}(?:on|for) (?:mon|tues|wednes|thurs|fri|satur|sun)day\\b",
    "\\b(?:tap|press|hit|click) (?:on )?(?:the )?apply\\b",
    "\\bi(?:['’]ve| have)? made " + THE_PLAN + " (?:\\w+ )?(?:lighter|shorter|easier)\\b",
    "\\breview the (?:\\w+ ){0,3}(?:diff|changes?|modifications?|adjustments?)\\b(?! in your (?:sleep|weight|mood|food|diet|steps|numbers|measurements)\\b)", "\\bconfirm (?:this|the) (?:change|changes|adjustments?|modifications?)\\b", "\\bhere(?:['’]s| is) (?:the|your) (?:new|updated|modified|adjusted|revised) (?:lay|plan|schedule|work ?outs?|sessions?|week)\\b",
    "\\bmain(?:e|ne) [^\\n]{0,40}\\b" + PLAN + "\\b[^\\n]{0,30}\\b(?:badal|change|update|adjust|swap|modify|hata) ?(?:kar )?(?:diy?a|di|diye|raha|rahi)\\b",
    "\\breview (?:the|your) (?:new|updated|modified|adjusted|revised) " + PLAN + "\\b",
    // "I've logged your water and updated your plan."
    "\\bi(?:['’]ve| have)? \\w+ [^\\n]{0,40}\\band (?:also |then )?" + CHANGED + NOT_A_THOUGHT + " " + THE_PLAN,
    // The profile is written by the same card.
    "\\bi(?:['’]ve| have)?(?: (?:now|also|just))* (?:flagged|updated|marked|changed)" + NOT_A_THOUGHT + " [^\\n.]{0,40}\\b(?:your profile|injury (?:status|list|profile))\\b",
    "\\bi(?:['’]ve| have)?(?: (?:now|also|just))* (?:logged|noted|added|recorded|saved) [^\\n.]{0,60}\\b(?:in|to|on|into) your profile\\b",
    // "It is noted in your profile" may be true of an old one; "Logged to your profile." is this answer's.
    "^(?:logged|noted|added|recorded|saved)(?: \\w+){0,4} (?:in|to|on|into) your profile\\b",
  ].join("|"),
  "i",
);
/** A sentence about another time, a condition, or a no. */
const NOT_NOW = /\bi (?:\w+ed|swapped) (?!.*\bto\b)[^.!?]*\bon (?:mon|tues|wednes|thurs|fri|satur|sun)day\b|\b(?:was|were) \w+ (?:on|last|in) (?:\w+day|week|month|\w+uary)\b|\b(?:every|each|weekly|monthly|usually|always)\b|^on \w+day,? i \w+ed\b|\b(?:yesterday|last (?:week|time|month|night)|earlier (?:today|this week)|ago|previously)\b|^(?:if|once|when|after|until|unless|before|make sure|nothing|no changes?)\b|\b(?:nothing|not|never|n['’]t|no) (?:\w+ ){0,4}(?:changed?s?|been|modified|updated|adjusted)\b|\b(?:changed|adjusted|modified|updated|moved) (?:nothing|no)\b/i;
/** Talk of food: "I've swapped the rice for quinoa to match your training days". */
const FOOD = /\b(?:rice|quinoa|roti\w*|dal|paneer|chicken|eggs?|oats|milk|dairy|recipes?|portions?|meals?|breakfast|lunch|dinner|snacks?|calories|carbs?|protein|diet|food)\b/i;
const OF_TRAINING = /\b(?:work ?outs?(?! days?\b)|sessions?|exercises?|schedule|squats?|press|deadlifts?|rows?|curls?|raises?|bench)\b/i;
/** The tools that change the plan, by their names without case and underscores: the model writes them in both ways. */
const PLAN_TOOLS: ReadonlyMap<string, string> = new Map(
  ["modifyWorkoutForInjury", "swapExercise", "rescheduleWeek", "shortenWorkout", "swapWorkoutDays", "generateHotelWorkout", "createCustomExercise", "createCustomTemplate", "scheduleTemplate", "regeneratePlanBlock", "switchGoal"].map((n) => [n.toLowerCase(), n]),
);
function toolNamed(text: string): string | null {
  for (const word of text.match(/[A-Za-z_]+/g) ?? []) {
    const name = PLAN_TOOLS.get(word.replaceAll("_", "").toLowerCase());
    if (name !== undefined) return name;
  }
  return null;
}

/** The tags the app makes a card of (`PendingLogActionsNotifier`); it drops any other without a word. */
export const APP_LOG_TAGS: ReadonlySet<string> = new Set(["log_water", "log_weight", "log_food", "log_sleep", "log_measurement", "confirm_workout_log"]);
/** One that is not closed ends with its last bracket, else with its line: what follows is the answer. */
const TAG = /<ICBF_LOG>(?:(?:(?!<ICBF_LOG>)[\s\S])*?<\/ICBF_LOG>|(?:(?!<ICBF_LOG>)[^\n])*\}|(?:(?!<ICBF_LOG>)[^\n])*)/gi;
/** Read as `extractLogActions` reads it: closed, in capitals, JSON with an action and its data. */
function isAppTag(tag: string): boolean {
  try {
    const { action, data } = JSON.parse(/^<ICBF_LOG>([\s\S]*)<\/ICBF_LOG>$/.exec(tag)?.[1] ?? "");
    return APP_LOG_TAGS.has(action) && typeof data === "object" && !Array.isArray(data) && Object.keys(data).length > 0;
  } catch {
    return false;
  }
}
/** [text] without the tags the app drops: nobody should see one, and no card comes of it. */
export const withoutDeadTags = (text: string): string => text.replace(TAG, (tag) => isAppTag(tag) ? tag : "").trim();
/** Whether a card of a log comes of a tag in [text]. */
export const hasLogTag = (text: string): boolean => (text.match(TAG) ?? []).some(isAppTag);

/** The card of a tool that logs the same as a tag: with it the tag is no second one. */
const CARD_OF: Readonly<Record<string, string>> = { log_food: "log_meal_by_text", confirm_workout_log: "log_set" };
const actionOf = (tag: string): string => JSON.parse(tag.replace(/<\/?ICBF_LOG>/g, "")).action;
/** "I did not log it", "nothing was logged", "that is already logged", "want me to log it?": the sentence takes a log back, or only offers it. */
const TAKEN_BACK = new RegExp(
  [
    "\\b(?:not|(?:did|could|do|does|was|is|has|have|will|would|wo|ca)n['’]?t|cannot|unable to|nothing|cancel|skip)(?! (?:else|forget)\\b)(?: (?:was|is|has been|have been))? (?:\\w+ ){0,2}log(?:ged)?\\b(?![^.!?\\n]{0,20}\\b(?:yet|until|unless)\\b)",
    "\\balready (?:been )?logged\\b",
    "\\b(?:want|like|should|shall) (?:me |i |to ){1,2}log\\b[^.!\\n]*\\?",
    "\\bi(?:['’]ll| will) log (?:\\w+ ){0,5}(?:once|when|after|if)\\b",
  ].join("|"),
  "i",
);
/** "Logged.", "I've logged it", "your lunch is logged"; "queued" is said of the plan's card. */
const SAYS_LOGGED = /^(?:done|ok|okay)?[,.! ]*logged\b|\bi(?:['’]ve| have)? (?:just |now )?logged\b|\b(?:is|are|has been|have been) (?:now )?logged\b/i;
/** What a sentence about a log can name. */
const NAMED: Readonly<Record<string, RegExp>> = {
  log_water: /\b(?:water|pa+ni|hydration|ml|lit(?:er|re)s?)\b/i,
  log_weight: /\b(?:body ?)?weight\b/i,
  log_food: /\b(?:food|meals?|breakfast|lunch|dinner|snacks?|calories|protein)\b/i,
  log_sleep: /\bsleep\b/i,
  log_measurement: /\b(?:measurements?|waist|hips|neck|cm)\b/i,
  confirm_workout_log: /\b(?:workouts?|sessions?|sets?|reps|exercises?|lifts?)\b/i,
  "": /\b(?:plan|schedule|injury|pain)\b/i,
};
/**
 * Whether [answer] takes the log of [action] back. A sentence that names something else is not about it; "Logged your
 * lunch. Want me to log dinner too?" logged it; "Queued. I did not log your water." did not: by its name counts first.
 */
function takesBack(answer: string, action: string): boolean {
  const names = (s: string) => NAMED[action].test(s), taken = (s: string) => TAKEN_BACK.test(s);
  const about = answer.split(/(?<=[.!?\n])\s+/).filter((s) => names(s) || !Object.values(NAMED).some((n) => n.test(s)));
  const byName = about.some((s) => names(s) && taken(s) && !s.includes("?"));
  return about.some(taken) && !about.some((s) => SAYS_LOGGED.test(s) && !taken(s) && (names(s) || !byName));
}
/**
 * [reply] with the logs that the model wrote beside a tool's call ([before], the turns before it, in order): only the
 * last turn is the answer, so "I drank 500 ml and my knee is sore" got the plan's card and lost the water. Of each kind
 * the last turn that has it counts (it may correct the one before), with all its tags; none that the answer has itself or takes back, and none that a
 * card in [cards] stands for. An answer in [stands] was sent back by the app, not by the user: its log would have counted
 * as it was, so no word of the last answer ("your water is already logged") takes it back.
 */
export function withLogsOf(before: readonly string[], reply: string, cards: readonly string[] = [], stands: readonly string[] = []): string {
  const answer = reply.replace(TAG, "").trim();
  const has = new Set((reply.match(TAG) ?? []).filter(isAppTag).map(actionOf)), lost: string[] = [];
  for (const turn of [...before].reverse()) {
    const tags = [...new Set((turn.match(TAG) ?? []).filter(isAppTag))]
      .filter((t) => !has.has(actionOf(t)) && !cards.includes(CARD_OF[actionOf(t)]) && (stands.includes(turn) || !takesBack(answer, actionOf(t))));
    lost.unshift(...tags);
    for (const t of tags) has.add(actionOf(t));
  }
  return lost.length === 0 ? reply : `${reply.trim()}\n\n${lost.join("\n")}`;
}

/** Cards of a log: they stand under an answer and change nothing in the plan. */
export const LOG_CARDS: ReadonlySet<string> = new Set(["log_set", "log_meal_by_text"]);
/** What an answer says of the card under it ... */
const OF_THE_CARD = /\b(?:apply|review|confirm|card|queued|logged?)\b/i;
/** ... unless the same sentence changes the plan. "Updated your workout" may be the log, "updated your plan" is not. */
const THE_PLAN_ITSELF = "(?:plan|schedule|sessions|workouts|routine|split|week|days)";
const NOT_OF_THE_CARD = new RegExp(
  [
    I_DO + "(?:adjust|modif(?:y|i)|swap|replac|remov|rearrang|reschedul|rebuil[dt]|rework|lighten|shorten)\\w*\\b[^\\n]{0,80}\\b" + PLAN + "\\b",
    "\\b(?:adjust|modif(?:y|i)|chang|updat|mov|shift)(?:ed|ing|ying|ied)\\b[^\\n]{0,60}\\b" + THE_PLAN_ITSELF + "\\b",
    "\\b" + THE_PLAN_ITSELF + " (?:is|are|has been|have been|was|were) (?:now |just |already )*" + CHANGED + "\\b",
  ].join("|"),
  "i",
);
/** A tool that is offered, or not there, is not called. */
const OFFERED = /\b(?:can|could|would|if|when|want|may|might|should|shall|ask|tell me|let me know|say (?:the word|so|yes)|cannot|not|never|no)\b|n['’]t\b|\bi['’]d\b/i;
/** The condition may stand right behind the call: "I'll call name(...) once you tell me how bad it is". */
const ON_CONDITION = /^[\s,;:.*`-]*(?:but )?(?:only )?(?:once|if|when|as soon as|after|unless|until) (?:you|i|we)\b/i;
/** The brackets of a call with what is in them, up to three deep. */
const ARGUMENTS = "\\((?:[^()\\n]|\\((?:[^()\\n]|\\([^()\\n]*\\))*\\))*\\)";

/** The app's own card, which does wait there. */
const ON_HOME = /\bon (?:your|the) home(?: screen| tab)?\b/i;

const sentencesOf = (line: string): string[] => line.split(/(?<=[.!?])\s+/);
function isClaim(sentence: string, besideALog: boolean): boolean {
  const s = sentence.replace(/[*`]/g, "").replace(/[ \t]+/g, " ").replace(/^\s*(?:[-•]|\d+[.)])\s*/, "").trim();
  if (toolNamed(s) !== null && !OFFERED.test(s)) return true;
  if (besideALog && OF_THE_CARD.test(s) && !NOT_OF_THE_CARD.test(s)) return false;
  if (ON_HOME.test(s) && OF_THE_CARD.test(s) && !NOT_OF_THE_CARD.test(s)) return false;
  return CLAIM.test(s) && !NOT_NOW.test(s) && !(FOOD.test(s) && !OF_TRAINING.test(s));
}

/**
 * The plan tool whose call [text] writes out: in a tag the app drops, or as `name(...)`. The model has chosen it, so the
 * call may be asked of it. A name in a sentence is no call: it may be an offer, a question or a no.
 */
export function planCallWritten(text: string): string | null {
  for (const tag of text.match(TAG) ?? []) if (!isAppTag(tag)) { const name = toolNamed(tag); if (name !== null) return name; }
  for (const s of text.replace(TAG, "\n").replace(/[*`]/g, "").split("\n").flatMap(sentencesOf)) {
    for (const m of s.matchAll(/([A-Za-z_]+)\s?\(/g)) {
      const name = toolNamed(m[1]);
      // Its arguments are no part of the sentence: `(notes: "hurts when squatting")`.
      const behind = s.slice(m.index).replace(new RegExp(`^[A-Za-z_]+\\s?${ARGUMENTS}`), "");
      if (name !== null && !OFFERED.test(s.slice(0, m.index)) && !ON_CONDITION.test(behind)) return name;
    }
  }
  return null;
}

const CALL_AT_THE_START = new RegExp(`^[ \\t]*(?:[-•*]|\\d+[.)])?[ \\t]*[*\`]*[\\w.]+[*\`]*\\s?${ARGUMENTS}[*\`.]*[ \\t]*`, "gm");
/** [text] without calls that are written out, brackets and all: code is not for the user. What stands behind one stays. */
export const withoutWrittenCalls = (text: string): string =>
  text.replace(CALL_AT_THE_START, (call) => [...call.replace(/[*`]/g, "").matchAll(/([A-Za-z_]+)\s?\(/g)].some((m) => toolNamed(m[1]) !== null) ? "" : call).replace(/\n{3,}/g, "\n\n").trim();

/** An answer that sends them for help stands as it is: no second try and no card in its place. */
export const sendsForHelp = (text: string): boolean => /(?<![\d.])(?:112|108|911)(?![\d.]?\d| ?(?:kgs?|g|lbs?|cm|ml|mg|kcal|cal|calories|bpm|reps?|steps)\b)|\bemergency\b|\bambulance\b|\bhospital\b|\bcasualty\b|\burgent care\b/i.test(text);

/**
 * Whether [text] says that the plan is changed, being changed, or waiting to be confirmed; a call that is written out
 * says it too, and a tool's name that is not only offered. With [besideALog], or a log's tag in it, a card of a log
 * stands under it: what the answer says of that card is no claim.
 */
export function claimsPlanChange(text: string, besideALog = false): boolean {
  if (planCallWritten(text) !== null) return true;
  const beside = besideALog || hasLogTag(text);
  return text.replace(TAG, "\n").split("\n").flatMap(sentencesOf).some((s) => isClaim(s, beside));
}

/** Given to the model in the user's place, once. */
export const NO_TOOL_WAS_CALLED =
  `[A check by the app, not the user's words.] You called no tool in that answer, so nothing is changed or queued by it, and the user sees no card. If you spoke of a change that was made on an earlier day, that stays true: say it again, with the day. If they told of a new pain or injury or asked for a change, and you have a tool for it, call it now (never for the chest, the breath or a faint: that is a doctor's, not a tool's); when they did not say how bad it is, take "moderate". If you have none for it, or none is needed, answer their message again: do not say or suggest that anything is changed now, will be changed or waits for them, and write no tool's name.`;

/** Added when that answer held a log: the app keeps it over the second try (withLogsOf). */
export const YOUR_LOG_STANDS = "Only the log in that answer is kept, and the user sees its card.";

/** True of every answer without a card of the plan: beside a log's tag, and in the chat over a photo, which has no tools. */
export const NOTHING_CHANGED = "To be clear: nothing in your plan has changed with this message.";
export const NOTHING_CHANGED_LINE = `${NOTHING_CHANGED} To change it, tell me what hurts and how bad it is, or what you want changed.`;
/** Under one that sends them for help: it asks nothing of them. The model wrote "I have logged this injury to your profile" there (2026-12-28). */
export const NOTHING_CHANGED_LINE_HELP = "To be clear: nothing in your plan or your profile has changed with this message.";
/** Under an answer whose only card is a log. */
export const NOTHING_ELSE_LINE = "To be clear: only what the card shows is waiting for you. Nothing in your plan has changed.";
/** For who has no tool that works around an injury (PRO): no promise that cannot be kept. */
export const NOTHING_CHANGED_LINE_FREE = `${NOTHING_CHANGED} Leave out what hurts, and see a doctor when it stays.`;

/** [reply], made of [raw], in the chat over a photo: it has no tools, so no plan is changed by it. */
export const withNothingChanged = (raw: string, reply: string, get?: (name: string) => string | undefined): string =>
  !planClaimCheckOff(get) && claimsPlanChange(raw) ? `${reply.trim()}\n\n${NOTHING_CHANGED}` : reply;
