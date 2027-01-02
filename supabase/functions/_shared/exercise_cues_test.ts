// OI-538 Landing 4e-iii: the server port of the app's cue parser over the shared fixture (the Dart side runs the app's
// own `exerciseCuesOf` over the same file: test/contracts/server_exercise_cues_parity_test.dart).
import { assert, assertEquals } from "https://deno.land/std@0.208.0/assert/mod.ts";
import { dartTrim, exerciseCuesOf, isEmptyCues } from "./exercise_cues.ts";
import { fixtureText } from "./testdata/capture_exercise_cues_fixture.ts";

const fixtureRaw = await Deno.readTextFile(new URL("./testdata/exercise_cues_fixture.json", import.meta.url));
const fixture = JSON.parse(fixtureRaw) as {
  cases: {
    name: string;
    row: Record<string, unknown> | null;
    expected: { cues: string[]; mistakes: string[]; breathing: string | null; warmup: string | null };
    empty: boolean;
  }[];
};

Deno.test("the committed fixture is exactly what capture_exercise_cues_fixture.ts writes", () => {
  assertEquals(fixtureRaw, fixtureText());
});

Deno.test("the fixture is ASCII only (invisible characters are escapes)", () => {
  assert(/^[\x00-\x7f]*$/.test(fixtureRaw));
});

Deno.test("the fixture holds every branch", () => {
  const cs = fixture.cases;
  assert(cs.length >= 15);
  assert(cs.some((c) => c.row === null));
  assert(cs.some((c) => c.expected.cues.length > 1));
  assert(cs.some((c) => c.expected.mistakes.some((m) => m.includes(";"))));
  assert(cs.some((c) => c.expected.breathing !== null));
  assert(cs.some((c) => c.expected.warmup !== null));
  assert(cs.some((c) => typeof c.row?.breathing_cue === "string" && c.expected.breathing === null));
  assert(cs.some((c) => c.empty) && cs.some((c) => !c.empty));
});

for (const c of fixture.cases) {
  Deno.test(`exerciseCuesOf: ${c.name}`, () => {
    assertEquals(exerciseCuesOf(c.row), c.expected);
    assertEquals(isEmptyCues(exerciseCuesOf(c.row)), c.empty);
  });
}

Deno.test("dartTrim strips NEL (JS trim keeps it) and keeps inner whitespace", () => {
  const nel = String.fromCharCode(0x85);
  assertEquals(dartTrim(`${nel} a b ${nel}`), "a b");
  assertEquals(dartTrim(nel), "");
  assertEquals(dartTrim(""), "");
});

Deno.test("exerciseCuesOf is total: undefined is no match", () => {
  assertEquals(exerciseCuesOf(undefined), { cues: [], mistakes: [], breathing: null, warmup: null });
});
