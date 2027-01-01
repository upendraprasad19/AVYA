/// The named water sizes the app's quick-add buttons offer (OI-591, root
/// CLAUDE.md rule 25: coach and app use one rule).
///
/// One table for every surface that names a size:
///   - Home water sheet (`water_quick_sheet.dart`): all four buttons.
///   - Nutrition hydration card (`hydration_card.dart`): the `glass` and
///     `bottle` amounts.
///   - `WaterIntakeNotifier.increment` / `decrement`: one `glass`.
///   - The coach: `supabase/functions/_shared/water_sizes.ts`
///     (`WATER_QUICK_SIZES`) is the port its prompt line is built from.
///
/// `supabase/functions/_shared/testdata/water_sizes_fixture.json` holds the
/// keys and ml; `test/contracts/water_sizes_parity_test.dart` reads it against
/// this table and `_shared/water_sizes_test.ts` against the port. Before
/// OI-591 the coach's prompt said "1 bottle=750ml" while the BOTTLE button
/// here logs 500 ml.
library;

class WaterQuickSize {
  const WaterQuickSize(this.key, this.label, this.ml);

  /// Stable id shared with the server port and the fixture.
  final String key;

  /// The name the button shows.
  final String label;

  final int ml;
}

const List<WaterQuickSize> kWaterQuickSizes = [
  WaterQuickSize('small_glass', 'SMALL GLASS', 150),
  WaterQuickSize('glass', 'GLASS', 250),
  WaterQuickSize('bottle', 'BOTTLE', 500),
  WaterQuickSize('large', 'LARGE', 750),
];

/// The table entry for [key]. Throws on an unknown key: the keys are
/// compile-time literals at every call site.
WaterQuickSize waterQuickSize(String key) =>
    kWaterQuickSizes.firstWhere((s) => s.key == key);
