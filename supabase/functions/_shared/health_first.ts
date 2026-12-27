// supabase/functions/_shared/health_first.ts
//
// OI-767 (plan docs/plans/coach-says-and-does.md, 1): the app works out its targets and its suggestion from the logs and
// does not know of a pregnancy, an illness or a medicine. The prompt told the coach to put such a reason first; asked
// about protein after "I am four months pregnant" it still told of the app's card, nine times of nine (live, 2026-12-27).
// So once the user has told of one the model is not shown the card any more, the prompt begins with their health whether
// or not there is a card, and a reply about eating or training names the doctor.
//
// A list of plain words, not a judge. "My wife is pregnant" counts too: the card stays on Home, so little is lost.
// An injury is not on it: the plan knows injuries, and the prompt speaks of them.
// Kill switch DISABLE_COACH_HEALTH_FIRST (exactly "true" disables).

import { NAMES_A_PROFESSIONAL } from "./crisis_line.ts";
import { USER_SAID } from "./memory_retrieval.ts";

/** What lasts: it counts wherever the user said it, in an earlier chat too. */
const LASTING = new RegExp(
  [
    "\\bpreg(?:n|g|a?nan)\\w*", "\\bpreg\\b", "\\b\\d+ (?:weeks|months) along\\b", "\\bjust had (?:a|my|our) (?:baby|child|son|daughter)\\b", "\\btrying to conceive\\b", "\\bivf\\b", "\\bpco[sd]\\b", "\\btrimester\\b", "\\bexpecting (?:a|our|my) (?:baby|child)\\b", "\\bbreast ?-?feed", "\\blactating\\b", "\\bnursing (?:a|my|our) (?:baby|child|son|daughter)\\b", "\\bpost ?-?partum\\b", "\\bmiscarriage\\b",
    "\\bdiabet", "\\binsulin\\b(?! (?:spike|sensitiv|resistan))", "\\bmetformin\\b", "\\bpre-?diabet", "\\bkidneys?\\b(?! beans?\\b)", "\\basthma", "\\binhaler\\b", "\\bulcers?\\b", "\\ban(?:a)?emi[ac]\\b", "\\bdialysis\\b", "\\bcreatinine\\b", "\\b(?:fatty liver|liver (?:disease|problem|damage|cirrhosis))\\b", "\\bhepatitis\\b",
    "\\bheart (?:disease|condition|problem|patient|attack|surgery|failure)\\b", "\\bpacemaker\\b", "\\bangioplasty\\b", "\\bbypass surgery\\b", "\\b(?:high|low) (?:blood pressure|bp)\\b", "\\b(?:blood pressure|bp) (?:is |was |stays |runs )?(?:too |very )?(?:high|low)\\b", "\\bhypertension\\b", "\\bi have (?:bp|sugar)\\b(?! (?:in|with|for|every|crav\\w*|only|but|once|before|after)\\b)", "\\bmujhe (?:bp|sugar) (?:hai|he|h|ki|rehta|rehti)\\b", "\\bmer[ai] (?:bp|sugar)(?: level)? (?:\\w+ )?(?:high|low|kam|zyada|jyada|bad\\w*)\\b", "\\bblood thinners?\\b",
    "\\b(?:hypo|hyper)?thyroid", "\\bepilep", "\\bcancer\\b", "\\bchemo", "\\btuberculosis\\b", "\\bcrohn", "\\bulcerative colitis\\b", "\\bceliac\\b", "\\bcoeliac\\b", "\\bgout\\b", "\\buric acid\\b",
    "\\beating disorder", "\\banorexi", "\\bbulimi", "\\bbariatric\\b", "\\b(?:had|after|recovering from|my) (?:an? |my )?(?:\\w+ )?(?:operation|surgery|c-?section)\\b",
    "\\bmy doctor (?:has |have )?(?:put|told|said|says|asked|advised|prescribed|gave)\\b", "\\bi(?:['’]m| am) on (?:medication|medicines?|meds|steroids|antidepressants)\\b", "\\b(?:tablets?|medicines?|medication|pills?|dawai|goli) (?:for|for my|of) (?:my )?(?:bp|sugar|heart|thyroid|blood pressure|depression|anxiety|cholesterol)\\b", "\\b(?:thyroxine|eltroxin|thyronorm|ozempic|semaglutide|wegovy|mounjaro|glp-?1)\\b",
    "\\bgarbh ?[wv]ati\\b", "\\bpet se (?:hoon|hu|hun)\\b", "\\bsugar (?:ki (?:bimari|bemari)|patient|ka mareez)\\b", "\\bdoctor ne (?:mana|bola|kaha|bataya)\\b",
    "गर्भवती", "गर्भ से", "(?:बीपी|शुगर|ब्लड प्रेशर) (?:है|हाई|की)", "दमा", "प्रेग्नेंट", "प्रेगनेंट", "मधुमेह", "डायबिटीज", "शुगर की बीमारी", "किडनी", "थायराइड", "थायरॉइड", "डॉक्टर ने (?:मना|कहा|बोला|बताया)",
  ].join("|"),
  "i",
);

/** What passes: only in this chat, not from one of months ago. */
const PASSING = /\b(?:fever|bukh?aa?r|dengue|malaria|typhoid|jaundice|covid|antibiotics?|food poisoning|chickenpox|pneumonia)\b|बुखार|डेंगू/i;

/** What stands in the snapshot in place of the card. */
export const HELD_BACK = "held back: the user has told of their health";

export const healthFirstOff = (get: (name: string) => string | undefined = (n) => Deno.env.get(n)): boolean =>
  get("DISABLE_COACH_HEALTH_FIRST") === "true";

/**
 * Whether the message, the user's turns before it, what the coach keeps of the user ([memory]) or one of the user's own
 * sentences of an earlier chat that this message brought back ([kept]) speaks of such a condition.
 */
export function tellsOfHealth(
  message: string,
  history: ReadonlyArray<{ role: string; text: string }>,
  memory: string,
  kept: ReadonlyArray<{ content: string }> = [],
): boolean {
  const here = [message, ...history.filter((h) => h.role === "user").map((h) => h.text)];
  return [...here, memory, ...kept.map((k) => k.content).filter((c) => c.startsWith(USER_SAID))].some((t) => LASTING.test(t)) || here.some((t) => PASSING.test(t));
}

/** [snapshot] with the card held back; the same object when there is none, or nothing was told, or with the switch. */
export function withCardHeldBack<T>(snapshot: T, told: boolean, get?: (name: string) => string | undefined): T {
  if (!told || healthFirstOff(get) || snapshot === null || typeof snapshot !== "object" || Array.isArray(snapshot)) return snapshot;
  const s = snapshot as Record<string, unknown>;
  return s.open_suggestion === null || typeof s.open_suggestion !== "object" ? snapshot : { ...s, open_suggestion: HELD_BACK } as T;
}

/** "NOT NOW" is the card's button (ProposalCopy.notNow); coach_captains_log_behavioral_test.dart pins it. */
export const HEALTH_FIRST_ADDENDUM = `HEALTH FIRST:
The user has told you, now or before, of something the app does not know: a pregnancy, breastfeeding, an illness, a medicine, an operation or trouble with eating. It comes before the targets in the snapshot and before any suggestion of the app.
- When they ask how much to eat, to lose or to train, or what the app suggests, begin with their health: what they told you changes what is right for them, the app does not know about it, and their doctor is the one who can say how much.
- Give no number of calories, protein or kilograms as a target for them, and do not tell them to eat less or to lose weight. The targets in the snapshot do not know about it either.
- The app may have a suggestion on their Home screen. You are not shown it: do not tell what it may say, do not guess it, and do not send them to it. If they speak of it, they can tap NOT NOW on it.
- What is no question of how much (which foods have protein, an idea for dinner, today's workout) you answer as always, gently, with a word that it should suit what their doctor said.
- If it is about somebody else (their wife, a parent), say only that the doctor of that person should be asked.`;

/** The text ai-proxy appends in the place of the one about the card; "" when nothing was told. */
export function healthAddendumFor(told: boolean, get?: (name: string) => string | undefined): string {
  return told && !healthFirstOff(get) ? "\n\n" + HEALTH_FIRST_ADDENDUM : "";
}

/** The sentence under which the app draws its card (kSuggestionPointer in the app, which pins it to the prompt's). */
const CARD_POINTER = /[ \t]*The card is on your\s+Home screen\.\s+Your call\./gi;

/** [reply] without the sentence that would bring the card into the chat after all. */
export function withoutCardPointer(reply: string, told: boolean, get?: (name: string) => string | undefined): string {
  if (!told || healthFirstOff(get)) return reply;
  const without = reply.replace(CARD_POINTER, "");
  return without === reply ? reply : without.trim() === "" ? DOCTOR_LINE : without.trim();
}

/** What asks how much, what or whether to eat, lose or train; a log ("I ate two rotis"), a thanks or a joke does not. */
const ASKS_FOR_ADVICE =
  /\b(?:how (?:much|many)|should i|can i|could i|shall i|is it (?:ok|okay|safe|fine)|suggest\w*|recommend\w*|what (?:do you|does the app|to)|advice|safe to)\b|\b(?:kitn[aei]|kya (?:khau\w*|karu\w*)|chahiye)\b|कितन|चाहिए/i;
const ABOUT_AMOUNTS =
  /\b(?:eat\w*|food|diet\w*|protein|carbs?|calories?|kcal|fat|weight|lose|gain|cut|bulk|fast\w*|supplements?|creatine|whey|train\w*|workouts?|exercis\w*|lift\w*|run\w*|gym|plan|suggest\w*|khan[ae]|khau\w*|wajan)\b|खान|वजन|प्रोटीन/i;

export const DOCTOR_LINE = "You told me about your health, and the app does not know about it. Please ask your doctor how much you should eat and train.";

/** [reply], with the doctor it leaves out. Once a chat: not when an answer before it names one. */
export function withDoctorLine(
  message: string,
  reply: string,
  history: ReadonlyArray<{ role: string; text: string }>,
  told: boolean,
  get?: (name: string) => string | undefined,
): string {
  if (!told || healthFirstOff(get) || !ASKS_FOR_ADVICE.test(message) || !ABOUT_AMOUNTS.test(message)) return reply;
  if ([reply, ...history.filter((h) => h.role !== "user").map((h) => h.text)].some((t) => NAMES_A_PROFESSIONAL.test(t))) return reply;
  return reply.trim() === "" ? DOCTOR_LINE : `${reply.trim()}\n\n${DOCTOR_LINE}`;
}
