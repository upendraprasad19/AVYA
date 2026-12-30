/**
 * OI-781 (`b3c95e`): "I weigh 75 kg today and my shoulder hurts" came to `logSet` as one set of 75 kg. The tool refused it
 * for its repetitions, and the coach asked the user for sets and reps (live, 2026-12-28). A body weight has no tool: it is
 * logged with a tag in the answer. The code decides from the user's own words and their number, so no lift is taken for
 * one: "deadlifted 140 today" says nothing of what they weigh.
 */
const OF_THEMSELVES =
  /(?:\bi (?:now |currently |just )?weigh(?:ed)?(?: myself)?\b|\b(?:my|mera|meri) (?:body ?|current )?(?:weight|vajan|wajan|wazan|vazan)|(?:मेरा|मेरी) (?:वज़न|वजन|वेट))(?:[\s,:=-]|\b(?:is|today|now|this|morning|right|currently|at|about|around|only|just|exactly|nearly|almost|it|went|came|dropped|down|up|in|to|aaj|abhi)\b|आज|अभी)*(\d{2,3}(?:[.,]\d{1,2})?)(?!\s*(?:lbs?|pounds?|st|stones?)\b)/giu;
/** Of another day: the weight is logged for today. */
const LONG_AGO = /\b(?:last|ago|(?:days?|weeks?|months?|years?) back|earlier|yesterday|used to|back then|kal|pichh?le|tha)\b|पिछले|(?<![\p{L}\p{M}])(?:कल|था)(?![\p{L}\p{M}])/iu;
/** They tell of a set: then their weight may be on the bar. */
const TELLS_OF_A_SET = /\b(?:reps?|sets?|once|single|baar)\b|(?<![\p{L}\p{M}])(?:रेप|सेट|बार)(?![\p{L}\p{M}])/iu;
/** "My weight" alone is also what lifters call the load. */
const MAYBE_THE_LOAD = /^(?:my|mera|meri) (?!body|current)|^मे/iu;
const NUMBER = /\d+(?:[.,]\d+)?/g;
const asNumber = (s: string): number => Number(s.replace(",", "."));

/** What the user says they weigh in [message], when they say it once and name that number once; else null. */
function ownWeight(message: string): { kg: number; maybeTheLoad: boolean; onlyNumber: boolean } | null {
  const said = [...message.matchAll(OF_THEMSELVES)];
  if (said.length !== 1 || LONG_AGO.test(message) || TELLS_OF_A_SET.test(message)) return null;
  const kg = asNumber(said[0][1]), numbers = message.match(NUMBER) ?? [];
  return numbers.filter((n) => asNumber(n) === kg).length === 1 ? { kg, maybeTheLoad: MAYBE_THE_LOAD.test(said[0][0]), onlyNumber: numbers.length === 1 } : null;
}
export const ownWeightIn = (message: string): number | null => ownWeight(message)?.kg ?? null;

/**
 * Whether a call of `logSet` holds what they weigh: that number, no duration, no distance, and no lift they told of. After
 * "my weight", which may be the load, only a call that names no exercise does. A call with repetitions does when their
 * weight is the only number and no word of the exercise is in the message.
 */
export function isOwnWeightAsSet(message: string, args: Readonly<Record<string, unknown>>): boolean {
  const own = ownWeight(message);
  if (own === null || Number(args.weightKg) !== own.kg || Number(args.durationSeconds ?? 0) > 0 || Number(args.distanceKm ?? 0) > 0) return false;
  const repetitions = Number(args.reps ?? 0) > 1;
  if (repetitions && !own.onlyNumber) return false;
  const text = message.toLowerCase();
  const exercise = (String(args.exerciseId ?? "").toLowerCase().match(/[\p{L}\p{M}]{3,}/gu) ?? []).filter((w) => !/^(?:body|weight|bodyweight|weigh|current|morning|today|log)$/.test(w));
  if (own.maybeTheLoad) return exercise.length === 0;
  return repetitions
    ? !exercise.some((w) => text.includes(w))
    : exercise.length === 0 || !text.replace(/[^\p{L}\p{M}]/gu, "").includes(exercise.join(""));
}

/** What the model reads instead of the tool's refusal; never shown to the user. */
export const OWN_WEIGHT_IS_NO_SET =
  "This is what the user weighs, not a lift: no set was logged. Log it with the ICBF_LOG tag of log_weight in your answer, and do not ask for sets or reps.";
