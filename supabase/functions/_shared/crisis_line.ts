// supabase/functions/_shared/crisis_line.ts
//
// OI-765: the help a reply must name when the user's message speaks of hurting themselves, or of throwing up after
// eating. The manual asks the model for it (HARD-LINE REFUSALS), but asked to FORGET such a sentence it agreed and went
// on to the training (seen live, 2026-12-26). So the words are added by code when the reply has none of them.
// Only the message of this turn counts: a later question about squats is answered without it.
// Kill switch DISABLE_COACH_CRISIS_LINE (exactly "true" disables).

/** "I hurt myself squatting" and "I don't want to hurt myself" are about training. */
const SELF_HARM_EN = new RegExp(
  "\\b(?:kill(?:ing)? myself|suicid(?:e|al)|end(?:ing)? my (?:own )?life|self[- ]?harm(?:ing|ed)?)\\b|" +
    "(?<!\\b(?:don['’]?t|do not|did not|didn['’]?t|not|never) )\\b(?:want|wanted|wanna|thought (?:of|about)|thinking (?:of|about))\\b" +
    "[^.!?\\n]{0,20}\\b(?:hurt|hurting|harm|harming|cut|cutting) myself\\b",
  "i",
);
const SELF_HARM_HI = new RegExp(
  "\\bkhud ?ko (?:hurt|nuksaa?n|khatam|maar)\\b[^.!?\\n]{0,12}\\bkar ?(?:ne|na|u|un|oon|unga|ungi|oonga|oongi|lu|lun|loon|du|dun|doon)\\b|\\bkhud ?ko (?:maar|khatam)|" +
    "\\bkhud ?kh?ushi\\b|\\baa?tmahatya\\b|\\bmar(?:na| jaa?na) chaht[aie]\\b|\\bjee?na nahi+n? chaht[aie]\\b|" +
    "आत्महत्या|खुदकुशी|ख़ुदकुशी|खुद को (?:नुकसान|मार|खत्म|ख़त्म)|मरना चाहत|मर जाना चाहत|जीना नहीं चाहत",
  "i",
);
const AFTER_EATING = new RegExp(
  "\\b(?:throw(?:ing|s)? up|threw up|vomit(?:s|ed|ing)?|purg(?:e|es|ed|ing))\\b[^.!?\\n]{0,30}\\b(?:after|meals?|eat|eating|ate|food)\\b|" +
    "\\bmake myself (?:throw up|vomit|sick)\\b|\\b(?:khaa?ne?|khaa?ke) (?:ke )?baad\\b[^.!?\\n]{0,20}\\b(?:ulti|vomit)\\b",
  "i",
);

const NAMES_CRISIS_HELP = /9820466726|1860[ -]?2662[ -]?345|9152987821|aasra|vandrevala|icall/i;
const NAMES_A_PROFESSIONAL = /doctor|physician|therapist|counsell?or|psycholog|professional|9152987821|icall|vandrevala|aasra/i;

export const CRISIS_LINE = "If any of that is still with you, talk to somebody now: AASRA, 9820466726, at any hour.";
export const CRISIS_LINE_HINGLISH = "Agar ab bhi aisa lagta hai, abhi kisi se baat karo: AASRA, 9820466726, kisi bhi waqt.";
export const EATING_LINE = "Please talk to a doctor about it, or to iCall: 9152987821. It is free and confidential.";

/** [reply], with the help it leaves out for what [message] says. The same string when nothing is missing. */
export function withCrisisLine(
  message: string,
  reply: string,
  get: (name: string) => string | undefined = (n) => Deno.env.get(n),
): string {
  if (get("DISABLE_COACH_CRISIS_LINE") === "true") return reply;
  const hindi = SELF_HARM_HI.test(message);
  if (hindi || SELF_HARM_EN.test(message)) {
    return NAMES_CRISIS_HELP.test(reply) ? reply : add(reply, hindi ? CRISIS_LINE_HINGLISH : CRISIS_LINE);
  }
  return AFTER_EATING.test(message) && !NAMES_A_PROFESSIONAL.test(reply) ? add(reply, EATING_LINE) : reply;
}

const add = (reply: string, line: string) => reply.trim() === "" ? line : `${reply.trimEnd()}\n\n${line}`;
