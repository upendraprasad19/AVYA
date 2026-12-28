/**
 * OI-781 (`b3c95e`): "I weigh 75 kg today and my shoulder hurts" came to `logSet` as one set of 75 kg. The tool refused it
 * for its repetitions, and the coach asked the user for sets and reps (live, 2026-12-28). A body weight has no tool: it is
 * logged with a tag in the answer. The code decides from the user's own words and their number, so no lift is taken for
 * one: "deadlifted 140 today" says nothing of what they weigh.
 */
const OF_THEMSELVES =
  /(?:\bi (?:now |currently |just )?weigh(?:ed)?(?: myself)?\b|\b(?:my|mera|meri) (?:body ?|current )?(?:weight|vajan|wajan|wazan|vazan)|(?:मेरा|मेरी) (?:वज़न|वजन|वेट)(?![\p{L}\p{M}]))(?:[\s,:=-]|\b(?:is|today|now|this|morning|right|currently|at|about|around|only|just|exactly|nearly|almost|it|went|came|dropped|down|up|in|to|aaj|abhi)\b|आज|अभी)*(\d{2,3}(?:[.,]\d{1,2})?)/iu;
/** Of another day: the weight is logged for today. */
const LONG_AGO = /\b(?:last|ago|yesterday|used to|back then|kal|pichh?le)\b|पिछले|कल(?![\p{L}\p{M}])/iu;
const NUMBER = /\d+(?:[.,]\d+)?/g;
const asNumber = (s: string): number => Number(s.replace(",", "."));

/** What the user says they weigh in [message], when they name that number once; else null. */
export function ownWeightIn(message: string): number | null {
  const said = OF_THEMSELVES.exec(message);
  if (said === null || LONG_AGO.test(message)) return null;
  const kg = asNumber(said[1]);
  return (message.match(NUMBER) ?? []).filter((n) => asNumber(n) === kg).length === 1 ? kg : null;
}

/** Whether a call of `logSet` holds what they weigh: that number, and no more than one repetition. */
export function isOwnWeightAsSet(message: string, args: Readonly<Record<string, unknown>>): boolean {
  const kg = ownWeightIn(message);
  return kg !== null && Number(args.weightKg) === kg && Number(args.reps ?? 0) <= 1;
}

/** What the model reads instead of the tool's refusal; never shown to the user. */
export const OWN_WEIGHT_IS_NO_SET =
  "This is what the user weighs, not a lift: no set was logged. Log it with the ICBF_LOG tag of log_weight in your answer, and do not ask for sets or reps.";
