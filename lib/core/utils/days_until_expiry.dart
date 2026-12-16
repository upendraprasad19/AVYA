// OI-597 (rule 25, coach and app use one rule): the app's "days left on PRO"
// rule and its words, shared by the Home expiry banner and, through the port
// `supabase/functions/_shared/days_until_expiry.ts`, by the expiry-reminder
// push. Both sides read `supabase/functions/_shared/testdata/
// days_until_expiry_fixture.json`.

/// Whole days from [now] until [expiry], truncated (Dart `Duration.inDays`),
/// never negative: 2.5 days left is 2, 23 hours left is 0, a past expiry is 0.
int daysUntilExpiryAt(DateTime expiry, DateTime now) {
  final diff = expiry.difference(now).inDays;
  return diff < 0 ? 0 : diff;
}

/// The words for [days] left: `in 0 days`, `in 1 day`, `in 2 days`.
String expiryDaysText(int days) => 'in $days ${days == 1 ? 'day' : 'days'}';
