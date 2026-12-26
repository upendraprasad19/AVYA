// OI-591 (root CLAUDE.md rule 25): the named water sizes the coach may assume are the APP's.
//
// The app's quick-add buttons (lib/core/constants/water_sizes.dart `kWaterQuickSizes`: Home water
// sheet, Nutrition hydration card) offer four named sizes. This table is their port, pinned by
// _shared/testdata/water_sizes_fixture.json, which water_sizes_test.ts reads against this table and
// test/contracts/water_sizes_parity_test.dart reads against the app's. Before OI-591 the coach's tag
// instructions typed their own list ("1 bottle=750ml") while the app's BOTTLE button logs 500 ml.
//
// `word` is how the size is named to the model: the button's label in lower case, except LARGE,
// which is named "large bottle" (the app's button sits beside BOTTLE and shows a large bottle).

export interface WaterQuickSize {
  key: string;
  word: string;
  ml: number;
}

export const WATER_QUICK_SIZES: ReadonlyArray<WaterQuickSize> = [
  { key: "small_glass", word: "small glass", ml: 150 },
  { key: "glass", word: "glass", ml: 250 },
  { key: "bottle", word: "bottle", ml: 500 },
  { key: "large", word: "large bottle", ml: 750 },
];

/**
 * The prompt line. The four named sizes come from the table; "cup" is the model's other word for a
 * glass (the same 250 ml) and "litre" is a unit, neither a button of the app.
 */
export function waterSizesLine(): string {
  const glass = WATER_QUICK_SIZES.find((s) => s.key === "glass")!;
  const named = WATER_QUICK_SIZES.map((s) => `1 ${s.word}=${s.ml}ml`).join(", ");
  return `Water: ${named}, 1 cup=${glass.ml}ml, 1 litre=1000ml.`;
}
