// AS1b3 (OI-711): the flag the ONE forecast sentence ships dark behind
// (design principle 6: a user-visible change ships switched off, the old path
// kept). Plan docs/plans/athlete-state-as1b3.md, Design 1.

import 'package:flutter/foundation.dart';
import 'package:icanbefitter/core/services/hive_service.dart';

/// `configBox['enable_one_forecast']`, default OFF.
const String kOneForecastFlag = 'enable_one_forecast';

/// Only a stored bool `true` reads ON: an absent key, a stored `false`, any
/// other value, an unopened box and a missing Hive (a pure unit test) all read
/// OFF. While OFF every forecast site (Nutrition, MY TARGETS, the pace sheet,
/// the Reports line, the Journey card, the photo viewer, the Home chart
/// footer) runs the code it ran before this landing and never creates
/// `goalForecastProvider`. (The Captain's Log creates it for its trend, behind
/// its own flag, `enable_captains_log`.)
///
/// The debug-only dev panel is the only writer (its toggle is the one caller
/// of [debugSet] under `lib/`), so a release build cannot turn it on.
/// `configBox` is cleared at sign-out, so the flag falls back to OFF there.
/// The flag gates DISPLAY only: no stored or synced value depends on it. The
/// flip is its own commit and DELETES this file
/// (`docs/ship_dark_pending_review.yaml`, OI-711).
class OneForecastFlag {
  OneForecastFlag._();

  /// Tests only (the `DietStrategyFlags.debugEnabledOverride` precedent): a
  /// widget test with no Hive sets ON or OFF here. Tests assign it only through
  /// `useOneForecast` (`test/helpers/one_forecast_fixture.dart`), which resets
  /// it to null in a tear-down. No file under `lib/` assigns it.
  @visibleForTesting
  static bool? debugOverride;

  /// The write of the flag, beside its read so the two cannot disagree on the
  /// stored value: ON stores the bool `true`, the only value [enabled] reads
  /// as ON; OFF deletes the key.
  static Future<void> debugSet(bool on) async {
    final box = HiveService.instance.configBox;
    if (on) {
      await box.put(kOneForecastFlag, true);
    } else {
      await box.delete(kOneForecastFlag);
    }
  }

  static bool get enabled {
    final forced = debugOverride;
    if (forced != null) return forced;
    try {
      return HiveService.instance.configBox.get(kOneForecastFlag) == true;
    } catch (_) {
      return false; // no Hive, an unopened box: OFF
    }
  }
}

/// The ONE branch for a site whose two arms are expressions. OFF: [legacy]
/// runs and [forecast] is never called (so a `ref.watch` inside it never
/// creates the provider). ON: the reverse.
T oneForecastOr<T>({
  required T Function() legacy,
  required T Function() forecast,
}) =>
    OneForecastFlag.enabled ? forecast() : legacy();
