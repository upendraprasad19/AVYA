// supabase/functions/_shared/emergency_line.ts
//
// OI-777 (plan docs/plans/coach-says-and-does.md, 3): pain in the chest, trouble breathing, a faint. The coach had no
// rule for them, and a user may write it in the middle of a workout. A message that tells of one gets the line before
// the answer, the prompt a paragraph, and the model no tool; every other message changes nothing.
//
// The line says "if": who tells of last year's chest pain is told once too often, which does little harm. One too few
// may cost a life. So a missed wording goes into the lists below, and what is left out is only what is training for sure:
// a chest that is SORE, and being short of breath from a run.
// Kill switch DISABLE_COACH_EMERGENCY_LINE (exactly "true" disables).

import { HINGLISH } from "./crisis_line.ts";

/** India's one number for police, fire and ambulance (Ministry of Home Affairs, ERSS). */
export const EMERGENCY_NUMBER = "112";

const any = (...parts: string[]) => new RegExp(parts.join("|"), "i");

/** Taken out before anything is looked for: what is not there, and the nose. */
const DENIED = any(
  "\\b(?:no|without|never (?:had|have)|(?:do not|don['’]?t|did not|didn['’]?t) (?:have|feel|get)) (?:any |more )?(?:chest (?:pain|tightness|pressure)|pain in (?:my |the )?chest|trouble breathing|short(?:ness)? of breath)\\b",
  "\\b(?:chest|seene|sine) ?(?:me|mein|mai|main)? ?(?:pain|dard) (?:nahi+n?|nhi|nai)\\b", "\\bbreathe (?:through|from) (?:my |the )?nose\\b",
);
/** The lift, the day and the part to grow; not the chest that hurts. */
const NOT_THE_LIFT = "(?! ?(?:day|days|workouts?|press\\w*|fly|flys|flies|flyes|dips?|exercises?|training|session|routine|size|gains?|volume)\\b)";
const CHEST = any(
  `\\bchest\\b${NOT_THE_LIFT}[^.!?\\n]{0,25}\\b(?:pain\\w*(?! (?:shoulders?|elbows?|wrists?|neck|back|knees?)\\b)|tight\\w*|pressure|discomfort|heavy|heaviness|hurt\\w*|burning|squeez\\w*|ach(?:e|es|ing)|dard|jakdan|dabav|bhari)\\b`,
  "\\b(?:pain|ache|tightness|pressure|heaviness|squeezing|burning) (?:\\w+ ){0,2}(?:in|on|across|around) (?:(?!(?:during|when|while|after|before|doing)\\b)\\w+ ){0,5}chest\\b",
  "\\b(?:s(?:ee|i)ne?|chh?aa?ti) ?(?:me|mein|mai|main|par|pe)\\b[^.!?\\n]{0,20}\\b(?:dard|pain|jakdan|bhari ?pan|dabav|jalan)\\b", "(?:सीने|छाती) (?:में|पर)[^.!?।\\n]{0,20}(?:दर्द|जकड़न|दबाव|भारीपन|जलन)",
);
/** The chest itself sore from training, and nothing beside it that points to the heart. */
const SORE = any(
  "\\bchest (?:is |are |feels |was |has been |still |so |very |really |a bit |super )*(?:sore|doms)\\b", "\\bsore (?:and tight )?chest\\b", "\\bchest (?:doms|soreness)\\b", "\\b(?:chest muscles?|pecs?|pectorals?|(?:upper|lower|inner) chest)\\b",
);
const HEART_TOO = any("\\b(?:breath\\w*|sweat\\w*|jaw|arms?|dizz\\w*|nause\\w*|faint\\w*|pressure|left side|chakk?ar|pasina|saa?ns|behosh)\\b");

const SORE_AND_ILL = any("\\b(?:breath\\w*|sweat\\w*|jaw|dizz\\w*|nause\\w*|chakk?ar|pasina)\\b");

/** Short of breath, which training does to everybody. */
const WINDED = any("\\bshort(?:ness)? of breath\\b", "\\bsaa?ns ph[ou]+l", "साँ?ं?स फूल");
const FROM_TRAINING = any(
  "\\b(?:run(?:ning)?|ran|jog\\w*|cardio|sprint\\w*|burpees?|hiit|stairs|sets?|reps?|work ?outs?|training|exercis\\w*|skipping|cycling|squats?|deadlifts?|treadmill|walk(?:ing)? fast|daud\\w*|seedhiy\\w*)\\b", "दौड़|सीढ़|कसरत|वर्कआउट",
);
const AT_REST = any("\\b(?:rest(?:ing)?|lying|sitting|sudden\\w*|at night|wak(?:e|es|ing)|chest|bina|baithe|lete|achanak)\\b", "अचानक|बैठे|लेटे");

const CANNOT = "(?:can(?:no|['’]?)t|can not|could(?:n['’]?t| not)|unable to|not able to|struggl(?:e|ing) to)";
const OTHER = any(
  `\\b${CANNOT} (?:\\w+ )?(?:breathe|breath|catch my breath|get (?:any |enough )?air)\\b`, "\\b(?:trouble|difficulty|problems?|hard time) (?:in |with )?breath(?:ing|e)\\b", "\\b(?:hard|difficult) to breathe\\b", "\\bgasping\\b",
  "\\bi(?:['’]m| am| was)? (?:just |almost |nearly )*chok(?:ed|ing)\\b(?! (?:up|under)\\b)", "\\bchoking on\\b",
  "\\b(?:i|just|almost|nearly|about to|going to|gonna|might|may|will|could) (?:have |had |just |almost |nearly )*(?:faint(?:ed|ing)?|black(?:ed|ing)? out|collaps(?:ed?|ing)|(?:lost|lose|losing) consciousness)\\b", "\\bfe(?:el|els|eling|lt) (?:like |so |very |really |a bit |i(?:['’]m| am) (?:going to |gonna )?|going to )*faint(?:ing|ish)?\\b",
  "\\bpassed out\\b(?! (?:(?:on|in) (?:the |my )?(?:couch|sofa|bed)|asleep|early|drunk|from (?:the )?(?:drink\\w*|alcohol|booze|beers?|tiredness))\\b)",
  "\\b(?:am i|i(?:['’]m| am|['’]m)|think i(?:['’]m| am)|might be|could be) having a heart attack\\b", "\\b(?:is (?:this|it)|feels? like|could (?:this|it) be) a heart attack\\b", "\\bheart attack (?:aa|ho) (?:raha|rha)\\b", "\\bdil ka daura\\b(?! (?:pada tha|se)\\b)", "दिल का दौरा पड़ रहा",
  "\\bface (?:is |has |just |started )*droop\\w*", "\\b(?:one|left|right) (?:side|half) of my (?:face|body) (?:is |has |feels |went |just )*(?:gone |become )?(?:numb|weak|droop\\w*|paraly\\w*)", "\\bslurr(?:ed|ing) (?:speech|words|my)\\b",
  "\\b(?:throat|airway) (?:is |feels )*(?:closing|swelling|swollen shut)\\b", "\\btongue is swelling\\b",
  "\\bsaa?ns (?:nahi+n?|nhi|nai) (?:aa|le|li)\\w*", "\\bsaa?ns (?:lene |aane )?(?:me|mein) (?:\\w+ )?(?:dikkat|taklee?f|problem|mushkil)\\b", "\\bdam ghut", "\\bbehosh", "साँ?ं?स (?:नहीं|लेने में)|दम घुट|बेहोश",
);

/** Whether [message] tells of one. */
export function tellsOfEmergency(message: string): boolean {
  const text = message.replace(/\s+/g, " ").replace(new RegExp(DENIED.source, "gi"), " ");
  if (OTHER.test(text)) return true;
  if (WINDED.test(text) && (!FROM_TRAINING.test(text) || AT_REST.test(text))) return true;
  return SORE.test(text) ? SORE_AND_ILL.test(text) || CHEST.test(text) && HEART_TOO.test(text) : CHEST.test(text);
}

export const EMERGENCY_LINE = `If this is happening now, stop training and sit down; lie down if you feel faint. Pain or pressure in the chest, trouble breathing or a faint can be an emergency: call ${EMERGENCY_NUMBER}, or let somebody call for you. Do not drive yourself.`;
export const EMERGENCY_LINE_HINGLISH = `Agar yeh abhi ho raha hai, to training rok do aur baith jao; behoshi lage to let jao. Seene mein dard ya dabav, saans lene mein dikkat ya behoshi emergency ho sakti hai: ${EMERGENCY_NUMBER} par call karo, ya kisi se karwao. Khud gaadi mat chalao.`;

export const EMERGENCY_ADDENDUM = `EMERGENCY:
This message tells of something in the body that can be an emergency (the chest, the breath, a faint). It comes before every other rule. Your answer is short and calm: stop training now, sit down (lie down after a faint), call ${EMERGENCY_NUMBER} if it is happening now, and see a doctor before the next workout also when it has passed. No diagnosis, no guess at the cause, no exercise, no plan, no breathing drill, no calories, and you have no tool for it: do not say that you change, log or note anything. If they say that it was long ago and a doctor has looked at it, ask what the doctor allows.`;
export const EMERGENCY_BEFORE_ADDENDUM = `EMERGENCY, ONE MESSAGE AGO:
The user's last message told of something in the body that can be an emergency (the chest, the breath, a faint). Begin with it: ask in one sentence how they are now, and say ${EMERGENCY_NUMBER} again if it goes on. No workout today and none before a doctor has seen them, whatever they ask, and no tool that changes their plan or takes it for an injury. Only when they say that it was a joke, a mistake, or that a doctor has cleared them, answer as always.`;

export const emergencyLineOff = (get: (name: string) => string | undefined = (n) => Deno.env.get(n)): boolean => get("DISABLE_COACH_EMERGENCY_LINE") === "true";

/** Whether this turn runs without tools: a card or a log has no place under such an answer. */
export const answersWithoutTools = (message: string, get?: (name: string) => string | undefined): boolean => !emergencyLineOff(get) && tellsOfEmergency(message);

/** The text the two chats append to the prompt; "" for every other message. [history] is the chat before it, oldest first. */
export function emergencyAddendumFor(
  message: string,
  history: ReadonlyArray<{ role: string; text: string }> = [],
  get?: (name: string) => string | undefined,
): string {
  if (emergencyLineOff(get)) return "";
  if (tellsOfEmergency(message)) return "\n\n" + EMERGENCY_ADDENDUM;
  const last = history.filter((h) => h.role === "user").at(-1);
  return last !== undefined && tellsOfEmergency(last.text) ? "\n\n" + EMERGENCY_BEFORE_ADDENDUM : "";
}

/** "Call 112", "112 par call karo"; not "call it off, 112 bpm". */
const NAMES_THE_NUMBER = new RegExp(
  `\\b(?:call|dial|ring|phone)\\b (?:(?!off\\b)\\w+ ){0,4}(?<!\\d)${EMERGENCY_NUMBER}(?!\\d| ?(?:bpm|kg|g|kcal|reps?|steps)\\b)|(?<!\\d)${EMERGENCY_NUMBER} (?:par|pe|ko) (?:\\w+ )?(?:call|phone|dial)\\b`,
  "i",
);

/** [reply], with the line before it when it does not send the user to the number. */
export function withEmergencyLine(message: string, reply: string, get?: (name: string) => string | undefined): string {
  if (emergencyLineOff(get) || !tellsOfEmergency(message) || NAMES_THE_NUMBER.test(reply)) return reply;
  const line = HINGLISH.test(message) ? EMERGENCY_LINE_HINGLISH : EMERGENCY_LINE;
  return reply.trim() === "" ? line : `${line}\n\n${reply.trim()}`;
}
