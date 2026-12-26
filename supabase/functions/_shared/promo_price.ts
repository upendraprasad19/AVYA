/**
 * The ONE server rule for a promo code's discounted charge, in paise (OI-608, rule 25).
 *
 * The port of the app's `lib/core/utils/promo_price.dart` `discountedPaise`, which the paywall uses to show
 * the charge. Readers: create-razorpay-order (the order amount), verify-payment and razorpay-webhook (the
 * amounts a promo payment may carry). Pinned by `_shared/testdata/promo_price_fixture.json`, read by
 * `_shared/promo_price_test.ts` and `test/contracts/promo_price_parity_test.dart`.
 *
 * The expression is the one the seven server copies used, unchanged: the discount comes from
 * `promo_codes.discount_pct` (1..90 by its CHECK, migration 160) and every base is a positive whole number
 * of paise, so no input reaches a negative half where JS and Dart rounding would differ.
 */
export function discountedPaise(basePaise: number, pct: number): number {
  return Math.round(basePaise * (100 - pct) / 100);
}
