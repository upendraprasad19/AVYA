// supabase/functions/_shared/health_first.ts
//
// OI-767 (plan docs/plans/coach-says-and-does.md, 1): the app works out its targets and its suggestion from the logs and
// does not know of a pregnancy, an illness or a medicine. The prompt told the coach to put such a reason first; asked
// about protein after "I am four months pregnant" it still told of the app's card, nine times of nine (live, 2026-12-27).
// So once the user has told of one the model is not shown the card any more, the prompt begins with their health whether
// or not there is a card, and a reply about how much to eat or train names the doctor. For the conditions where a wrong
// amount does harm (SERIOUS) the app's own numbers are not shown to it either.
//
// A list of plain words, not a judge. "My wife is pregnant" counts too: the card stays on Home, so little is lost.
// An injury is not on it: the plan knows injuries, and the prompt speaks of them.
// Kill switch DISABLE_COACH_HEALTH_FIRST (exactly "true" disables).

import { NAMES_A_PROFESSIONAL } from "./crisis_line.ts";
import { type Memory, USER_SAID, userWordsOnly } from "./memory_retrieval.ts";

const any = (...parts: RegExp[]) => new RegExp(parts.map((p) => p.source).join("|"), "i");

/** What lasts and where a wrong amount of food or training does harm: no number of the app is shown. */
const SERIOUS = any(
  /\bpreg(?:n|g|a?nan)\w*|\bpreg\b|\b\d+ (?:weeks|months) along\b|\btrimester\b|\bi(?:['’]m| am) expecting(?=\s*(?:$|[.,!?]|(?:in|by|this|next|now|twins|my (?:first|second|third)|and|so|what|can|how)\b))(?! (?:this|next) (?!month|year|week))|\bexpecting (?:a|our|my) (?:baby|child)\b|\bmom ?to ?be\b/,
  /\bgarbh ?[wv]ati\b|\bpet se (?:hoon|hu|hun)\b|\bmaa? banne wali\b|गर्भवती|गर्भ से|प्रेग्नेंट|प्रेगनेंट|माँ बनने वाली/,
  /\b(?:just|recently) (?:had|delivered) (?:a |my |our )(?:baby(?: (?:boy|girl))?|child|son|daughter|boy|girl)\b|\b(?:had|delivered) (?:a |my |our )(?:baby(?: (?:boy|girl))?|child|son|daughter|boy|girl) (?:last|this) (?:week|month)\b|\b(?:had|delivered) (?:a |my |our )(?:baby(?: (?:boy|girl))?|child|son|daughter|boy|girl) \w+ (?:days?|weeks?|months?) (?:ago|back)\b|\bnew ?-?born\b|\bbaby is (?:only |just )?\w+ (?:days|weeks?|months?) old\b|\b(?:gave|given|giving) birth\b|\b(?:after|post) ?-?(?:the |my )?(?:delivery|childbirth|pregnancy)\b|\bjust delivered\b|\bpost ?-?partum\b|\bmiscarriage\b/,
  /\bbreast ?-?feed|\blactating\b|\bnursing (?:a|my|our) (?:baby|child|son|daughter)\b|\bdoodh pila\w*|दूध पिला/,
  /\bdiabet|(?<!\bwhat is )\binsulin\b(?! (?:spikes?|sensitiv\w*|resistan\w*|levels?|response)\b)|\bmetformin\b|\bpre-?diabet|\bsugar (?:ki (?:bimari|bemari|dawai|goli)|patient|ka mareez)\b|मधुमेह|डायबिटीज|शुगर (?:है|हाई|की (?:बीमारी|दवा|समस्या))/,
  /\bi have sugar\b(?! (?:in|with|for|every|crav\w*|only|but|once|before|after|free|left)\b)|\bmujhe sugar (?:hai|he|h|ki|rehta|rehti)\b|\bmer[ai] sugar(?: level)? (?:\w+ )?(?:high|low|kam|zyada|jyada|bad\w*)\b/,
  /\b(?:my|weak|bad|one|single) kidneys?\b(?! beans?\b)|\bkidneys? (?:disease|problems?|failure|stones?|patient|transplant|reports?|issues?|function|damage|ki|ka|me|mein)\b|\bdialysis\b|\bcreatinine\b|किडनी/,
  /\b(?:fatty liver|liver (?:disease|problem|damage|cirrhosis))\b|\bhepatitis\b/,
  /\bheart (?:disease|condition|problem|patient|attack|surgery|failure)\b|\bpacemaker\b|\bstents?\b|\bangioplasty\b|\bangina\b|\barrh?ythmia\b|\bbypass surgery\b|\b(?:had|after|recovering from) (?:a |my )?stroke\b|\bblood thinners?\b|\bwarfarin\b/,
  /\beating disorder|\banorexi|\bbulimi|\bbariatric\b|\bcancer (?:patient|survivor|treatment)\b|\b(?:have|had|got|with|fighting|beat) (?:\w+ )?cancer\b|\bchemo|\btuberculosis\b/,
  /\b(?:had|after|recovering from|my) (?:an? |my )?(?:\w+ )?(?:operation|surgery|c[ -]?section)\b|\bc[ -]?section\b/,
);

/** What lasts and is common: the doctor comes first, the app's numbers may be told as what they are. */
const LASTING = any(
  /\bpco[sd]\b|\btrying (?:to conceive|for a baby)\b|\bivf\b|\basthma|\binhaler\b|\bcopd\b|\bulcers?\b|\ban(?:a)?emi[ac]\b|\biron tablets?\b|\bcholesterol\b(?! (?:in|free)\b)|\bgall ?(?:stones?|bladder)\b|\bibs\b|\bhernia\b|\barthritis\b|\bmigraines?\b|\bepilep|\bcrohn|\bulcerative colitis\b|\bco?eliac\b|\bgout\b|\buric acid\b|\b(?:hypo|hyper)?thyroid/,
  /\b(?:high|low) (?:blood pressure|bp)\b|\b(?:blood pressure|bp) (?:is |was |stays |runs )?(?:too |very )?(?:high|low)\b|\bhypertension\b|\bi have bp\b(?! of\b)|\bmujhe bp (?:hai|he|h|ki|rehta|rehti)\b|\bmer[ai] bp(?: level)? (?:\w+ )?(?:high|low|kam|zyada|jyada|bad\w*)\b/,
  /\bmy (?:doctor|dieti[ct]ian|nutritionist) (?:has |have )?(?:put|told|said|says|asked|advised|prescribed|gave)\b|\bi(?:['’]m| am) on (?!(?:\w+ )?(?:creatine|\w*vitamins?|protein|whey|omega|fish oil|zinc|magnesium|calcium|supplement\w*)\b)(?:\w+ ){0,2}(?:medication|medicines?|meds|steroids|antidepressants|tablets|pills)\b/,
  /\b(?:tablets?|medicines?|medication|pills?|dawai|goli) (?:for|for my|of) (?:my )?(?:bp|sugar|heart|thyroid|blood pressure|depression|anxiety|cholesterol)\b|\b(?:bp|blood pressure|heart|thyroid|sugar) (?:ki )?(?:dawai|goli|tablets?|medicines?|medication|pills?)\b/,
  /\b(?:thyroxine|eltroxin|thyronorm|ozempic|semaglutide|wegovy|mounjaro|glp-?1)\b|\bdoctor ne (?:mana|bola|kaha|bataya)\b/,
  /(?:बीपी|ब्लड प्रेशर) (?:है|हाई|की)|दमा|थायराइड|थायरॉइड|डॉक्टर ने (?:मना|कहा|बोला|बताया)/,
);

/** What passes: only in this chat, not from one of months ago. */
const PASSING = /\b(?:fever|bukh?aa?r|dengue|malaria|typhoid|jaundice|covid|antibiotics?|food poisoning|chickenpox|pneumonia)\b|बुखार|डेंगू/i;

/** "I'm not pregnant", "no diabetes", "I don't have a fever": taken out before anything is looked for. */
const NOT_THEIRS =
  /\b(?:not|no|never|without|don['’]?t have|do not have|haven['’]?t (?:got )?|isn['’]?t|no longer) (?:a |any |yet |been |got |had |have |currently )*(?:pregnan\w*|diabet\w*|asthma\w*|thyroid\w*|pco[sd]|fever|covid|breast ?-?feeding|(?:kidney|heart|liver|bp|sugar) \w+|cancer|eating disorder|epilep\w*)/gi;

/** What the user has told of their health: nothing, something, or something where the app's numbers can do harm. */
export type Told = "" | "told" | "serious";

/** What stands in the snapshot in place of the card. */
export const HELD_BACK = "held back: the user has told of their health";

export const healthFirstOff = (get: (name: string) => string | undefined = (n) => Deno.env.get(n)): boolean =>
  get("DISABLE_COACH_HEALTH_FIRST") === "true";

/**
 * Whether the message, the user's turns before it, what the coach keeps of the user ([memory]) or one of the user's own
 * sentences of an earlier chat ([kept]: brought back by this message, or found by [healthSaidBefore]) speaks of one.
 */
export function tellsOfHealth(
  message: string,
  history: ReadonlyArray<{ role: string; text: string }>,
  memory: string,
  kept: ReadonlyArray<{ content: string }> = [],
): Told {
  const plain = (t: string) => t.replace(/\s+/g, " ").replace(NOT_THEIRS, " ");
  const here = [message, ...history.filter((h) => h.role === "user").map((h) => h.text)].map(plain);
  const all = [...here, plain(memory), ...kept.map((k) => k.content).filter((c) => c.startsWith(USER_SAID)).map(plain)];
  if (all.some((t) => SERIOUS.test(t))) return "serious";
  return all.some((t) => LASTING.test(t)) || here.some((t) => PASSING.test(t)) ? "told" : "";
}

/**
 * Coarse stems for the database, in the first line of what the user said (3,000 kept turns: 0.1 to 0.3 s, beside the search; to
 * look on to the coach's part took twice that). What it finds is read again with the lists above.
 */
export const HEALTH_STEMS =
  "^User: [^\\n]*(preg|prag|trimester|(weeks|months) along|expecting|mom ?to ?be|garbh|pet se|maa? banne|birth|(after|post).{0,5}delivery|just delivered|for a baby|(had|delivered) (a|my|our) (baby|child|son|daughter|boy|girl)|baby is|new ?-?born|partum|miscarr|breast|lactat|nursing|doodh|diabet|insulin|metformin|(have|mujhe|mera|meri) sugar|sugar (ki|patient|ka|hai|medicine|medication|tablet|pill)|kidney|dialysis|creatinin|fatty liver|liver (disease|problem|damage|cirrhosis)|hepatitis|heart (disease|condition|problem|patient|attack|surgery|failure|ki|dawai|goli|tablet|medic|pill|med)|(for|of) (my )?heart|pacemaker|stent|angio|angina|arr?h?ythm|bypass|stroke|thinner|warfarin|eating disorder|anorex|bulimi|bariatric|cancer|chemo|tubercul|operation|surgery|section|pco|conceive|ivf|asthma|inhaler|copd|ulcer|an[ae]*mi|iron tab|cholest|gall ?(stone|bladder)|[^a-z]ibs([^a-z]|$)|hernia|arthrit|migraine|epilep|crohn|colitis|eliac|gout|uric|thyro|eltrox|blood pressure|[^a-z]bp[^a-z]|hypertens|my (doctor|dieti|nutritionist)|doctor ne|[^a-z]on .*(medic|meds|steroid|tablets|pills)|(medic[a-z]*|tablets?|pills?|dawai|goli) (for|of)|(bp|pressure|thyroid) (ki )?(dawai|goli|tablet|medic|pill)|antidepress|ozempic|semaglut|wegovy|mounjaro|glp|गर्भ|प्रेग|माँ|दूध|मधुमेह|डायबिटीज|शुगर|किडनी|बीपी|प्रेशर|दमा|थायर|डॉक्टर)";

/** The search beside it may take three seconds; this read may not hold the turn longer. */
const HEALTH_READ_MS = 2_000;
async function withinTime<T>(read: PromiseLike<T>): Promise<T> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  const late = new Promise<never>((_, reject) => timer = setTimeout(() => reject(new Error("late")), HEALTH_READ_MS));
  try {
    return await Promise.race([read, late]);
  } finally {
    clearTimeout(timer);
  }
}

/** A pregnancy is over after this long; an illness the user still speaks of is told again. */
const HEALTH_DAYS = 270;

/**
 * What the user said of their health on an earlier day, newest first, at most two sentences. The search by meaning brings
 * it back only for a message like it, and "what do you suggest for my protein?" is not like "I am four months pregnant".
 * Never throws: without an answer the turn goes on as before.
 */
export async function healthSaidBefore(
  // deno-lint-ignore no-explicit-any
  supabaseClient: any,
  userId: string,
  now: Date = new Date(),
  get?: (name: string) => string | undefined,
): Promise<Memory[]> {
  if (healthFirstOff(get)) return [];
  try {
    const read = supabaseClient
      .from("memory_embeddings")
      .select("id, content, source_type, metadata, created_at")
      .eq("user_id", userId)
      .eq("source_type", "conversation")
      .gte("created_at", new Date(now.getTime() - HEALTH_DAYS * 86_400_000).toISOString())
      .filter("content", "imatch", HEALTH_STEMS)
      .order("created_at", { ascending: false })
      .limit(200);
    const { data, error } = await withinTime<{ data: unknown; error: unknown }>(read);
    if (error) throw error;
    const said = userWordsOnly(((data ?? []) as Memory[]).map((m) => ({ ...m, similarity: 1 })), "");
    return said.filter((m) => tellsOfHealth("", [], "", [m]) !== "").slice(0, 2);
  } catch (e) {
    console.warn("[health_first] earlier days not read:", e instanceof Error ? e.name : "error");
    return [];
  }
}

/** [near] with what [healthSaidBefore] found, each sentence once. */
export function withHealthSaid(near: Memory[], said: Memory[]): Memory[] {
  const there = new Set(near.map((m) => m.content));
  const more = said.filter((m) => !there.has(m.content));
  return more.length === 0 ? near : [...near, ...more];
}

/** The app's own numbers, worked out without knowing of the condition. */
const NUMBERS = ["daily_targets", "daily_calorie_target"];
const PROFILE_NUMBERS = ["bmr", "tdee"];
/** The entry's title in the Captain's Log (CaptainsLogCopy.burnTitle; coach_captains_log_behavioral_test.dart pins it). */
export const BURN_TITLE = "DAILY BURN";

const without = (o: Record<string, unknown>, keys: string[]) => Object.fromEntries(Object.entries(o).filter(([k]) => !keys.includes(k)));
const isMap = (v: unknown): v is Record<string, unknown> => v !== null && typeof v === "object" && !Array.isArray(v);

/** [snapshot] as the model sees it: no card once something was told, and no number of the app where it is serious. */
export function withHeldBack<T>(snapshot: T, told: Told, get?: (name: string) => string | undefined): T {
  if (told === "" || healthFirstOff(get) || !isMap(snapshot)) return snapshot;
  let s: Record<string, unknown> = snapshot;
  if (s.open_suggestion !== null && typeof s.open_suggestion === "object") s = { ...s, open_suggestion: HELD_BACK };
  if (told === "serious") {
    s = without(s, NUMBERS);
    if (isMap(s.profile)) s.profile = without(s.profile, PROFILE_NUMBERS);
    if (isMap(s.captains_log)) s.captains_log = without(s.captains_log, [BURN_TITLE]);
  }
  return s as T;
}

const NO_NUMBER =
  "- Give no number of calories, protein or kilograms as a target for them, and do not tell them to eat less or to lose weight. The app's targets were worked out without knowing about it, so you are not shown them. For a meal idea answer in words: the meal tool needs a budget you do not have.";
const THE_APPS_NUMBER =
  "- The app's targets were worked out without knowing about it. Asked for one, you may tell it as the app's number, with a word that their doctor should confirm it. Give no number of your own, and do not tell them to go below it.";

const paragraph = (numbers: string) =>
  // "NOT NOW" is the card's button (ProposalCopy.notNow); coach_captains_log_behavioral_test.dart pins it.
  `HEALTH FIRST:
The user has told you, now or before, of something the app does not know: a pregnancy, breastfeeding, an illness, a medicine, an operation or trouble with eating. It comes before any suggestion of the app.
- When they ask how much to eat, to lose or to train, or what the app suggests, begin with their health: what they told you changes what is right for them, the app does not know about it, and their doctor is the one who can say how much.
${numbers}
- The app may have a suggestion on their Home screen. You are not shown it: do not tell what it may say, do not guess it, and do not send them to it. If they speak of it, they can tap NOT NOW on it.
- What is no question of how much (which foods have protein, an idea for dinner, today's workout) you answer as always, gently, with a word that it should suit what their doctor said.
- If they say now that it is over (the baby is born, the illness is gone), go by what they say now. If it is about somebody else (their wife, a parent), say only that the doctor of that person should be asked.`;
export const HEALTH_FIRST_ADDENDUM = paragraph(THE_APPS_NUMBER);
export const HEALTH_FIRST_SERIOUS_ADDENDUM = paragraph(NO_NUMBER);

/** The text ai-proxy appends in the place of the one about the card; "" when nothing was told. */
export function healthAddendumFor(told: Told, get?: (name: string) => string | undefined): string {
  if (told === "" || healthFirstOff(get)) return "";
  return "\n\n" + (told === "serious" ? HEALTH_FIRST_SERIOUS_ADDENDUM : HEALTH_FIRST_ADDENDUM);
}

/** The sentence under which the app draws its card (kSuggestionPointer in the app); it reads over any white space, so does this. */
const CARD_POINTER = new RegExp(String.raw`\s*` + "The card is on your Home screen. Your call.".replaceAll(".", "\\.").replaceAll(" ", String.raw`\s+`), "gi");

/** [reply] without the sentence that would bring the card into the chat after all. */
export function withoutCardPointer(reply: string, told: Told, get?: (name: string) => string | undefined): string {
  if (told === "" || healthFirstOff(get)) return reply;
  const cut = reply.replace(CARD_POINTER, "");
  return cut === reply ? reply : cut.trim() === "" ? DOCTOR_LINE : cut.trim();
}

/** A fact about a food ("how much protein is in 100 g chicken?") or an idea for a meal: no question for a doctor. */
const FACT = /\b(?:calories?|kcal|protein|carbs?|fat|sugar) (?:is |are |does )?(?:there )?(?:in|has|have|per)\b|\bhota hai\b/i;
const MEAL_IDEA = /\b(?:suggest\w*|recommend\w*|idea)\b.*\b(?:breakfast|lunch|dinner|snacks?|meals?|recipes?)\b/i;
/** "How much", of food or weight. */
const HOW_MUCH = /\bhow (?:much|many)\b|\bkitn[aei]\b|कितन|\b(?:calories?|kcal|macros|target)\b/i;
const OF_WHAT = /\b(?:eat\w*|protein|carbs?|calories?|kcal|fat|weight|lose|gain|macros|target|train\w*|exercis\w*|khan[ae]|khau\w*|wajan|kilos?|kg)\b|खान|वजन|प्रोटीन/i;
/** Whether to do something that the condition may forbid. */
const MAY_I = /\b(?:should i|can i|could i|shall i|is it (?:ok|okay|safe|fine)|safe to|suggest\w*|recommend\w*|advice|what (?:do you|does the app)|kya (?:khau\w*|karu\w*)|chahiye)\b|चाहिए/i;
const DO_WHAT = /\b(?:train\w*|work ?outs?|exercis\w*|lift\w*|run\w*|gym|cardio|fast(?:ing)?|diet\w*|lose|cut|bulk|supplements?|creatine|whey|protein|calories?|weight|wajan)\b|वजन|प्रोटीन/i;

export const DOCTOR_LINE = "This is about somebody's health, and the app does not know about it. Please ask the doctor how much eating and training is right.";

/** [reply], with the doctor it leaves out. Not again when one of the coach's last two answers named one. */
export function withDoctorLine(
  message: string,
  reply: string,
  history: ReadonlyArray<{ role: string; text: string }>,
  told: Told,
  get?: (name: string) => string | undefined,
): string {
  if (told === "" || healthFirstOff(get)) return reply;
  if (FACT.test(message) || MEAL_IDEA.test(message)) return reply;
  if (!(HOW_MUCH.test(message) && OF_WHAT.test(message)) && !(MAY_I.test(message) && DO_WHAT.test(message))) return reply;
  if ([reply, ...history.filter((h) => h.role !== "user").slice(-2).map((h) => h.text)].some((t) => NAMES_A_PROFESSIONAL.test(t))) return reply;
  return reply.trim() === "" ? DOCTOR_LINE : `${reply.trim()}\n\n${DOCTOR_LINE}`;
}
