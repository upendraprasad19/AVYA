// AS6e-3a (OI-300): how long the written review of a user without PRO keeps the
// diet plan suggestions open. Plan docs/plans/athlete-state-as6e3-review-opens.md,
// D3 and D4. The rules are pure; [FreeReviewDay] is the one reader and the one
// writer of the day.

import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/day_key.dart';

/// IST days, the day of the review being the first.
const int kReviewOpensDays = 14;

/// The last day of the window; null without a day.
String? reviewWindowEnds(String? writtenOn) {
  final on = writtenOn == null ? null : parseDayKey(writtenOn);
  return on == null
      ? null
      : dayKeyOf(on.add(const Duration(days: kReviewOpensDays - 1)));
}

/// From the day before the review (a phone whose clock is a little behind the
/// server's) to the last day.
bool reviewStillOpens(String? writtenOn, String todayKey) {
  final on = writtenOn == null ? null : parseDayKey(writtenOn);
  final today = parseDayKey(todayKey);
  if (on == null || today == null) return false;
  final days = today.difference(on).inDays;
  return days >= -1 && days < kReviewOpensDays;
}

/// The IST day the one free review was written, as the server says it. In the
/// user's own box, never pushed and with no fallback to the shared box; it goes
/// with the box, and the next answer of the server brings it back.
class FreeReviewDay {
  FreeReviewDay._();

  static const String key = 'free_review_on';

  static String? read() {
    try {
      final raw = HiveService.instance.userBox.get(key);
      return raw is String && parseDayKey(raw) != null ? raw : null;
    } catch (_) {
      return null;
    }
  }

  /// The caller has checked the account in the same synchronous stretch.
  static Future<void> write(String day) async {
    try {
      await HiveService.instance.userBox.put(key, day);
    } catch (_) {
      // Kept for this run of the app; the next answer writes it again.
    }
  }
}
