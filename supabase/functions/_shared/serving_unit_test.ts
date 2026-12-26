// Programme step 6e part 2b (OI-590, docs/plans/food-database-weight-unit.md): the server port of the
// app's customFoodServingUnit, against the ONE fixture the Dart test reads too (CLAUDE.md rule 25), and a
// source pin that nothing else under supabase/functions decides "is this row ml" with its own comparison.
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { servingUnitOf } from "./serving_unit.ts";
import { candidateFromRow } from "./saved_foods.ts";

type Row = { label: string; row: Record<string, unknown>; expected: string };

const fixture = JSON.parse(
  await Deno.readTextFile(new URL("./testdata/serving_unit_fixture.json", import.meta.url)),
) as { rows: Row[] };

Deno.test("fixture is non-trivial and has both outcomes", () => {
  assert(fixture.rows.length >= 10);
  assert(fixture.rows.some((r) => r.expected === "ml"));
  assert(fixture.rows.some((r) => r.expected === "g"));
  assert(Object.keys(fixture.rows.find((r) => r.label === "absent key")!.row).length === 0);
});

Deno.test("servingUnitOf: every fixture row", () => {
  for (const r of fixture.rows) assertEquals(servingUnitOf(r.row), r.expected, r.label);
});

// Runtime guard of a CONSUMER (B-pass seat B P2-1): a grep cannot see an aliased or lower-cased spelling in
// saved_foods.ts, so every fixture row also runs through candidateFromRow and must give the same unit.
Deno.test("candidateFromRow: every fixture row gives the fixture's unit (the saved-food reader uses the one rule)", () => {
  for (const r of fixture.rows) {
    const c = candidateFromRow({
      id: "s1",
      name: "Probe drink",
      calories_per_100g: 50,
      standard_serving_g: 250,
      ...r.row,
    } as never);
    assert(c !== null, `${r.label}: the probe row is a valid candidate`);
    assertEquals(c.unit, r.expected, r.label);
  }
});

Deno.test("servingUnitOf: a missing row is grams", () => {
  assertEquals(servingUnitOf(null), "g");
  assertEquals(servingUnitOf(undefined), "g");
});

// ---- source pin: one comparison of weight_unit against "ml" in the server tree ----
// dot or bracket spelling, either side of the operator. A comparison through a variable is out of reach of a
// grep: the fixture rows above are what run the rule.
const MI_COMPARE =
  /weight_unit["']?\s*\]?\s*!?\)?(\s+as\s+[\w|\s]+?\)?)?\s*(===?|!==?)\s*["']ml["']|["']ml["']\s*(===?|!==?)\s*[\w.?\["']*weight_unit/;
function stripComments(src: string): string {
  return src.replace(/\/\*[\s\S]*?\*\//g, "").replace(/(^|[^:"'`\\])\/\/.*$/gm, "$1");
}

async function* walk(dir: string): AsyncGenerator<string> {
  for await (const e of Deno.readDir(dir)) {
    const p = `${dir}/${e.name}`;
    if (e.isDirectory) {
      if (e.name === "node_modules" || e.name === "testdata") continue;
      yield* walk(p);
    } else if (e.isFile && p.endsWith(".ts")) yield p;
  }
}

Deno.test("no server file other than serving_unit.ts compares weight_unit with 'ml'", async () => {
  const root = new URL("../", import.meta.url).pathname.replace(/\/$/, "");
  const re = MI_COMPARE;
  const hits: string[] = [];
  for await (const p of walk(root)) {
    if (/(_test|\.test)\.ts$/.test(p) || p.includes("/__tests__/")) continue;
    if (p.endsWith("/_shared/serving_unit.ts")) continue;
    if (re.test(stripComments(await Deno.readTextFile(p)))) hits.push(p.slice(root.length));
  }
  assertEquals(hits, [], "decide the unit with servingUnitOf (rule 25: one rule with the app)");
});

Deno.test("the source pin sees a comparison (mutant shape): dot, bracket and reversed spellings", () => {
  const re = MI_COMPARE;
  assert(re.test(`return row.weight_unit === "ml";`));
  assert(re.test(`if (x.weight_unit!=='ml') {}`));
  assert(re.test(`return row["weight_unit"] === "ml";`));
  assert(re.test(`return row['weight_unit']!=="ml";`));
  assert(re.test(`return "ml" === row.weight_unit;`));
  assert(re.test(`return 'ml' !== row["weight_unit"];`));
  assert(!re.test(stripComments(`// weight_unit === "ml"\nconst a = 1;`)));
  assert(re.test(`return (row.weight_unit as string) === "ml";`));
  assert(re.test(`return row.weight_unit! === "ml";`));
  assert(!re.test(`const unit = servingUnitOf(row); return unit === "ml";`));
});

Deno.test("the three server readers import the one rule", async () => {
  const root = new URL("../", import.meta.url);
  for (const f of ["_shared/saved_foods.ts", "_shared/tools/nutrition/suggestMeal.ts", "promote-community-item/index.ts"]) {
    const src = await Deno.readTextFile(new URL(f, root));
    assert(/import\s*\{[^}]*\bservingUnitOf\b[^}]*\}\s*from\s*"[./]+(\/_shared)?\/?serving_unit\.ts"/.test(src) || /from\s*"[^"]*serving_unit\.ts"/.test(src), f);
    assert(/\bservingUnitOf\(/.test(stripComments(src)), `${f} calls it`);
  }
});
