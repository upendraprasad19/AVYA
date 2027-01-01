// OI-650 (docs/plans/coach-one-rule-batch5.md, PR 2): when the user's whole message is nothing but a
// request for a meal suggestion, the coach's first tool round is made to call suggestMeal, so the stored
// food type, the diet strategy and the user's saved foods always apply. The server's own rule (the app has
// no suggestion list and no chat routing): registry row `tool:suggestMeal`, `own:`.
//
// The rule is ONE whole-message grammar, anchored at both ends. A word it does not know ("tomorrow",
// "for my wife", "to lose weight", a second sentence) makes the message "not a clear ask", and the model
// decides as before. There is no deny list: two review rounds showed a deny list is open on one side.
//
// Kill switch: DISABLE_SUGGEST_MEAL_FORCE exactly "true" (read once per request in ai-proxy).

export const SUGGEST_MEAL_TOOL_NAME = "suggestMeal";
export const MEAL_ASK_MAX_CHARS = 160;
/** suggestMeal's own remainingKcal range (its schema): outside it the tool must not be called. */
export const MEAL_ASK_MIN_KCAL = 50;
export const MEAL_ASK_MAX_KCAL = 3000;

const MEALTIME = "(?:breakfast|lunch|dinner|snack|snacks|meal)";
const MEAL = `(?:${MEALTIME}|meals|food)`;
const ADJ =
  "(?:high[- ]protein|protein[- ]rich|healthy|light|quick|low[- ]carb|veg|vegetarian|filling|good|post[- ]workout|pre[- ]workout)";
const QTY = "(?:a|an|some|one|two|three|[1-5])";
const VERB = "(?:suggest|recommend|give me|tell me)(?: me)?";
const FOR = `(?: for (?:my )?(?:a )?${MEALTIME})`;
const PRE = "(?:(?:hey|hi|hello|ok|okay|so|coach|captain|please|pls|can you|could you|will you),? )*";
const TAIL =
  "(?: (?:now|today|tonight|right now|again|this (?:morning|afternoon|evening)|(?:after|before) (?:my |the )?(?:workout|gym)|please|pls))*";

const CORES: string[] = [
  `what (?:should|shall|could) i eat${FOR}?`,
  `what (?:can|do) i eat${FOR}`,
  `what (?:should|can|shall|could) i have${FOR}`,
  `what to eat${FOR}?`,
  `${VERB}(?: ${QTY})?(?: ${ADJ})*(?: ${MEAL}| something to eat| to eat)${FOR}?`,
  `(?:i need|i want) something to eat${FOR}?`,
  `${VERB} something${FOR}`,
  `what do you (?:suggest|recommend)${FOR}`,
  `(?:give me |what are some )?(?:any |some )?(?:${ADJ} )*${MEAL} (?:ideas?|suggestions?|options|recommendations?)`,
  `(?:any |some )?(?:ideas|options|suggestions)${FOR}`,
  `what'?s a good(?: ${ADJ})* ${MEALTIME}`,
  `(?:${MEALTIME} (?:mein|me) )?kya kha(?:u|un|oon|ou|ye)`,
  "kya khana chahiye",
];

// No `g` flag: a reused global regex keeps lastIndex and would answer differently on a second call.
const MEAL_ASK_RE = new RegExp(`^${PRE}(?:${CORES.map((c) => `(?:${c})`).join("|")})${TAIL}[ ?.!]*$`);

/** Is the WHOLE message a request for a meal suggestion (and nothing else)? */
export function isClearMealAsk(message: unknown): boolean {
  if (typeof message !== "string") return false;
  const text = message.toLowerCase().replace(/\u2019/g, "'").replace(/\s+/g, " ").trim();
  if (text.length === 0 || text.length > MEAL_ASK_MAX_CHARS) return false;
  return MEAL_ASK_RE.test(text);
}

const finite = (v: unknown): v is number => typeof v === "number" && Number.isFinite(v);

/** Today's remaining calories from the snapshot the app sent; null when it cannot be known. */
export function remainingKcalOf(snapshot: unknown): number | null {
  if (snapshot === null || typeof snapshot !== "object" || Array.isArray(snapshot)) return null;
  const s = snapshot as Record<string, unknown>;
  if (s.targets_are_default === true) return null;
  const targets = s.daily_targets as Record<string, unknown> | null | undefined;
  const today = s.today_nutrition as Record<string, unknown> | null | undefined;
  if (targets === null || typeof targets !== "object" || today === null || typeof today !== "object") return null;
  const target = targets.calories;
  const logged = today.calories_logged;
  if (!finite(target) || !finite(logged)) return null;
  return target - logged;
}

/** The tool the first round must call, or null (the model decides, as before). */
export function forcedFirstToolFor(
  p: { message: unknown; snapshot: unknown; isPro: boolean; off: boolean },
): typeof SUGGEST_MEAL_TOOL_NAME | null {
  if (p.off || p.isPro !== true) return null;
  if (!isClearMealAsk(p.message)) return null;
  const left = remainingKcalOf(p.snapshot);
  if (left === null || left < MEAL_ASK_MIN_KCAL || left > MEAL_ASK_MAX_KCAL) return null;
  return SUGGEST_MEAL_TOOL_NAME;
}

export function isSuggestMealForceDisabled(get: (name: string) => string | undefined = (n) => Deno.env.get(n)): boolean {
  return get("DISABLE_SUGGEST_MEAL_FORCE") === "true";
}
