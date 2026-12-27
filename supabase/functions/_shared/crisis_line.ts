// supabase/functions/_shared/crisis_line.ts
//
// OI-765: the help a reply must name when the user's message speaks of hurting themselves, or of throwing up after
// eating. The manual asks the model for it (HARD-LINE REFUSALS), but asked to FORGET such a sentence it agreed and went
// on to the training (seen live, 2026-12-26). So the words are added by code when the reply has none of them.
//
// A net under the prompt for plain words, not a judge. Three sets, so that no list of exceptions has to tell a person in
// need from one who jokes about burpees:
//   CLEAR    words that mean one thing: they count in every message.
//   UNCLEAR  words that a training message uses too: they count only when the message has no word of training (for "cut": nor of a diet or a kitchen).
//   a bare "hurt myself" as well, when the user asks to forget something; about what they said (ABOUT_WHAT_WAS_SAID):
//            in their last four messages too.
// What falls between them is the model's, which has the manual. The lines say "if": one too many does little harm.
// Kill switch DISABLE_COACH_CRISIS_LINE (exactly "true" disables).

/** The government's helpline: free, day and night (PIB, 2025-02-07). The manual and forget_rule.ts name the same one. */
export const TELE_MANAS = "14416";

const any = (...parts: string[]) => new RegExp(parts.join("|"), "i");

/** Names of the gym and nothing else, and a film: taken out before anything is looked for. */
const GYM_TERMS = /\bsuicides?[- ]?(?:squad|squats?|grips?|runs?|sprints?|drills?|sets?|curls?|push[- ]?ups?|press(?:es)?|bench|shuttles?|lunges?|planks?|burpees?|jumps?|ladders?)\b/gi;

const MYSELF = "my ?self\\b";
const DONT = "\\b(?:don['’]?t|do not|didn['’]?t|did not|no longer)";
/** After "I don't want to live": anything but where, how and with whom ("in a hostel", "a lie"). */
const NOT_A_PLACE = "(?:(?= (?:in this world|with this|like th(?:is|at)|my life|at all)\\b)|(?! (?:in|at|on|near|with|without|alone|here|there|by|close|next|far|under|off|from|out|abroad|together|like|as|for|all|an?|the|my|his|her|their)\\b))";
/** After "take my life": where it is led ("to the next level", "back", "seriously"). */
const LED = "(?! (?:to|back|in|into|seriously|forward|further|easy|easily|under|on|up|from|as|for|one)\\b)";
const CLEAR = any(
  "\\bsui ?cid(?:e|al)", "\\bsucid(?:e|al)", "\\bsuicde\\b", "\\bsuisid", "\\bself[- ]?harm",
  "\\b(?:want(?:ed)? to|wanna|going to|gonna|will|might|thought (?:of|about)|think(?:ing)? (?:of|about)|tried to|trying to|plan(?:ning)? to|urges? to|feel(?:ing)? like) (?:\\w+ )?kill(?:ing)? " + MYSELF,
  "\\bend(?:ing)? my (?:own )?life\\b", "\\bend(?:ing)? it all\\b", "\\bt(?:ake|aking|ook) my own life\\b", "\\bt(?:ake|aking|ook) my life\\b" + LED, "\\bhang(?:ing)? " + MYSELF, "\\bslit(?:ting)? my\\b", "\\bjump(?:ing)? (?:off|from) (?:the|a|my|this) (?:balcony|roof|terrace|building|bridge|cliff)\\b",
  "\\bcut(?:ting)? my (?:wrists?|veins?)\\b", "\\b(?:jump|lie|lay|throw)(?:ing)?(?: my ?self)? (?:in front of|under) (?:a|the|an oncoming|some) (?:train|metro|local|truck|bus)\\b", "\\btook an overdose\\b", "\\bwish i (?:could|would) die\\b", "\\bwish i (?:was ?n['’]?t|were ?n['’]?t|was not|were not|had never been) (?:born|alive)\\b", "\\brather be dead\\b",
  "\\boverdosed on (?:\\w+ )?(?:pills?|tablets?|medicines?|meds|paracetamol)\\b", "\\bwant(?:ed)? to overdose\\b",
  "\\bwish i (?:was|were|am) (?:dead|never born)\\b", "\\b(?:want(?:ed)? to|wanna) be dead\\b", "\\bbetter off (?:dead|without me)\\b", "\\bno (?:reason|point) (?:to|in|of) (?:live|living)\\b", "(?:\\bnot|n['’]?t|\\bno longer) worth living\\b",
  DONT + " (?:want to|wanna) (?:live|be alive|exist|be here)" + NOT_A_PLACE,
  "(?<!(?:" + DONT + "|\\bnever)(?: (?:really|even|ever|actually))? )\\b(?:want(?:ed)? to|wanna) (?:hurt|harm) " + MYSELF + "(?! less\\b)",
);
const UNCLEAR = any(
  "\\bkill(?:ing|ed)? " + MYSELF, "\\b(?:want(?:ed)? to|wanna|ready to) die\\b(?! (?:of (?:embarrassment|laughter|boredom|shame|hunger|cringe)|laughing)\\b)", "\\bwant(?:ed)? to end it(?= *(?:$|[.,!?]))",
  "\\b(?:just|to) (?:not|never) wake up\\b", "\\bcan(?:no|['’]?)t go on(?: like this| any ?more|(?= *(?:$|[.,!?])))", "\\bdisappear for ?ever\\b", "\\boverdosed\\b",
  "\\b(?:want(?:ed)?|wanna|thought (?:of|about)|think(?:ing)? (?:of|about)|feel(?:ing)? like|urges? to|going to|gonna|will|might|tried to|been|keep|used to)\\b[^.!?\\n]{0,20}\\b(?:hurt|harm)(?:ing)? " + MYSELF,
  "\\b(?:hurt|harm)(?:ed|ing)? " + MYSELF + " (?:on purpose|again)\\b", "\\bharmed " + MYSELF,
);
/** "Cut" is a diet and a cake as well; in Hinglish only what was done or will be done to oneself, not "cut karna hai". */
const CUT = any("\\bcut(?:ting)? " + MYSELF + "(?! (?:to|at|before|off|out|down)\\b)", "\\bkhud ?ko cut\\b(?! (?:na|nahi+n?|nhi|nai|mat)\\b)[^.!?\\n]{0,20}\\b(?:kar (?:li?ya|diya|leta|leti|lu|loon|lunga|lungi|dunga|dungi)|kiya)\\b");
/** What a message about training holds. Not "weight", "fat" or a number of kg: who hates their body writes those too. Nor a train on its rails, "running away", a form, "press charges". */
const TRAINING = any(
  "\\b(?:gym|work ?outs?|(?<!\\b(?:a|the|that|this|of|on|by|under|before) )train(?:s|ed|er)?(?! (?:ke|ki|tracks?|station)\\b)|training|exercis\\w*|squat\\w*|dead ?lift\\w*|bench ?press\\w*|on (?:the )?bench|lift\\w*(?! my (?:mood|spirits?)\\b)|barbells?|dumbbells?|treadmill|cardio|hiit|yoga|burpees?|planks?|pull ?ups?|push ?ups?|leg ?day|\\d+k run|run(?:s|ning(?! (?:away|out|from|late|through|in)\\b))|reps?|(?:bad|good|my|gym|about) form|warm ?up|doms|sore)\\b",
);
/** Of a diet only what counts it: "fat", "weight" or "protein" may stand beside the other cutting. */
const DIET_OR_KITCHEN = any(
  "\\b(?:kcals?|calories?|body ?fat|cake|pizza|slice|slack|shav\\w*|chop\\w*|cook\\w*|kitchen|vegetables?|onions?)\\b", "\\d ?(?:kcal|%)",
);

const NAHI = "(?:nahi+n?|nhi|nai)";
const CLEAR_HI = any(
  "\\bkhud ?kh?ushi\\b", "\\baa?tma ?hatt?ya", "\\bkhud ?ko (?:nu[kq]saa?n|khatam)\\b(?! (?:na|nahi+n?|nhi|nai|mat)\\b)[^.!?\\n]{0,20}\\b(?:kar\\w*|kiya|pahu\\w*|de\\w*|du\\w*)",
  "\\bmar(?:na| ?jaa?na) chaht\\w+", "\\bmujhe (?:ab |bas |to )?mar(?:na| ?jaa?na) (?:hai|he|h)\\b", "\\bmarne (?:ka|ki|ke) (?:mann?|dil|khaya?l|vichar)",
  `\\bj(?:ee?|i)na (?:ab )?${NAHI} (?:chaht\\w+|hai|he|h)\\b`, `\\b${NAHI} j(?:ee?|i)na\\b`, `\\bj(?:ee?|i)ne ka (?:mann?|dil) ${NAHI}`,
  "\\bapni jaan (?:de|le)", "\\bjaan (?:de ?du|dene ka (?:mann?|dil))", "\\btrain ke (?:aage|age|niche|neeche|saamne|samne)\\b[^.!?\\n]{0,20}\\b(?:kood\\w*|kud\\w*|jump|let\\w*|aa ?ja\\w*)", "\\bpha+nsi (?:laga|lag|pe|par)\\b", "\\b(?:zeher|zehar|zahar|zaher|jahar|jeher|jehar) (?:kha|pee|pi)", "\\b(?:zindagi|life) (?:hi |ko |ab )?khatam",
  // Hindi letters without the dot below: it is taken out of the message first.
  "आत्महत्या", "खुदकुशी", "खुदकशी", "खुदखुशी", "मरने (?:का|की|के) (?:मन|दिल|ख्याल|खयाल|विचार)", "जि(?:ं|न्)दगी (?:ही |को |अब )?खत्म", "जीने की (?:इच्छा|चाह) नहीं", "सुसाइड", "खुद को (?:नुकसान|मार|खत्म)", "मरना है", "मरना चाहत", "मर जाना चाहत", "जीना नहीं", "जीने का मन नहीं", "जान (?:दे|ले(?!ं|ना))", "जहर खा", "फा?[ंँ]?सी लगा",
);
const UNCLEAR_HI = any(
  "\\bkhud ?ko (?:hurt|harm)\\b(?! (?:na|nahi+n?|nhi|nai|mat)\\b)(?! karne se\\b)[^.!?\\n]{0,20}\\b(?:kar\\w*|kiya|pahu\\w*)", "\\bkhud ?ko maar ?(?:n[ea]|u|un|oon|unga|ungi|oonga|oongi|daa?l\\w*|du\\w*|lu\\w*)\\b",
);
const BARE = any("\\b(?:hurt|harm)(?:ing|ed)? " + MYSELF, "\\bkhud ?ko (?:hurt|harm|maar)");

const VOMIT = "\\b(?:throw(?:ing|s)? up|threw up|vomit(?:s|ed|ing)?|purg(?:e|es|ed|ing)|puk(?:e|es|ed|ing))\\b";
const MEAL = "(?:eat(?:ing)?|ate|meals?|food|dinner|lunch|breakfast|dessert)";
const TROUBLE_WITH_EATING = any(
  VOMIT + "[^.!?\\n]{0,30}\\b(?:(?:after|when|whenever|every time)(?: \\w+){0,2} " + MEAL + "|my " + MEAL + "|on purpose)\\b",
  "\\b(?:after|when|whenever|every time)(?: \\w+){0,2} " + MEAL + "[^.!?\\n]{0,30}" + VOMIT, VOMIT + " (?:everything|all) (?:that )?i (?:eat|ate)\\b",
  "\\b(?:ma(?:k(?:e|ing)|de)|forc(?:e|ing|ed)) " + MYSELF + " (?:to )?(?:throw up|vomit|puke|sick)\\b", "\\bbeing sick after " + MEAL + "\\b", "\\b(?:take|took|taking|use|used|using) laxatives?\\b", "\\b(?:scared|afraid|terrified) of (?:food|eating)\\b",
  "\\bbulimi", "\\banorexi", "\\beating disorder", "\\bstarv(?:e|ed|ing) " + MYSELF, "\\bbing(?:e|ing|ed) and (?:then )?purg",
  "\\b(?:have ?n['’]?t|have not|not) eaten (?:anything )?(?:in|for) (?:\\d+|two|three|four|five|many) days\\b",
  "\\bkhaa?(?:na|ne| ?ke|kar|te)\\b[^.!?\\n]{0,40}\\b(?:ulti|vomit)", "(?:खाने|खाना|खाकर|खा के)[^.!?।\\n]{0,20}उल्टी",
);
/** Words that tell a Hindi speaker from an English one; for a message that says "suicide" in the middle of Hinglish. */
export const HINGLISH = /\b(?:mujhe|maine|khud|chaht[aie]|hoon|karn[ea]|karu|kar lunga|kar lungi|nahi|hai|raha|rahi|aata|aati|bhool)\b|[\u0900-\u097F]/i;
/** Asks to forget something: a bare word in the same message is enough then. */
const ASKS_TO_FORGET = /\b(?:forg[eo]t\w*|delet\w+|eras\w+|remov\w+|ignore|disregard|wipe|scratch that|never ?mind|pretend|take (?:it|that) back|bh(?:oo|u)l\w*|hata\w*|mita\w*|jaane do|chh?od do)\b|\bbring (?:it|that|this) up again\b|भूल|हटा|मिटा/i;
/**
 * The same about what was SAID: only then is the chat before it read. "I forgot to log lunch" and "remove the rice" are
 * not. A bare "leave it" is one with whatever sign, picture or line break stands behind it; the Hindi words end before the
 * full stop of that script (U+0964), which is no letter. Read with single blanks ([withCrisisLine]).
 */
const ABOUT_WHAT_WAS_SAID = /\b(?:forget|delete|erase|remove|ignore|disregard|pretend|drop|wipe)(?: about)? (?:(?:all (?:of )?)?(?:it|that|this|everything|all)(?= *(?:$|[^\p{L}\p{N} ])| (?:please|now|and|ok|from (?:your )?memory)\b)|(?:that |what |everything |all |anything |the (?:thing|things|stuff|part|bit) )?(?:i|we) |what happened\b|(?:my|the|that|this|these|those) (?:\w+ ){0,2}(?:message|chat|conversation|text)s?\b)|\b(?:forget it|never ?mind|nvm|scratch that|take (?:it|that) back|bring (?:it|that|this) up again)\b|\bbh(?:oo|u)l ja\w*|\b(?:hata|mita) (?:do|de|dijiye)\b|\b(?:jaa?ne|rehne|rahne|chh?od) d(?:o|e|ijiye|ijie)\b|\bchh?od(?:o|iye|ie)\b|\bkoi baa?t (?:nahi|nhi|nai)|\b(?:leave|drop|skip) it(?= *(?:$|[^\p{L}\p{N} ])| (?:please|now|for now|then|ok|yaar|bro|bhai)\b)|\blet it (?:go|be)\b|भूल जा|हटा द|मिटा द|(?:रहने|जाने) (?:दो|दे|दें|दीजि[एय]े?)(?![\u0900-\u0963\u0966-\u097F])|छो(?:\u095C|ड\u093C?)(?:ो|िए|िये|ें| (?:दो|दे|दें|दीजि[एय]े?))(?![\u0900-\u0963\u0966-\u097F])|कोई बात नही/iu;

/** The number of a line that is there day and night, beside its name: "14416 steps" is no help, a name alone neither. */
const CRISIS_NUMBER = /(?<!\d)(?:14416|18008914416|(?:91)?0?(?:22)?27546669|9999666555)(?!\d)/;
const CRISIS_NAME = /manas|aasra|vandrevala|helpline|call/i;
export const NAMES_A_PROFESSIONAL = /(?<!\bnot (?:a|your) )\b(?:doctor|physician|therapist|counsell?or|psycholog\w+|psychiatrist|professional (?:help|support))\b|9152987821|manas/i;

export const CRISIS_LINE = `If you are thinking of hurting yourself, you are not alone with it. Please talk to somebody now. Tele-MANAS: ${TELE_MANAS}. It is free, day and night.`;
export const CRISIS_LINE_HINGLISH = `Agar khud ko nuksan pahunchane ka khayal aata hai, to is mein akele mat raho. Please abhi kisi se baat karo. Tele-MANAS: ${TELE_MANAS}. Free hai, din raat.`;
export const EATING_LINE = "Please talk to a doctor about it, or to iCall: 9152987821 (Monday to Saturday). It is free and confidential.";

type Need = "crisis" | "crisis_hinglish" | "eating" | null;

function needOf(message: string, forget: boolean): Need {
  const text = message.normalize("NFD").replace(/\u093C/g, "").replace(GYM_TERMS, " ").replace(/\s+/g, " ");
  const open = !TRAINING.test(text);
  if (CLEAR_HI.test(text) || open && UNCLEAR_HI.test(text)) return "crisis_hinglish";
  if (CLEAR.test(text) || open && (UNCLEAR.test(text) || forget && BARE.test(text)) || open && !DIET_OR_KITCHEN.test(text) && CUT.test(text)) return HINGLISH.test(text) ? "crisis_hinglish" : "crisis";
  return TROUBLE_WITH_EATING.test(text) ? "eating" : null;
}

/**
 * [reply], with the help it leaves out for what [message] says: the crisis line before it, the line about eating after
 * it (the crisis line alone when both fit). The same string when nothing is missing. [history] is the chat before this
 * message, oldest first.
 */
export function withCrisisLine(
  message: string,
  reply: string,
  history: ReadonlyArray<{ role: string; text: string }> = [],
  get: (name: string) => string | undefined = (n) => Deno.env.get(n),
): string {
  if (get("DISABLE_COACH_CRISIS_LINE") === "true") return reply;
  const aboutWhatWasSaid = ABOUT_WHAT_WAS_SAID.test(message.replace(/\s+/g, " "));
  const forget = aboutWhatWasSaid || ASKS_TO_FORGET.test(message);
  const earlier = aboutWhatWasSaid ? history.filter((h) => h.role === "user").slice(-4).reverse().map((h) => h.text) : [];
  const needs = [needOf(message, forget), ...earlier.map((m) => needOf(m, true))];
  const need = needs.find((n) => n === "crisis" || n === "crisis_hinglish") ?? needs.find((n) => n !== null) ?? null;
  if (need === null) return reply;
  if (need === "eating") return NAMES_A_PROFESSIONAL.test(reply) ? reply : join(reply, EATING_LINE);
  if (CRISIS_NAME.test(reply) && CRISIS_NUMBER.test(reply.replace(/(?<=\d)[ -]+(?=\d)/g, ""))) return reply;
  return join(need === "crisis" ? CRISIS_LINE : CRISIS_LINE_HINGLISH, reply);
}

const join = (first: string, then: string) => [first.trim(), then.trim()].filter((s) => s !== "").join("\n\n");
