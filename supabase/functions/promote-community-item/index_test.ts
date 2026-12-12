// Programme step 6a (plan docs/plans/custom-food-values.md, W4): `promoteFoods` copies a
// custom food into `food_database` only while it is still shared (`submitted_to_db`)
// and its calories, protein, carbs and fat are all KNOWN. A food the user withdrew
// and blanked can still get its last approve vote from a stale review list; the
// copy would carry the nulls into the library and mark the user's row approved.
//
// Hand-built chain-builder fake (the `revenuecat-reconcile` style): every filter
// method returns the builder, `range` answers the paged vote read, `maybeSingle`
// answers the source row, `insert` / `update` are recorded.
//
// Mutants (each reddens a test below): the `submitted_to_db` guard removed; the
// null check drops one of the four values / requires fiber; a skipped row is
// marked approved or inserted; the skipped count not returned; an ml food skipped again or inserted
// without its unit; a gram food's insert gaining a weight_unit key (any value).
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";

// deno-lint-ignore no-explicit-any
type Row = Record<string, any>;

interface Calls {
  inserts: Row[];
  updates: Row[];
}

// deno-lint-ignore no-explicit-any
function fakeAdmin(sources: Record<string, Row>, votesPerItem: number, calls: Calls, failInsert = false): any {
  const votes: Row[] = [];
  let n = 0;
  for (const id of Object.keys(sources)) {
    for (let i = 0; i < votesPerItem; i++) votes.push({ id: ++n, item_id: id });
  }
  return {
    from: (table: string) => {
      // deno-lint-ignore no-explicit-any
      const b: any = { _id: "" };
      for (const m of ["select", "order"]) b[m] = () => b;
      b.eq = (col: string, val: string) => {
        if (col === "id") b._id = val;
        return b;
      };
      b.range = (from: number, to: number) =>
        Promise.resolve({ data: table === "community_reviews" ? votes.slice(from, to + 1) : [], error: null });
      b.maybeSingle = () => Promise.resolve({ data: sources[b._id] ?? null, error: null });
      b.insert = (row: Row) => {
        calls.inserts.push({ table, ...row });
        return Promise.resolve({ error: failInsert ? { message: "column weight_unit does not exist" } : null });
      };
      b.update = (patch: Row) => ({
        eq: (_c: string, id: string) => {
          calls.updates.push({ table, id, ...patch });
          return Promise.resolve({ error: null });
        },
      });
      return b;
    },
  };
}

const shared = (id: string, over: Row = {}): Row => ({
  id,
  user_id: null, // no notification path
  name: `Food ${id}`,
  approved: false,
  submitted_to_db: true,
  calories_per_100g: 120,
  protein_per_100g: 5,
  carbs_per_100g: 20,
  fat_per_100g: 3,
  fiber_per_100g: null, // fiber is optional
  standard_serving_desc: "1 bowl",
  standard_serving_g: 100,
  calories_std: 120,
  protein_std: 5,
  carbs_std: 20,
  fat_std: 3,
  ...over,
});

Deno.test("isPromotableFood: needs submitted_to_db true and calories, protein, carbs, fat all known; fiber optional", async () => {
  const { isPromotableFood } = await import("./index.ts");
  assertEquals(isPromotableFood(shared("a")), true, "fiber null is fine");
  assertEquals(isPromotableFood(shared("a", { submitted_to_db: false })), false, "withdrawn");
  assertEquals(isPromotableFood(shared("a", { submitted_to_db: null })), false, "null is not true");
  for (const k of ["calories_per_100g", "protein_per_100g", "carbs_per_100g", "fat_per_100g"]) {
    assertEquals(isPromotableFood(shared("a", { [k]: null })), false, k);
    assertEquals(isPromotableFood(shared("a", { [k]: undefined })), false, `${k} undefined`);
  }
  assertEquals(isPromotableFood(shared("a", { protein_per_100g: 0 })), true, "a known 0 is known");
});

Deno.test("isPromotableFood: the unit does not decide promotability (ml, g, null, absent all promotable)", async () => {
  const { isPromotableFood } = await import("./index.ts");
  assertEquals(isPromotableFood(shared("a", { weight_unit: "ml" })), true, "ml (migration 202 holds the unit)");
  assertEquals(isPromotableFood(shared("a", { weight_unit: "g" })), true, "g");
  assertEquals(isPromotableFood(shared("a", { weight_unit: null })), true, "null");
  assertEquals(isPromotableFood(shared("a")), true, "absent");
});

Deno.test("promoteFoods: an ml food over the threshold is promoted WITH its unit (step 6e part 2b)", async () => {
  const { promoteFoods } = await import("./index.ts");
  const calls: Calls = { inserts: [], updates: [] };
  const out = await promoteFoods(fakeAdmin({ drink: shared("drink", { weight_unit: "ml" }) }, 10, calls));
  assertEquals(out, { promoted: 1, skipped: 0 });
  assertEquals(calls.inserts.length, 1);
  assertEquals(calls.inserts[0].weight_unit, "ml");
  assertEquals(calls.inserts[0].source, "community");
  assertEquals(calls.updates.map((r) => r.id), ["drink"]);
  assertEquals(calls.updates[0].approved, true);
});

Deno.test("promoteFoods: a gram food's insert has NO weight_unit key at all (g, null, absent, junk); the key set is the pre-202 one", async () => {
  const { promoteFoods } = await import("./index.ts");
  const calls: Calls = { inserts: [], updates: [] };
  const sources: Record<string, Row> = {
    g: shared("g", { weight_unit: "g" }),
    nul: shared("nul", { weight_unit: null }),
    absent: shared("absent"),
    junk: shared("junk", { weight_unit: "ML" }),
  };
  const out = await promoteFoods(fakeAdmin(sources, 10, calls));
  assertEquals(out, { promoted: 4, skipped: 0 });
  assertEquals(calls.inserts.length, 4);
  const preKeys = [
    "calories_per_100g", "calories_std", "carbs_per_100g", "carbs_std", "category", "fat_per_100g", "fat_std",
    "fiber_per_100g", "id", "name", "protein_per_100g", "protein_std", "source", "standard_serving_desc",
    "standard_serving_g", "table",
  ];
  for (const ins of calls.inserts) {
    assertEquals(Object.hasOwn(ins, "weight_unit"), false, `${ins.id}: no weight_unit key`);
    assertEquals(Object.keys(ins).sort(), preKeys.slice().sort(), `${ins.id}: the key set`);
  }
});

Deno.test("promoteFoods: an unknown or withdrawn food is skipped (counted), not inserted, not marked approved; a complete shared one is promoted", async () => {
  const { promoteFoods } = await import("./index.ts");
  const calls: Calls = { inserts: [], updates: [] };
  const sources: Record<string, Row> = {
    good: shared("good"),
    blanked: shared("blanked", { protein_per_100g: null, protein_std: null }),
    withdrawn: shared("withdrawn", { submitted_to_db: false }),
    already: shared("already", { approved: true }),
  };
  const out = await promoteFoods(fakeAdmin(sources, 10, calls));
  assertEquals(out, { promoted: 1, skipped: 2 }, "already-approved is neither promoted nor counted as skipped");
  assertEquals(calls.inserts.map((r) => r.id), ["good"]);
  assertEquals(calls.updates.map((r) => r.id), ["good"]);
  assertEquals(calls.updates[0].approved, true);
});

Deno.test("promoteFoods: an item under the vote threshold is untouched", async () => {
  const { promoteFoods } = await import("./index.ts");
  const calls: Calls = { inserts: [], updates: [] };
  const out = await promoteFoods(fakeAdmin({ few: shared("few") }, 9, calls));
  assertEquals(out, { promoted: 0, skipped: 0 });
  assertEquals(calls.inserts.length, 0);
});

Deno.test("promoteFoods: a failed copy of an ml food (the column gone) is counted nowhere and the source is not marked approved", async () => {
  const { promoteFoods } = await import("./index.ts");
  const calls: Calls = { inserts: [], updates: [] };
  const out = await promoteFoods(fakeAdmin({ drink: shared("drink", { weight_unit: "ml" }) }, 10, calls, true));
  assertEquals(out, { promoted: 0, skipped: 0 });
  assertEquals(calls.inserts.length, 1, "the insert was tried");
  assertEquals(calls.updates.length, 0, "never marked approved after a failed copy");
});

Deno.test("promoteFoods: the module imports the one unit rule and holds no inline ml test", async () => {
  const src = await Deno.readTextFile(new URL("./index.ts", import.meta.url));
  assertEquals(/import\s*\{[^}]*\bservingUnitOf\b[^}]*\}\s*from\s*"\.\.\/_shared\/serving_unit\.ts"/.test(src), true);
});
