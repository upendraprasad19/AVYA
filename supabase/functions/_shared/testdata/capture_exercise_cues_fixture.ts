/**
 * Writes exercise_cues_fixture.json: the cases the ONE cue parser is held to by both languages (`_shared/exercise_cues_test.ts`,
 * test/contracts/server_exercise_cues_parity_test.dart, which runs the app's own `exerciseCuesOf`). OI-538 Landing 4e-iii.
 * It imports NOTHING from the rule: every expected value is written out here.
 *
 *   ~/.deno/bin/deno run --allow-write=supabase/functions/_shared/testdata supabase/functions/_shared/testdata/capture_exercise_cues_fixture.ts
 *
 * `exercise_cues_test.ts` checks that `fixtureText()` equals the committed file, so a hand edit of the JSON fails.
 * Non-ASCII characters are written as \u escapes (CLAUDE.md §4.9, invisible characters), never raw.
 * Left out on purpose: a whole-number double list item (Dart prints `1.0`, JSON.parse cannot tell it from `1`), the one
 * stated divergence in exercise_cues.ts; no live row has a non-string item (measured 2026-12-04).
 */

const NEL = String.fromCharCode(0x85);
const NBSP = String.fromCharCode(0xa0);
const IDEO = String.fromCharCode(0x3000);
const FULLWIDTH_FIVE = String.fromCharCode(0xff15);

interface Expected {
  cues: string[];
  mistakes: string[];
  breathing: string | null;
  warmup: string | null;
}

interface Case {
  name: string;
  row: Record<string, unknown> | null;
  expected: Expected;
  /** The app's `ExerciseCues.isEmpty` (B-pass A-F2): nothing to show. */
  empty: boolean;
}

const E = (cues: string[], mistakes: string[], breathing: string | null, warmup: string | null): Expected => ({
  cues,
  mistakes,
  breathing,
  warmup,
});

export function buildFixture() {
  const cases: Case[] = [];
  const c = (name: string, row: Record<string, unknown> | null, expected: Expected) =>
    cases.push({
      name,
      row,
      expected,
      empty: expected.cues.length === 0 && expected.mistakes.length === 0 && expected.breathing === null &&
        expected.warmup === null,
    });

  c("no library match: nothing", null, E([], [], null, null));
  c("an empty row: nothing", {}, E([], [], null, null));
  c("a full row: each field as stored, trimmed",
    {
      coaching_cues: ["Brace your core", "Drive through the heels"],
      common_mistakes: ["Knees caving in"],
      breathing_cue: "Inhale down, exhale up",
      warmup_protocol: "2 light sets of 10",
    },
    E(["Brace your core", "Drive through the heels"], ["Knees caving in"], "Inhale down, exhale up", "2 light sets of 10"));
  c("cues: each item split on ';', trimmed, blanks dropped",
    { coaching_cues: ["Brace core; Keep back flat", "  Drive through heels  ", "", ";;", " ; Chest up ;"] },
    E(["Brace core", "Keep back flat", "Drive through heels", "Chest up"], [], null, null));
  c("mistakes: items NOT split on ';', trimmed, blanks dropped",
    { common_mistakes: ["Rounding the back; hips rising first", "   ", " Locking the knees "] },
    E([], ["Rounding the back; hips rising first", "Locking the knees"], null, null));
  c("a list field that is not a list: none",
    { coaching_cues: "Brace core; Keep back flat", common_mistakes: { a: "b" } },
    E([], [], null, null));
  c("list items of other JSON types go through Dart toString",
    { coaching_cues: [5, true, null, ["a", "b"], { k: "v" }, 2.5, -3], common_mistakes: [false, 7] },
    E(["5", "true", "null", "[a, b]", "{k: v}", "2.5", "-3"], ["false", "7"], null, null));
  c("a nested list item with ';' inside is split after printing",
    { coaching_cues: [["Hold; breathe", "Lower"]] },
    E(["[Hold", "breathe, Lower]"], [], null, null));
  c("breathing: a bare number is a column shift, dropped",
    { breathing_cue: "5" }, E([], [], null, null));
  c("breathing: a bare decimal, padded, is dropped",
    { breathing_cue: "  2.5 " }, E([], [], null, null));
  c("breathing: a number with words is kept",
    { breathing_cue: "5 second exhale" }, E([], [], "5 second exhale", null));
  c("breathing: a signed number is not a bare number, kept; a bare-number warm-up is kept (the rule is breathing's)",
    { breathing_cue: "-3", warmup_protocol: "5" }, E([], [], "-3", "5"));
  // B-pass A-F1: every shape the number regex `^\d+(\.\d+)?$` must NOT match, each as a breathing cue.
  c("breathing: a trailing dot is not a bare number, kept", { breathing_cue: "5." }, E([], [], "5.", null));
  c("breathing: a leading dot is not a bare number, kept", { breathing_cue: ".5" }, E([], [], ".5", null));
  c("breathing: two dots are not a bare number, kept", { breathing_cue: "1.2.3" }, E([], [], "1.2.3", null));
  c("breathing: a fullwidth digit is not an ASCII digit, kept",
    { breathing_cue: FULLWIDTH_FIVE }, E([], [], FULLWIDTH_FIVE, null));
  c("breathing: digits around a newline are not one number (no multiline), kept",
    { breathing_cue: "5\n6" }, E([], [], "5\n6", null));
  c("breathing and warm-up are never split on ';'",
    { breathing_cue: "Exhale on the lift; inhale on the way down", warmup_protocol: "Mobility; then 2 light sets" },
    E([], [], "Exhale on the lift; inhale on the way down", "Mobility; then 2 light sets"));
  c("string fields that are not strings, or blank: none",
    { breathing_cue: 5, warmup_protocol: "   " }, E([], [], null, null));
  c("warm-up: an empty string is none; a list is none",
    { breathing_cue: "", warmup_protocol: ["2 sets"] }, E([], [], null, null));
  c("trim is Dart's: NEL, no-break and ideographic spaces are stripped",
    {
      coaching_cues: [`${NEL}Brace${NEL}`, `${NBSP}Chest up${IDEO}`],
      common_mistakes: [NEL],
      breathing_cue: `${NEL}7${NEL}`,
      warmup_protocol: `${IDEO}Walk 5 min${NBSP}`,
    },
    E(["Brace", "Chest up"], [], null, "Walk 5 min"));
  // B-pass A-F3: empty and nested containers through Dart's toString.
  c("list items that are empty or nested containers print as Dart prints them",
    { coaching_cues: [[], {}, [{ a: [1, null] }], { b: true }] },
    E(["[]", "{}", "[{a: [1, null]}]", "{b: true}"], [], null, null));
  c("a warm-up alone is something to show (not empty; B-pass A-F2 mutant)",
    { warmup_protocol: "Walk 5 min" }, E([], [], null, "Walk 5 min"));
  c("a breathing cue alone is something to show (not empty)",
    { breathing_cue: "Exhale up" }, E([], [], "Exhale up", null));
  c("null fields are none (round 2 R2A-F4)",
    { coaching_cues: null, common_mistakes: null, breathing_cue: null, warmup_protocol: null }, E([], [], null, null));
  c("a non-string item among strings is printed and split like the rest (round 2 R2A-F4)",
    { coaching_cues: ["Brace", 3, "Hold; breathe"], common_mistakes: ["Rushing", true] },
    E(["Brace", "3", "Hold", "breathe"], ["Rushing", "true"], null, null));
  c("unknown keys are ignored",
    { name: "Squat", coaching_cues: ["Sit back"], exercise_types: ["compound"] }, E(["Sit back"], [], null, null));

  return { source: "lib/shared/widgets/exercise_plate/exercise_cues.dart exerciseCuesOf", cases };
}

/** JSON with every non-ASCII code unit escaped, so the file holds no invisible characters. */
export function fixtureText(): string {
  const raw = JSON.stringify(buildFixture(), null, 1) + "\n";
  return raw.replace(/[^\x00-\x7f]/g, (ch) => `\\u${ch.charCodeAt(0).toString(16).padStart(4, "0")}`);
}

if (import.meta.main) {
  const out = new URL("./exercise_cues_fixture.json", import.meta.url);
  await Deno.writeTextFile(out, fixtureText());
  console.log(`wrote ${out.pathname}`);
}
