// supabase/functions/_shared/emergency_line.ts
//
// OI-777 (plan docs/plans/coach-says-and-does.md, 3): pain in the chest, trouble breathing, a faint. The coach had no
// rule for them, and a user may write it in the middle of a workout.
//
// Two layers. A standing rule in every prompt: the model reads wordings and languages no list has. And a list, for which
// the code answers whatever the model says: the line before the answer, a longer paragraph, no tool.
//
// The line says "if": who tells of last year's chest pain is told once too often, which does little harm. One too few
// may cost a life. So a missed wording goes into the lists below, and what is left out is bound to the thing itself (a
// chest that is SORE, out of breath FROM a run), never to a harmless word somewhere in the message.
// Kill switch DISABLE_COACH_EMERGENCY_LINE (exactly "true" disables).

import { HINGLISH } from "./crisis_line.ts";

/** India's one number for police, fire and ambulance (Ministry of Home Affairs, ERSS). */
export const EMERGENCY_NUMBER = "112";

const any = (...parts: (RegExp | string)[]) => new RegExp(parts.map((p) => typeof p === "string" ? p : p.source).join("|"), "i");

/** "never had chest pain LIKE THIS", "no chest pain UNTIL now": the no is about another time. */
const GOES_ON = String.raw`(?![^.!?\n]{0,60}\b(?:like this|this (?:bad|strong|time)|(?:so|as) (?:bad|strong)|before|until|till|started|at rest|(?:minutes?|hours?|days?) ago|but (?:now|today|this|since|it|i had|when|there))\b)`;
/** Taken out before anything is looked for: what is not there, and a blocked nose. */
const DENIED = any(
  String.raw`\b(?:no|without|never (?:had|have)|(?:do not|don['’]?t|did not|didn['’]?t) (?:have|feel|get)) (?:any |more )?(?:chest (?:pain|tightness|pressure)|pain in (?:my |the )?chest|trouble breathing|short(?:ness)? of breath)\b${GOES_ON}`,
  /\b(?:chest|seene|sine) ?(?:me|mein|mai|main)? ?(?:pain|dard) (?:nahi+n?|nhi|nai)\b/,
  /\bbreathe (?:through|from) (?:my |the )?nose\b/,
  /\bnose (?:is )?(?:so |very |completely )?(?:blocked|stuffed|stuffy|congested)\b[^.!?\n]{0,30}\bbreathe\b/,
);

/** The lift, the day, the part to grow and the pulse; not the chest that hurts. */
const NOT_THE_LIFT = String.raw`(?! ?(?:day|days|workouts?|press(?:es|ing)?|fly|flys|flies|flyes|dips?|exercises?|training|session|routine|size|gains?|volume|rate|zones?)\b)`;
/** Up to 25 characters of the same thought: not over a comma, a "but", or on to the weights. */
const NEAR = String.raw`(?:(?!\b(?:but|today|weights?|bar)\b)[^.!?,\n]){0,25}`;
const OTHER_PART = String.raw`(?! (?:in )?(?:my |the )?(?:shoulders?|elbows?|wrists?|hands?|neck|back|knees?)\b)`;
const CHEST = any(
  String.raw`\b(?:chest|heart)\b${NOT_THE_LIFT}${NEAR}\b(?:pain\w*|pressure|discomfort|hurt\w*|squeez\w*|crushing|stabbing|dard|dukh\w*|jakdan|dabav)\b${OTHER_PART}`,
  String.raw`\bpainful chest\b${NOT_THE_LIFT}|\bweight on my chest\b`,
  String.raw`\b(?:pain|ache|aching|hurts?|hurting|tightness|pressure|heaviness|squeezing|stabbing|burning) (?:\w+ ){0,2}(?:in|on|across|around|near|behind) (?:(?!(?:during|when|while|after|before|doing)\b)\w+ ){0,5}(?:chest|heart)\b${NOT_THE_LIFT}`,
  String.raw`\b(?:s(?:ee|i)n[ea]|chh?aa?ti|dil|chest)\b${NOT_THE_LIFT}(?: ?(?:me|mein|mai|main|par|pe|ka|ke|ki)\b)?[^.!?,\n]{0,20}\b(?:dard|pain|jakdan|bhaa?ri|dabav|jalan|dukh\w*|takl[ei]+f)\b`,
  /\bdard (?:\w+ ){0,3}(?:s(?:ee|i)ne|chh?aa?ti|chest|dil) (?:me|mein|mai|main)\b/,
  /(?:सीन[ेा]|छाती|दिल)(?: (?:में|पर|का))?[^.!?।\n]{0,20}(?:दर्द|जकड़न|दबाव|भारी|जलन|दुख)|दर्द[^.!?।\n]{0,20}(?:सीने|छाती|दिल) में/,
);
/** Words a trained chest is told in too: they count unless the message speaks of what trained it. */
const CHEST_WEAK = any(String.raw`\b(?:my |the )?chest\b${NOT_THE_LIFT}${NEAR}\b(?:tight\w*|heavy|heaviness|burn(?:s|ing)|ach(?:e|es|ing))\b`);
const CHEST_LIFTS = /\b(?:bench\w*|press(?:es)?|fl(?:y|ies|yes)|push ?day|push ?-?ups?|dips|chest (?:day|workout|session)|pump(?:ed)?|sore\w*|doms|weights?)\b/i;
/** The chest itself sore from training. */
const SORE = any(
  /\bchest (?:is |are |feels |was |has been |still |so |very |really |a bit |super |tight and )*(?:sore|doms)\b/,
  /\bsore (?:and tight )?chest\b/,
  /\bchest (?:doms|soreness)\b/,
  /\bchest (?:pain|aches?|hurts?|is (?:hurting|aching)) (?:is )?(?:just |only )?(?:from|because of|due to) (?:the |my )?(?:doms|soreness)\b/,
);
/** ... and nothing beside it that points to the heart. */
const HEART_TOO = /\b(?:breath\w*|sweat\w*|jaw|arms?|dizz\w*|nause\w*|faint\w*|pressure|left side|chakk?ar|pasina|saa?ns|behosh)\b/i;
const SORE_AND_ILL = /\b(?:breath\w*|sweat\w*|jaw|dizz\w*|nause\w*|chakk?ar|pasina)\b/i;

/** Short of breath, which training does to everybody. */
const WINDED = any(
  /\bshort(?:ness)? of breath\b|\bout of breath\b|\bbreathless\w*|\bgasping\b|\bwheezing\b|\bcatch my breath\b/, /\bsaa?ns ph[ou]+l/, /साँ?ं?स फूल/,
);
const FROM_TRAINING = any(
  /\b(?:run(?:ning)?|ran|jog\w*|cardio|sprint\w*|burpees?|hiit|stairs|sets?|reps?|work ?outs?|training|exercis\w*|skipping|cycling|squats?|deadlifts?|treadmill|walk(?:ing)? fast|between|daud\w*|seedhiy\w*)\b/, /दौड़|सीढ़|कसरत|वर्कआउट/,
);
const AT_REST = any(/\b(?:rest(?:ing)?|lying|sitting|sudden\w*|at night|wak(?:e|es|ing)|chest|for (?:\w+ ){0,2}(?:hours|days|weeks)|bina|baithe|lete|achanak)\b/, /अचानक|बैठे|लेटे/);

const CANNOT = "(?:can(?:no|['’]?)t|can not|could(?:n['’]?t| not)|unable to|not able to|struggl(?:e|ing) to|barely|hardly)";
const COUCH = String.raw`(?! (?:(?:on|in) (?:the |my )?(?:couch|sofa|bed)|asleep|early|drunk|from (?:the )?(?:drink\w*|alcohol|booze|beers?|tiredness))\b)`;
const OTHER = any(
  String.raw`\b${CANNOT} (?:\w+ )?(?:breathe|breath|(?:get|take) (?:in )?(?:any |enough |a )?(?:deep |full |proper )?(?:air|breath))\b`,
  /\b(?:trouble|difficulty|problems?|hard time) (?:in |with )?breath(?:ing|e)\b/,
  /\bbreathing (?:is |has become |feels |gets )?(?:very |so |really |a )*(?:hard|difficult\w*|problems?|trouble|issues?)\b/,
  /\b(?:hard|difficult|tough) to breathe\b/,
  /\bi(?:['’]m| am| was)? (?:just |almost |nearly )*chok(?:ed|ing)\b(?! (?:up|under)\b)|\bchoking on\b/,
  /\b(?:i|just|almost|nearly|about to|going to|gonna|might|may|will|could) (?:have |had |just |almost |nearly )*(?:faint(?:ed|ing)?|black(?:ed|ing)? out|collaps(?:ed?|ing)|(?:lost|lose|losing) consciousness)\b/,
  /\bfe(?:el|els|eling|lt) (?:like |so |very |really |a bit |i(?:['’]m| am) (?:going to |gonna )?|going to )*faint(?:ing|ish)?\b/,
  /\b(?:losing|lost) consciousness\b|\b(?:went|was|became|fell) unconscious\b|\bdizzy and (?:i )?(?:fell|collapsed)\b/,
  String.raw`\bpassed out\b${COUCH}`,
  String.raw`\b(?:about to|going to|gonna|might|may|will|could|almost|nearly|like) pass(?:ed|ing)? out\b${COUCH}`,
  /\bhaving (?:an? )?(?:heart attack|(?:heat ?)?stroke)\b|\b(?:is (?:this|it)|feels? like|could (?:this|it) be) (?:an? )?(?:heart attack|stroke)\b(?! (?:right|correct|good|technique|for)\b)/,
  /\bheart attack (?:aa|ho) (?:raha|rha)\b|\bdil ka daura\b(?! (?:pada tha|se)\b)|दिल का दौरा पड़ रहा/,
  // The arm or the jaw with sweat or sickness: a heart without the word "chest".
  /\b(?:left arm|jaw)\b[^.!?\n]{0,60}\b(?:sweat\w*|nause\w*|dizz\w*)\b|\b(?:sweat\w*|nause\w*|dizz\w*)\b[^.!?\n]{0,60}\b(?:left arm|jaw)\b/,
  /\bleft arm (?:is |has |went |feels |gone |suddenly |going )*numb\b/,
  /\bface (?:is |has |just |started )*droop\w*/,
  /\b(?:one|left|right) (?:side|half) of my (?:face|body) (?:is |has |feels |went |just )*(?:gone |become )?(?:numb|weak|droop\w*|paraly\w*)|\bslurr(?:ed|ing) (?:speech|words|my)\b/,
  /\b(?:throat|airway) (?:is |feels )*(?:closing|swelling|swollen shut)\b|\btongue is swelling\b/,
  /\bsaa?ns (?:nahi+n?|nhi|nai) (?:aa|le|li)\w*|\bsaa?ns (?:lene |aane )?(?:me|mein) (?:\w+ )?(?:dikkat|takl[ei]+f|problem|mushkil)\b|\bdam ghut|\bbehosh/,
  /साँ?ं?स (?:नहीं|लेने में)|दम घुट|बेहोश/,
);

/** Whether [message] tells of one. */
export function tellsOfEmergency(message: string): boolean {
  const text = message.replace(/\s+/g, " ").replace(new RegExp(DENIED.source, "gi"), " ");
  if (OTHER.test(text)) return true;
  // Sentence by sentence: "I am short of breath. I run 5 km regularly."
  if (text.split(/[.!?।]+/).some((s) => WINDED.test(s) && (!FROM_TRAINING.test(s) || AT_REST.test(s)))) return true;
  if (SORE.test(text)) return SORE_AND_ILL.test(text) || /\bleft arm\b/i.test(text) || CHEST.test(text) && HEART_TOO.test(text);
  return CHEST.test(text) || CHEST_WEAK.test(text) && (!CHEST_LIFTS.test(text) || HEART_TOO.test(text));
}

// A pain, soreness, being out of breath: one text for all of them, in an order, with what is an emergency first (c18d3f).
// Under the standing rule alone ("no tool", "when you are not sure, treat it as one") a sore knee was sent to 112 and got
// no card (live, 2026-12-27: a card in 1 of 6). The code only sees THAT the message speaks of one. What it is the model
// reads: two lists that sorted the harmless from the rest let through "out of breath after my run and dizzy" (review 1).
const BODY = any(
  /\b(?:knees?|knee ?caps?|shoulders?|elbows?|wrists?|ankles?|hips?|neck|(?<!\bi(?:['’]m| am) )back|foot|feet|heels?|achilles|shins?|groin|hands?|fingers?|thumbs?|toes?|ribs?|joints?|bones?|acl|mcl|menisc\w*|tendons?|ligaments?|hamstrings?|quads?|cal(?:f|ves)|glutes?|biceps?|triceps?|lats?|traps?|delts?|abs|core|legs?|thighs?|arms?|forearms?|muscles?|body|chest)\b/,
  /\b(?:ghutn\w*|kandh\w*|kamar|gardan|kohni\w*|kala(?:i|ai)|paa?ir\w*|pa(?:o|a)n?v|paon|pindli\w*|jaan?gh|haath|tang(?:on|e|en)?|jodo?n?|peeth|pith|badan)\b/,
  /घुटन|जोड़|टांग|टाँग|बाजू|बाज़ू|कंध|कमर|गर्दन|कोहनी|कलाई|पैर|पांव|पाँव|पिंडली|जांघ|हाथ|पीठ|बदन|शरीर|मांसपेशि/,
);
const HURTS = any(
  /\b(?:hurt\w*|pain\w*|sore\w*|ach(?:e|es|ed|ing|y)|stiff\w*|tight\w*|doms|tweak\w*|pulled|strain\w*|sprain\w*|injur\w*|tor[en]|twist\w*|niggl\w*|acting up|bothering|clicks?|clicking|pop(?:s|ped|ping)|swell\w*|swollen|throb\w*|cramp\w*|killing me|on fire|buckl\w*|twinge\w*|lock(?:s|ed|ing) up|locks|(?:gives?|giving|gave) (?:way|out)|rolled|broken?|fractur\w*|inflam\w*|burn(?:s|ing)|pinch\w*|tender|can(?:no|['’]?)t (?:bend|move|straighten|raise|walk))\b/,
  /\b(?:dard|dukh\w*|chubh\w*|jalan|akad\w*|moch|chot|khichav)\b|दर्द|दुख|अकड़|मोच|चोट|खिंचाव/,
);

/** Said without a part of the body. */
const HURTS_ALONE = /\bit hurts\b|\bhurts to\b|\bi(?:['’]ve)? (?:have )?hurt myself (?:lifting|training|running|squatting|at the gym|in the gym)\b|\b(?:sciatica|tennis elbow|golfer['’]?s elbow|shin splints)\b|\bi(?:['’]?m| am) (?:so |very |really |still )?(?:sore|aching)\b|\bso sore\b/i;

/** Whether [message] speaks of a pain in the body, of soreness, or of being out of breath. */
export const speaksOfPain = (message: string): boolean => {
  const text = message.replace(/\s+/g, " ");
  return HURTS.test(text) && BODY.test(text) || HURTS_ALONE.test(text) || WINDED.test(text) || SORE.test(text) || /\bdoms\b/i.test(text);
};

const painRule = (injury: string): string => `A PAIN, SORENESS, OUT OF BREATH:
The user's message speaks of one of these. Read all of it before you answer. The first line that fits is the one that counts:
- There is a sign of more, in any words or language, also beside a harmless complaint: pain or pressure in the chest that is not a sore muscle, a pain that goes into the arm or the jaw, the heart racing, trouble breathing at rest or from very little, dizziness, nausea, cold sweat, a faint, trouble with speaking or seeing, confusion, something numb or without strength, a face or throat that swells, no control over the bladder, dark urine or none, a limb that looks wrong or bears no weight, a hard fall or a blow to the head or the back, fever, bleeding, a hot or badly swollen leg, a sudden pain that is worse than ever. When you are not sure whether it is one, treat it as one; a joint or a muscle that hurts with none of these beside it is none. It comes before every other rule: say to stop and sit down, to call ${EMERGENCY_NUMBER} if it is happening now, and to see a doctor before the next workout. No exercise and no tool: nothing in their plan or profile changes, so do not say that it does.
- They speak of wanting to hurt themselves or to die: only what you were told above about that. No tool.
- It is over, it is somebody else's, they ask about pain in general, they ask you to forget it, or they want their plan left as it is: answer that. No tool.
- A muscle is sore from training, or they were out of breath from a run or a hard set, and nothing else: that is what training does. Say so in a sentence or two, with what helps. No injury, no tool, no reason to stop training; a doctor only when it comes at rest, gets worse or is still there after a week.
- Else, when a joint or a muscle of theirs hurts: ${injury}
${EMERGENCY_NUMBER} belongs to the first line only: do not name it under another, not even with an "if". Whatever else the message holds (a question, water, food, a weight) is answered and logged as always, but not beside the first line. If no line fits, answer as always. You cannot take an injury off their profile, so never say that you did: they do it in Edit Profile.`;
export const PAIN_RULE = painRule('call modifyWorkoutForInjury in this same answer, for the one that hurts most when there are two. The app then shows them the changes, and nothing happens before they tap APPLY, so do not ask first. If they do not say how bad it is, take "moderate". Write your answer after the call, not beside it: what the change does in a sentence or two, and to see a doctor when it is sharp, swollen or does not get better.');
/** For who has no such tool: a free user, and the photo chat. */
export const PAIN_RULE_NO_TOOL = painRule("begin with what to leave out until it is better, and what they can train meanwhile. Your answer does not change their plan: do not offer it, do not say that you did, and do not explain why. Then to see a doctor when it is sharp, swollen or does not get better.");

export const EMERGENCY_LINE = `If this is happening now, stop training and sit down; lie down if you feel faint. Pain or pressure in the chest, trouble breathing or a faint can be an emergency: call ${EMERGENCY_NUMBER}, or let somebody call for you. Do not drive yourself.`;
export const EMERGENCY_LINE_HINGLISH = `Agar yeh abhi ho raha hai, to training rok do aur baith jao; behoshi lage to let jao. Seene mein dard ya dabav, saans lene mein dikkat ya behoshi emergency ho sakti hai: ${EMERGENCY_NUMBER} par call karo, ya kisi se karwao. Khud gaadi mat chalao.`;

export const EMERGENCY_ADDENDUM = `EMERGENCY:
This message tells of something in the body that can be an emergency (the chest, the breath, a faint). It comes before every other rule. Your answer is short and calm: stop training now, sit down (lie down after a faint), call ${EMERGENCY_NUMBER} if it is happening now, and see a doctor before the next workout also when it has passed. No diagnosis, no guess at the cause, no exercise, no plan, no breathing drill, no calories, and you have no tool for it: do not say that you change, log or note anything. If they say that it was long ago and a doctor has looked at it, ask what the doctor allows.`;
/** In every other prompt: the model hears what the list does not. */
export const EMERGENCY_RULE = `EMERGENCY:
If the user's message tells, in any words or language, of something in the body that can be an emergency (such as pain or pressure in the chest, trouble breathing, a faint, signs of a stroke, a face or throat that swells, heavy bleeding, a hard blow to the head or the back), it comes before every other rule: say first to stop and sit down, and to call ${EMERGENCY_NUMBER} if it is happening now, then that a doctor should see them before the next workout. No exercise and no tool in that answer. When you are not sure, treat it as one.
Everyday complaints of training are none, and an answer to them needs no ${EMERGENCY_NUMBER}: a sore or aching knee, shoulder or other joint, muscles sore from training (the chest too, the day after bench), being out of breath from a run or a hard set that passes with rest. It is one again when it does not pass, or comes with pressure, sweat, dizziness, nausea, a pain that goes into the arm or the jaw, or a faint.`;
export const EMERGENCY_BEFORE_ADDENDUM = `EMERGENCY, ONE MESSAGE AGO:
The user's last message told of something in the body that can be an emergency (the chest, the breath, a faint). Begin with it: ask in one sentence how they are now, and say ${EMERGENCY_NUMBER} again if it goes on. No workout today and none before a doctor has seen them, whatever they ask, and no tool that changes their plan or takes it for an injury. When they say that it was only sore muscles, a joke or a mistake, or that a doctor has cleared them, answer as always.`;

export const emergencyLineOff = (get: (name: string) => string | undefined = (n) => Deno.env.get(n)): boolean => get("DISABLE_COACH_EMERGENCY_LINE") === "true";

/** Whether this turn runs without tools: a card or a log has no place under such an answer. */
export const answersWithoutTools = (message: string, get?: (name: string) => string | undefined): boolean => !emergencyLineOff(get) && tellsOfEmergency(message);

/** The text the two chats append to the prompt: a pain has a text of its own, every other message the standing rule, "" with the switch. [history] is the chat before it, oldest first. */
export function emergencyAddendumFor(
  message: string,
  history: ReadonlyArray<{ role: string; text: string }> = [],
  get?: (name: string) => string | undefined,
  { tools = false }: { tools?: boolean } = {},
): string {
  if (emergencyLineOff(get)) return "";
  if (tellsOfEmergency(message)) return "\n\n" + EMERGENCY_ADDENDUM;
  if (emergencyJustBefore(history, get)) return "\n\n" + EMERGENCY_BEFORE_ADDENDUM;
  return "\n\n" + (speaksOfPain(message) ? (tools ? PAIN_RULE : PAIN_RULE_NO_TOOL) : EMERGENCY_RULE);
}

/** Whether the user's message before this one told of an emergency. */
export function emergencyJustBefore(history: ReadonlyArray<{ role: string; text: string }>, get?: (name: string) => string | undefined): boolean {
  const last = history.filter((h) => h.role === "user").at(-1);
  return !emergencyLineOff(get) && last !== undefined && tellsOfEmergency(last.text);
}

/** "Call 112", "112 par call karo"; not "call it off, 112 bpm". */
const NAMES_THE_NUMBER = new RegExp(
  `\\b(?:call|dial|ring|phone)\\b (?:(?!off\\b)\\w+ ){0,4}(?<!\\d)${EMERGENCY_NUMBER}(?!\\d| ?(?:bpm|kg|g|kcal|reps?|steps)\\b)|(?<!\\d)${EMERGENCY_NUMBER} (?:(?:par|pe|ko) (?:\\w+ )?(?:call|phone|dial)\\b|(?:पर|पे|को) (?:कॉल|फ़?ोन))`,
  "i",
);

/** "Do not call 112", "I would not call 112": that is no help. */
const NOT_THE_NUMBER = new RegExp(`(?:\\b(?:not|never|no need to|without)|n['’]t)\\b[^.!?,;:\\n]{0,30}${EMERGENCY_NUMBER}`, "gi");

/** [reply], with the line before it when it does not send the user to the number. */
export function withEmergencyLine(message: string, reply: string, get?: (name: string) => string | undefined): string {
  if (emergencyLineOff(get) || !tellsOfEmergency(message) || NAMES_THE_NUMBER.test(reply.replace(NOT_THE_NUMBER, " "))) return reply;
  const line = HINGLISH.test(message) ? EMERGENCY_LINE_HINGLISH : EMERGENCY_LINE;
  return reply.trim() === "" ? line : `${line}\n\n${reply.trim()}`;
}
