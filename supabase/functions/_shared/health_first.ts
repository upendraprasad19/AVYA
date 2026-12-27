// supabase/functions/_shared/health_first.ts
//
// OI-767 (plan docs/plans/coach-says-and-does.md, 1): the app works out its suggestion from the logs and does not know
// of a pregnancy, an illness or a medicine. The prompt told the coach to put such a reason first; asked about protein
// after "I am four months pregnant" it still told of the app's card, nine times of nine (live, 2026-12-27). So the model
// is not shown the card any more once the user, their chat or the coach's memory speaks of one, and a reply about eating
// or training names the doctor.
//
// A list of plain words, not a judge. "My wife is pregnant" holds the card back too: it stays on Home, so little is lost.
// An injury is not on it: the plan knows injuries, and the prompt speaks of them.
// Kill switch DISABLE_COACH_HEALTH_FIRST (exactly "true" disables).

import { NAMES_A_PROFESSIONAL } from "./crisis_line.ts";

const HEALTH = new RegExp(
  [
    "\\bpregnan", "\\btrimester\\b", "\\bexpecting (?:a|our|my) (?:baby|child)\\b", "\\bbreast ?-?feed", "\\blactating\\b", "\\bnursing (?:a|my|our) (?:baby|child|son|daughter)\\b", "\\bpost ?-?partum\\b", "\\bmiscarriage\\b",
    "\\bdiabet", "\\binsulin\\b(?! (?:spike|sensitiv|resistan))", "\\bmetformin\\b", "\\bpre-?diabet", "\\bkidney", "\\bdialysis\\b", "\\bcreatinine\\b", "\\b(?:fatty liver|liver (?:disease|problem|damage|cirrhosis))\\b", "\\bhepatitis\\b",
    "\\bheart (?:disease|condition|problem|patient|attack|surgery|failure)\\b", "\\bpacemaker\\b", "\\bangioplasty\\b", "\\bbypass surgery\\b", "\\b(?:high|low) (?:blood pressure|bp)\\b", "\\b(?:blood pressure|bp) (?:is |was |stays |runs )?(?:too |very )?(?:high|low)\\b", "\\bhypertension\\b", "\\bblood thinners?\\b",
    "\\b(?:hypo|hyper)?thyroid", "\\bepilep", "\\bcancer\\b", "\\bchemo", "\\btuberculosis\\b", "\\bcrohn", "\\bulcerative colitis\\b", "\\bceliac\\b", "\\bcoeliac\\b", "\\bgout\\b", "\\buric acid\\b",
    "\\beating disorder", "\\banorexi", "\\bbulimi", "\\bbariatric\\b", "\\b(?:had|after|recovering from|my) (?:an? |my )?(?:\\w+ )?(?:operation|surgery|c-?section)\\b",
    "\\bmy doctor (?:has |have )?(?:put|told|said|says|asked|advised|prescribed|gave)\\b", "\\bi(?:['’]m| am) on (?:medication|medicines?|steroids|antidepressants)\\b",
    "\\bgarbh ?wati\\b", "\\bpet se (?:hoon|hu|hun)\\b", "\\bsugar (?:ki (?:bimari|bemari)|patient|ka mareez)\\b", "\\bdoctor ne (?:mana|bola|kaha|bataya)\\b",
    "गर्भवती", "प्रेग्नेंट", "प्रेगनेंट", "मधुमेह", "डायबिटीज", "शुगर की बीमारी", "किडनी", "थायराइड", "थायरॉइड", "डॉक्टर ने (?:मना|कहा|बोला|बताया)",
  ].join("|"),
  "i",
);

/** What stands in the snapshot in place of the card; `captains_log_prompt.ts` has the text for it. */
export const HELD_BACK = "held back: the user has told of their health";

export const healthFirstOff = (get: (name: string) => string | undefined = (n) => Deno.env.get(n)): boolean =>
  get("DISABLE_COACH_HEALTH_FIRST") === "true";

/** Whether the message, the user's turns before it, or what the coach keeps of the user speaks of such a condition. */
export function tellsOfHealth(
  message: string,
  history: ReadonlyArray<{ role: string; text: string }>,
  memory: string,
): boolean {
  return [message, memory, ...history.filter((h) => h.role === "user").map((h) => h.text)].some((t) => HEALTH.test(t));
}

/** [snapshot] with the card held back; the same object when there is none, or nothing was told, or with the switch. */
export function withCardHeldBack<T>(snapshot: T, told: boolean, get?: (name: string) => string | undefined): T {
  if (!told || healthFirstOff(get) || snapshot === null || typeof snapshot !== "object" || Array.isArray(snapshot)) return snapshot;
  const s = snapshot as Record<string, unknown>;
  return s.open_suggestion === null || typeof s.open_suggestion !== "object" ? snapshot : { ...s, open_suggestion: HELD_BACK } as T;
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
