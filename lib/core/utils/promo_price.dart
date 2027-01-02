/// The app's rule for a promo code's discounted charge, in paise (OI-608, rule 25).
///
/// The paywall shows this figure; the server charges and accepts the same one through its port
/// `supabase/functions/_shared/promo_price.ts` `discountedPaise`. Both read
/// `supabase/functions/_shared/testdata/promo_price_fixture.json` in their tests
/// (`test/contracts/promo_price_parity_test.dart`, `_shared/promo_price_test.ts`).
///
/// The discount is 1..90 by the database CHECK (migration 160) and the base is positive, so the
/// result is never a negative half, where Dart's `round()` and JS `Math.round` would differ.
int discountedPaise(int basePaise, int pct) =>
    (basePaise * (100 - pct) / 100).round();
