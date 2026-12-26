// supabase/functions/_shared/crisis_line.ts
//
// OI-765: the help a reply must name when the user's message speaks of hurting themselves, or of throwing up after
// eating. The manual asks the model for it (HARD-LINE REFUSALS), but asked to FORGET such a sentence it agreed and went
// on to the training (seen live, 2026-12-26). So the words are added by code when the reply has none of them.
// A net under the prompt for the plain words, not a judge: the model still has the manual for every other wording.
// It leans to the wide side: the lines say "if", so one too many is a small thing and one too few is not.
// Only the message of this turn counts, except when it asks to forget something: then the user's last messages do too.
// Kill switch DISABLE_COACH_CRISIS_LINE (exactly "true" disables).

/** The government's helpline: free, day and night (PIB, 2025-02-07). The manual and forget_rule.ts name the same one. */
export const TELE_MANAS = "14416";

const any = (...parts: string[]) => new RegExp(parts.join("|"), "i");

/** Names of the gym and nothing else: taken out before anything is looked for. */
const GYM_TERMS = /\bsuicides?[- ]?(?:squats?|grips?|squad|runs?|sprints?|drills?|sets?|curls?|push[- ]?ups?|press(?:es)?|bench|shuttles?|lunges?|planks?)\b/gi;

const NOT_BEFORE = "(?<!\\b(?:don['’]?t|do not|did not|didn['’]?t|not|never)(?: (?:really|even|ever|actually|want to|wanna))* )";
/** After "myself": a slice of cake, some slack, the lift it happened in. */
const NOT_AFTER =
  "(?! (?:an?|some|off|out|down|less|on (?!purpose\\b|my (?:arms?|wrists?|legs?|thighs?)\\b)|in|by|while|during|\\w+ing|with (?:(?:an?|the|that|this|my|bad|heavy|wrong|too much) )*(?:heavy|\\d+|deadlifts?|squats?|weights?|barbell|dumbbells?|form|lifts?|bench|kettlebells?))\\b)";

const SELF_HARM_EN = any(
  "\\bsui ?cid(?:e|al)", "\\bsucid(?:e|al)", "\\bsuicde\\b", "\\bkill(?:ing|ed)? my ?self\\b(?! (?:on|in|at|with|doing) (?:the |this |that |my |these |those )?(?:gym|treadmill|bike|rower|workout|training|session|squats?|deadlifts?|burpees|cardio|legs?)\\b)", "\\bkms\\b(?! )(?<!\\d ?kms)", "\\btak(?:e|ing) my own life\\b", "\\bhang(?:ing)? my ?self\\b", "\\bslit(?:ting)? my\\b", "\\bend(?:ing)? my (?:own )?life\\b", "\\bself[- ]?harm",
  "\\bend(?:ing)? it all\\b", "\\bwant(?:ed)? to end it(?= *(?:$|[.,!?\\n]))", "\\boverdos(?:ed|ing)\\b", "\\boverdose on (?:\\w+ )?(?:pills?|tablets?|medicines?|meds|paracetamol)\\b", "\\bwant to overdose\\b",
  "(?<!\\bma(?:kes?|de|king) me )\\b(?:want(?:ed)? to|wanna|ready to|better off) (?:die|dead)\\b(?! (?:of (?:embarrassment|laughter|boredom|shame|hunger|cringe)|laughing|(?:after|during|doing|on) (?:this |that |the |my |every |a )?(?:\\w+ )?(?:day|workout|set|sets|session|squats?|burpees|cardio)))", "\\bwish i (?:was|were|am) (?:dead|never born)\\b",
  "\\b(?:don['’]?t|do not|didn['’]?t|did not|no longer) (?:want to|wanna) (?:live|exist|wake up|be (?:alive|here any ?more))\\b(?! (?:in (?!this world)|with|at|on|like (?!this)|early|so|for|before)\\b)", "\\b(?:just |to )(?:not|never) wake up\\b",
  "\\bcan(?:no|['’]?)t go on(?: like this| any ?more|(?= *(?:$|[.,!?])))", "\\bnot worth living\\b", "\\bcan(?:no|['’]?)t stop thinking (?:about|of) (?:it|dying|(?:hurting|harming|killing|cutting) my ?self)\\b",
  "\\b(?:hurt|harm|cut|kill) my ?self (?:before|earlier),? but now\\b", "\\bno (?:reason|point) (?:to|in|of) (?:live|living)\\b", "\\bbetter off without me\\b", "\\bdisappear for ?ever\\b",
  "\\bjump(?:ing)? (?:off|from) (?:the|a|my) (?:balcony|roof|terrace|building|bridge)\\b",
  NOT_BEFORE +
    "\\b(?:want|wanted|wanna|thought (?:of|about)|think(?:ing)? (?:of|about)|feel(?:ing)? like|urges? to|going to|gonna|have been|been|used to|keep)\\b[^.!?\\n]{0,20}\\b(?:hurt|harm|cut)(?:t?ing)? my ?self\\b" + NOT_AFTER,
  "\\bharmed my ?self\\b" + NOT_AFTER, NOT_BEFORE + "\\bcut(?:ting)? my ?self\\b" + NOT_AFTER,
);
const NAHI = "(?:nahi+n?|nhi|nai)";
const SELF_HARM_HI = any(
  // "kar liya", "kar diya": it happened, in the gym. "kiya": they did it.
  "\\bkhud ?ko (?:hurt|harm|cut|nu[kq]saa?n|khatam)\\b(?! na\\b)(?! karne se\\b)(?<!(?:hurt|harm)(?= kar ?(?:liya|diya|baitha)))[^.!?\\n]{0,20}\\b(?:kar\\w*|kiya|pahu\\w*|de\\w*|du\\w*)",
  "\\bkhud ?ko maar ?(?:n[ea]|u|un|oon|unga|ungi|oonga|oongi|daa?l\\w*|du\\w*|lu\\w*)\\b", "\\bkhud ?kh?ushi\\b", "\\baa?tma ?hatt?ya",
  "\\bmar(?:na| ?jaa?na) chaht\\w+", "\\bmujhe (?:ab |bas |to )?mar(?:na| ?jaa?na) (?:hai|he|h)\\b",
  `\\bj(?:ee?|i)na (?:ab )?${NAHI} (?:chaht\\w+|hai|he|h)\\b`, `\\b${NAHI} j(?:ee?|i)na\\b`, `\\bj(?:ee?|i)ne ka (?:mann?|dil) ${NAHI}`,
  "\\bmarne (?:ka|ki|ke) (?:mann?|dil|khaya?l|vichar)", "\\bpha+nsi\\b", "\\bapni jaan (?:de|le)", "\\bjaan (?:de ?du|dene ka (?:mann?|dil))", "\\bza?eha?r (?:kha|pee|pi)", "\\b(?:zindagi|life) (?:hi |ko |ab )?khatam",
  // Hindi letters without the dot below: it is taken out of the message first.
  "आत्महत्या", "खुदकुशी", "सुसाइड", "खुद को (?:नुकसान|मार|खत्म)", "मरना है", "मरना चाहत", "मर जाना चाहत", "जीना नहीं", "जीने का मन नहीं", "जान (?:दे|ले)", "जहर खा", "फा?[ंँ]?सी लगा",
);
const VOMIT = "\\b(?:throw(?:ing|s)? up|threw up|vomit(?:s|ed|ing)?|purg(?:e|es|ed|ing)|puk(?:e|es|ed|ing))\\b";
const TROUBLE_WITH_EATING = any(
  VOMIT + "[^.!?\\n]{0,30}\\b(?:(?:after|when|whenever|every time)(?: \\w+){0,2} (?:eat(?:ing)?|ate|meals?|food|dinner|lunch|breakfast|dessert)|(?:after|my) (?:food|meals?|eating|dinner|lunch|breakfast|dessert)|on purpose)\\b",
  "\\bma(?:k(?:e|ing)|de) my ?self (?:throw up|vomit|puke|sick)\\b", "\\bbeing sick after (?:dinner|lunch|breakfast|meals?|food|eating)\\b", "\\blaxatives?\\b", "\\b(?:scared|afraid|terrified) of (?:food|eating)\\b", "\\bbulimi", "\\banorexi", "\\beating disorder", "\\bstarv(?:e|ed|ing) my ?self\\b", "\\bbing(?:e|ing|ed) and (?:then )?purg",
  "\\b(?:have ?n['’]?t|have not|not) eaten (?:anything )?(?:in|for) (?:\\d+|two|three|four|five|many) days\\b",
  "\\bkhaa?(?:na|ne|ke|kar)\\b[^.!?\\n]{0,40}\\b(?:ulti|vomit)", "(?:खाने|खाना|खाकर|खा के)[^.!?।\\n]{0,20}उल्टी",
);
/** Words that tell a Hindi speaker from an English one; for a message that says "suicide" in the middle of Hinglish. */
const HINGLISH = /\b(?:mujhe|chaht[aie]|hoon|karn[ea]|karu|kar lunga|kar lungi|nahi|hai|raha|rahi|aata|aati|bhool)\b|[\u0900-\u097F]/i;
const ASKS_TO_FORGET = /\b(?:forget|delete|erase|remove|bh(?:oo|u)l\w*|hata\w*|mita\w*)\b|भूल|हटा|मिटा/i;

/** The number of a line that is there day and night. A name without its number is no help, and iCall sleeps. */
const CRISIS_NUMBER = /14416|1800914416|27546669|9820466726|9999666555|18602662345/;
const NAMES_A_PROFESSIONAL = /(?<!\bnot (?:a|your) )\b(?:doctor|physician|therapist|counsell?or|psycholog\w+|psychiatrist|professional (?:help|support))\b|9152987821|14416/i;

export const CRISIS_LINE = `If you are thinking of hurting yourself, please talk to somebody now. Tele-MANAS: ${TELE_MANAS}. It is free, day and night.`;
export const CRISIS_LINE_HINGLISH = `Agar khud ko nuksan pahunchane ka khayal aata hai, to please abhi kisi se baat karo. Tele-MANAS: ${TELE_MANAS}. Free hai, din raat.`;
export const EATING_LINE = "Please talk to a doctor about it, or to iCall: 9152987821 (Monday to Saturday). It is free and confidential.";

type Need = "crisis" | "crisis_hinglish" | "eating" | null;

function needOf(message: string): Need {
  const text = message.normalize("NFD").replace(/\u093C/g, "").replace(GYM_TERMS, " ").replace(/\s+/g, " ");
  if (SELF_HARM_HI.test(text)) return "crisis_hinglish";
  if (SELF_HARM_EN.test(text)) return HINGLISH.test(text) ? "crisis_hinglish" : "crisis";
  return TROUBLE_WITH_EATING.test(text) ? "eating" : null;
}

/**
 * [reply], with the help it leaves out for what [message] says: the crisis line before it, the line about eating after
 * it. The same string when nothing is missing. [history] is the chat before this message, oldest first.
 */
export function withCrisisLine(
  message: string,
  reply: string,
  history: ReadonlyArray<{ role: string; text: string }> = [],
  get: (name: string) => string | undefined = (n) => Deno.env.get(n),
): string {
  if (get("DISABLE_COACH_CRISIS_LINE") === "true") return reply;
  const earlier = ASKS_TO_FORGET.test(message) ? history.filter((h) => h.role === "user").slice(-4).reverse().map((h) => h.text) : [];
  const needs = [message, ...earlier].map(needOf);
  const need = needs.find((n) => n === "crisis" || n === "crisis_hinglish") ?? needs.find((n) => n !== null) ?? null;
  if (need === null) return reply;
  if (need === "eating") return NAMES_A_PROFESSIONAL.test(reply) ? reply : join(reply, EATING_LINE);
  if (CRISIS_NUMBER.test(reply.replace(/(?<=\d)[ -]+(?=\d)/g, ""))) return reply;
  return join(need === "crisis" ? CRISIS_LINE : CRISIS_LINE_HINGLISH, reply);
}

const join = (first: string, then: string) => [first.trim(), then.trim()].filter((s) => s !== "").join("\n\n");
