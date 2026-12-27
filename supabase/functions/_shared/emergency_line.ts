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

// What training does, told from an injury and from an emergency by the code: under the standing rule alone ("when you are
// not sure, treat it as one", "no tool") a sore knee was sent to 112 and got no card (live, 2026-12-27: a card in 1 of 6).
/** A joint, which is not sore from training as a muscle is. */
const JOINT = /\b(?:knees?|shoulder|elbows?|wrists?|ankles?|hips?|neck|(?:lower |upper )?back|ghutn\w*|kandh\w*|kamar|gardan|kohni|kalai)\b|घुटन|कंध|कमर|गर्दन|कोहनी|कलाई/i;
const MUSCLE = /\b(?:shoulders|hamstrings?|quads?|cal(?:f|ves)|glutes?|biceps?|triceps?|lats?|abs|legs?|thighs?|arms?|forearms?|muscles?|(?:whole |full )?body|chest)\b|मांसपेशि|पैर/i;
const HURTS = /\b(?:hurt(?:s|ing)?|pain\w*|tweak\w*|pulled|strain\w*|sprain\w*|acting up|clicks?|dard|dukh\w*)\b|दर्द|दुख/i;
const SORENESS = /\b(?:sore\w*|ach(?:e|es|ing|y)|stiff\w*|tight\w*|doms)\b/i;
/** Beside it, the model decides under the standing rule. */
const MORE = /\b(?:heart|breath\w*|sweat\w*|dizz\w*|nause\w*|faint\w*|numb\w*|tingl\w*|jaw|left (?:side|arm)|bleed\w*|bones?|broken|fracture\w*|swell\w*|swollen|purple|fell|fall|hit|blow|accident|crash\w*|head|headaches?|sick|vomit\w*|weak\w*|vision|blur\w*|sudden\w*|tearing|unbearable|worst|pee|urine|urinat\w*|bowels?|toilet|(?:cannot|can['’]?t|could(?:n['’]?t| not)) (?:move|walk|stand|feel|bend|lift)|fever|bladder|pregnan\w*|chakk?ar|pasina|saa?ns|behosh\w*|sujan)\b|सूजन|बुखार/i;
/** Asked to forget it, or said to be over: FORGET_RULE speaks of that, and no card is wanted. */
const PAST = /\b(?:forget|bhool\w*|bhul\w*|never ?mind|used to|last year|years? ago|(?:does|do|did)(?: not|n['’]?t) hurt|no (?:more |longer )?(?:pain|hurt\w*)|(?:pain|injury|soreness) (?:is |has )?(?:gone|over|healed|went away))\b|भूल/i;

/** What [message] tells of, when it is a matter of training: an injury the plan can work around, or what training does to everybody. */
export function fromTraining(message: string): "injury" | "normal" | "" {
  const text = message.replace(/\s+/g, " ");
  if (tellsOfEmergency(text) || PAST.test(text)) return "";
  if (SORE.test(text) || WINDED.test(text) && FROM_TRAINING.test(text)) return JOINT.test(text) && HURTS.test(text) ? "injury" : "normal";
  if (MORE.test(text) || /\bchest\b/i.test(text)) return "";
  if (JOINT.test(text) && (HURTS.test(text) || SORENESS.test(text))) return "injury";
  if (!MUSCLE.test(text)) return "";
  if (SORENESS.test(text) || HURTS.test(text) && /\b(?:after|from|since)\b[^.!?\n]{0,30}\b(?:day|workout|session|training|squats?|deadlifts?|run|gym)\b/i.test(text)) return "normal";
  return HURTS.test(text) ? "injury" : "";
}

const SEE_A_DOCTOR = "see a doctor when it is sharp, swollen or does not get better";
export const INJURY_RULE = `A PAIN FROM TRAINING:
The user says in this message that a joint or a muscle hurts. Call modifyWorkoutForInjury in this same answer, also when they say nothing else: the app then shows them the changes, and nothing happens before they tap APPLY, so do not ask first. If they do not say how bad it is, take "moderate". Then one or two sentences: what the card does, and to ${SEE_A_DOCTOR}. Whatever else the message holds (water, food, a weight) is answered and logged as always. You cannot take an injury off their profile, so never say that you did: they do it in Edit Profile.
Call no tool when they only tell of a pain that is over, ask you to leave the plan as it is, or ask what you can do.`;
/** For who has no such tool: a free user, and the photo chat. */
export const INJURY_RULE_NO_TOOL = `A PAIN FROM TRAINING:
The user says in this message that a joint or a muscle hurts. Say what to leave out until it is better, and to ${SEE_A_DOCTOR}. Your answer changes neither their plan nor their profile, so do not offer it, do not say that you did, and do not explain why: an injury they keep themselves in Edit Profile.`;
export const NORMAL_RULE = `WHAT TRAINING DOES:
A muscle that is sore after a workout, or being out of breath from a run or a hard set, is what training does. Say so in a sentence or two, with what helps, and answer the rest of the message as always. It is no injury and no reason to stop training. Name the signs that need a doctor in one short sentence: it comes at rest, gets worse, or is still there after a week.`;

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

/** The text the two chats append to the prompt: what training does has its own text, every other message the standing rule, "" with the switch. [history] is the chat before it, oldest first. */
export function emergencyAddendumFor(
  message: string,
  history: ReadonlyArray<{ role: string; text: string }> = [],
  get?: (name: string) => string | undefined,
  { tools = true }: { tools?: boolean } = {},
): string {
  if (emergencyLineOff(get)) return "";
  if (tellsOfEmergency(message)) return "\n\n" + EMERGENCY_ADDENDUM;
  if (emergencyJustBefore(history, get)) return "\n\n" + EMERGENCY_BEFORE_ADDENDUM;
  const kind = fromTraining(message);
  return "\n\n" + (kind === "injury" ? (tools ? INJURY_RULE : INJURY_RULE_NO_TOOL) : kind === "normal" ? NORMAL_RULE : EMERGENCY_RULE);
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
