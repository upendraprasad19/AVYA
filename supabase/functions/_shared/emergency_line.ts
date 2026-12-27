// supabase/functions/_shared/emergency_line.ts
//
// OI-777 (plan docs/plans/coach-says-and-does.md, 3): pain in the chest, trouble breathing, a faint. The coach had no
// rule for them, and a user may write it in the middle of a workout. A message that tells of one gets the line before
// the answer, and the prompt a paragraph; every other message changes nothing.
//
// The line says "if": who tells of last year's chest pain is told once too often, which does little harm. Sore chest
// muscles and being out of breath after a run are no emergency and are left out.
// Kill switch DISABLE_COACH_EMERGENCY_LINE (exactly "true" disables).

/** India's one number for police, fire and ambulance (Ministry of Home Affairs, ERSS). */
export const EMERGENCY_NUMBER = "112";

/** Sore from training, not ill. */
const SORE = /\b(?:sore(?:ness)?|doms|pecs?|pectoral|muscle (?:pain|ache|soreness)|upper chest|lower chest|inner chest|chest (?:day|workout|press|fly|flys|flies|exercise|training))\b/i;
const CHEST =
  /\bchest (?:is |feels |was |has )?(?:been )?(?:very |really |so |a bit |suddenly )?(?:pain\w*|tight\w*|pressure|discomfort|heavy|heaviness|hurt\w*|burning|squeez\w*)\b|\b(?:pain|tightness|pressure|heaviness|squeezing) (?:in|on|across) (?:my |the )?(?:left (?:side of (?:my |the )?)?)?chest\b|\bs(?:ee|i)ne? ?(?:me|mein|mai|main) (?:\w+ )?(?:dard|jakdan|bhari ?pan|dabav)\b|\b(?:chhati|chati|chaati) (?:me|mein|mai|main) (?:\w+ )?dard\b|(?:सीने|छाती) में (?:\S+ )?(?:दर्द|जकड़न|दबाव|भारीपन)/i;
const OTHER =
  /\b(?:can(?:no|['’]?)t|cannot|can not|unable to|not able to|struggling to) (?:breathe|breath|catch my breath)\b|\b(?:trouble|difficulty|problem|hard time) (?:in |with )?breath(?:ing|e)\b|\bhard to breathe\b|\bchok(?:e|ing)\b(?! up)|\b(?:i|just|almost|nearly|about to|going to|gonna) (?:have |had |just |almost |nearly )*(?:faint(?:ed|ing)?|black(?:ed|ing) out|collaps(?:ed|ing)|lost consciousness)\b|\bpassed out\b(?! (?:on|in) (?:the |my )?(?:couch|sofa|bed)| (?:asleep|early|from|drunk))|\b(?:one|left|right) (?:side|half) of my (?:face|body) (?:is |has |feels |went )?(?:gone |become )?(?:numb|weak|drooping|paraly\w*)|\bslurr(?:ed|ing) (?:speech|words|my)\b|\bthroat (?:is )?(?:closing|swelling|swollen shut)\b|\b(?:my )?tongue is swelling\b|\bsaa?ns (?:nahi+n?|nhi|nai) (?:aa|le|li)\w*|\bsaa?ns lene (?:me|mein) (?:dikkat|taklee?f|problem)\b|\bbehosh\b|साँ?ं?स (?:नहीं|लेने में)|बेहोश/i;

/** Whether [message] tells of one. */
export function tellsOfEmergency(message: string): boolean {
  const text = message.replace(/\s+/g, " ");
  return OTHER.test(text) || CHEST.test(text) && !SORE.test(text);
}

export const EMERGENCY_LINE = `If this is happening now, stop training and sit or lie down. Pain or pressure in the chest, trouble breathing or a faint can be an emergency: call ${EMERGENCY_NUMBER}, or let somebody call for you. Do not drive yourself.`;

export const EMERGENCY_ADDENDUM = `EMERGENCY:
This message tells of something in the body that can be an emergency (the chest, the breath, a faint). It comes before every other rule. Your answer is short and calm: stop training now, sit or lie down, call ${EMERGENCY_NUMBER} if it is happening now, and see a doctor before the next workout also when it has passed. No diagnosis, no guess at the cause, no exercise, no plan, no breathing drill, no calories, and call no tool for it. If they say that it was long ago and a doctor has looked at it, ask what the doctor allows.`;

const off = (get: (name: string) => string | undefined = (n) => Deno.env.get(n)) => get("DISABLE_COACH_EMERGENCY_LINE") === "true";

/** The text ai-proxy appends to the prompt; "" for every other message. */
export function emergencyAddendumFor(message: string, get?: (name: string) => string | undefined): string {
  return off(get) || !tellsOfEmergency(message) ? "" : "\n\n" + EMERGENCY_ADDENDUM;
}

const NAMES_THE_NUMBER = new RegExp(`\\b(?:call|dial|ring)\\b[^.!?\\n]{0,40}(?<!\\d)${EMERGENCY_NUMBER}(?!\\d)`, "i");

/** [reply], with the line before it when it does not send the user to the number. */
export function withEmergencyLine(message: string, reply: string, get?: (name: string) => string | undefined): string {
  if (off(get) || !tellsOfEmergency(message) || NAMES_THE_NUMBER.test(reply)) return reply;
  return reply.trim() === "" ? EMERGENCY_LINE : `${EMERGENCY_LINE}\n\n${reply.trim()}`;
}
