/// The app's weight text for an input box: at most 2 decimals, a clean `.0`
/// dropped (62.25 -> `62.25`, 28.0 -> `28`, 27.900000000000002 -> `27.9`).
///
/// Obs 4, internal-testing batch 2026-09-15: `lastWeight * effectiveLoadFactor`
/// is a float multiplication that rarely lands on an exact value, so the old
/// `w == w.roundToDouble() ? ... : w.toString()` fallback printed float noise
/// into the weight input. Round to 2dp first (the precision every other weight
/// display in this app uses), then still strip a clean trailing `.0`.
///
/// Moved from the Train exercise card (number-field 3c-0) so the coach's Log
/// workout sheet uses the same text without importing a Train screen.
library;

String formatWeightDisplayValue(double w) {
  final rounded = double.parse(w.toStringAsFixed(2));
  return rounded == rounded.roundToDouble()
      ? rounded.toInt().toString()
      : rounded.toString();
}
