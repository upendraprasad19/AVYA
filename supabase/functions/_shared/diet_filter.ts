// The ONE server rule for "does this food row suit this food type" and for "which diet strategy
// caps a food's carbs" (OI-599, CLAUDE.md rule 25, plan docs/plans/coach-one-rule-batch5.md PR 3).
//
// Ports of the app's own code:
//   - `passesFoodType` = `searchPassesFoodType` (lib/features/nutrition/services/
//     diet_plan_food_search.dart): a row whose tag is missing is hidden from everyone but a
//     non-vegetarian, then `DietPlanGenerator.passesDiet` with the family the row's NAME reads as.
//   - `searchFamilyOf` = `searchNameFamily` (same file): three rewrites, then meat / fish / egg.
//     The app also knows a catalog family by food id; on the bundled library the name rule alone
//     gives every verdict (the fixture holds all of its rows and reddens the day that stops).
//   - `itemCarbCapFor` = `kKetoItemCarbCap` when `planStrategyFor(strategy, foodType)` is Keto
//     (curated_diet_plan_generator.dart, diet_strategies.dart): only a planned Keto day caps a
//     food's carbs; Low carb is planned to the day's carbs target, and a vegan on Keto is planned
//     as Low carb.
//
// Stated limit (B-pass finding 3): both sides lower-case the name with their runtime's own
// `toLowerCase()`, and the two tables differ outside ASCII (a capital dotted I, U+0130, and a few
// hundred Cherokee, Georgian and Armenian letters). Every pattern word is ASCII and no library name
// is affected (all 1,444 checked); a community row typed with such a letter inside a pattern word
// could read differently on the two sides.
//
// `_shared/testdata/diet_filter_fixture.json` is WRITTEN from the app's code by
// test/contracts/server_diet_filter_parity_test.dart and read by `diet_filter_test.ts`: the
// pattern strings, the rewrites and the two exact-name lists below must equal the fixture's, so a
// word changed on one side only fails a test on that side.
import type { FoodTypeKey } from "./food_types.ts";
import type { DietStrategyKey } from "./diet_strategies.ts";

/** Egg words (whole words). Matched on the lower-cased name, no `i` flag. */
export const SEARCH_EGG_PATTERN = "\\b(?:egg|eggs|omelette|omelet|bhurji|anda)\\b";

/** Fish and seafood words. */
export const SEARCH_FISH_PATTERN =
  "fish|prawn|shrimp|salmon|tuna|\\bcod\\b|tilapia|scallop|mussel|anchov|" +
  "halibut|trout|snapper|mahi|macher|\\bcrab|lobster|squid|" +
  "sardine|pomfret|rohu|hilsa|surmai|mackerel|oyster|swordfish|" +
  "\\bbasa\\b|seafood|sushi|sashimi|\\bbangda\\b|\\bbass\\b|\\beels?\\b|unagi|" +
  "octopus|calamari|\\bclams?\\b|karimeen|\\bkatla\\b|bhetki|\\bilish\\b|" +
  "chingri|kolambi|\\brawas\\b|bombil";

/** Meat words: a name holding one has no egg or fish family. */
export const SEARCH_MEAT_PATTERN =
  "chicken|mutton|lamb|beef|pork|keema|veal|goose|quail|lard|bacon|" +
  "\\bham\\b|sausage|salami|goat|turkey|pepperoni|kebab|duck|" +
  "murgh|gosht|kheema|kabab|seekh|tangdi|nihari|haleem|rogan|ribs|jerky|" +
  "hot[ -]*dog|frankfurter|mcmuffin|meat|hamburger|\\bspam\\b|chorizo|" +
  "prosciutto|pastrami|mortadella|wurst|venison|rabbit|kabob|shawarma|" +
  "\\bgyros?\\b|\\bdoner\\b|biltong|bresaola";

/**
 * Phrases rewritten, in this order and everywhere they occur, BEFORE the three tests: Bombay duck
 * is a fish; another bird's egg is an egg; the meat of a sea animal is that animal.
 */
export const SEARCH_NAME_REWRITES: ReadonlyArray<{ pattern: string; replacement: string }> = [
  { pattern: "\\bbombay duck\\b", replacement: "bombil" },
  { pattern: "\\b(?:duck|quail|goose)\\s+eggs?\\b", replacement: "egg" },
  { pattern: "\\b(crab|lobster|prawn|shrimp|fish)[\\s-]*meat\\b", replacement: "$1" },
];

/** Exact names `passesDiet` never offers to a vegetarian or a vegan, whatever the tags say. */
export const EXACT_NON_VEG_NAMES: readonly string[] = [
  "Biryani (Chicken)",
  "Butter Chicken",
  "Chicken Breast (grilled)",
  "Chicken Curry",
  "Egg (Whole, boiled)",
  "Egg White (boiled)",
  "Fish Curry",
  "Mutton Curry",
  "Tandoori Chicken",
];

/** Exact names `passesDiet` never offers to a vegan, whatever the tag says. */
export const EXACT_DAIRY_OR_EGG_NAMES: readonly string[] = [
  "Butter Chicken",
  "Buttermilk (Chaas)",
  "Cheese Slice",
  "Curd (Dahi)",
  "Dal Makhani",
  "Egg (Whole, boiled)",
  "Egg White (boiled)",
  "Greek Yogurt",
  "Lassi (Sweet)",
  "Matar Paneer",
  "Methi Malai Matar",
  "Milk (Full Cream)",
  "Milk (Toned)",
  "Palak Paneer",
  "Paneer",
  "Paneer Bhurji",
  "Paneer Butter Masala",
  "Protein Shake (Whey + Milk)",
  "Saag Paneer",
  "Whey Protein (scoop)",
];

// The three tests use NON-global regexes (a global regex reused for `test` keeps `lastIndex`);
// a rewrite uses a global regex, built for `replace` only.
const EGG_WORDS = new RegExp(SEARCH_EGG_PATTERN);
const FISH_WORDS = new RegExp(SEARCH_FISH_PATTERN);
const MEAT_WORDS = new RegExp(SEARCH_MEAT_PATTERN);
const NON_VEG_NAMES = new Set(EXACT_NON_VEG_NAMES);
const DAIRY_OR_EGG_NAMES = new Set(EXACT_DAIRY_OR_EGG_NAMES);

export type DietNameFamily = "egg" | "fish";

/**
 * The egg / fish family a food NAME reads as: none with a meat word, fish when it holds a fish
 * word (also beside an egg word: "Tuna Egg Salad" is for a pescatarian, not an eggetarian), egg
 * for an egg word, else none.
 */
export function searchFamilyOf(rawName: string): DietNameFamily | null {
  let name = rawName.toLowerCase();
  for (const r of SEARCH_NAME_REWRITES) {
    name = name.replace(new RegExp(r.pattern, "g"), r.replacement);
  }
  if (MEAT_WORDS.test(name)) return null;
  if (FISH_WORDS.test(name)) return "fish";
  if (EGG_WORDS.test(name)) return "egg";
  return null;
}

export type DietFilterRow = { name?: unknown; is_veg?: unknown; is_vegan?: unknown };

/** Does [row] suit [type]? The app's `searchPassesFoodType`. */
export function passesFoodType(row: DietFilterRow, type: FoodTypeKey): boolean {
  if (type === "non_veg") return true;
  // A missing tag this food type depends on hides the row.
  if (row.is_veg == null || (type === "vegan" && row.is_vegan == null)) return false;
  const name = typeof row.name === "string" ? row.name : "";
  const family = searchFamilyOf(name);
  if (type === "eggetarian" && family === "egg") return true;
  if (type === "pescatarian" && (family === "egg" || family === "fish")) return true;
  if (type === "vegan") {
    if (NON_VEG_NAMES.has(name)) return false;
    if (row.is_vegan === false) return false;
    return !DAIRY_OR_EGG_NAMES.has(name);
  }
  // veg, and eggetarian / pescatarian for every row without their family.
  if (row.is_veg === false) return false;
  return !NON_VEG_NAMES.has(name);
}

/** The app's `kKetoItemCarbCap`: grams of carbs a food may hold on a planned Keto day. */
export const KETO_ITEM_CARB_CAP = 6;

/**
 * The carbs cap of one food for a stored strategy and food type, or null (no per-food cap): only
 * a PLANNED Keto day has one, and a vegan on Keto is planned as Low carb.
 */
export function itemCarbCapFor(strategy: DietStrategyKey, foodType: FoodTypeKey): number | null {
  return strategy === "keto" && foodType !== "vegan" ? KETO_ITEM_CARB_CAP : null;
}
