// AS6e-3b (OI-300): whether Home says that a Progress Review can be written.
// Plan docs/plans/athlete-state-as6e3b-review-news.md, D1, D2 and D4. The rules
// are pure; [ReviewNewsStore] is the one reader and the one writer.

import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/day_key.dart';

import 'progress_review_answer.dart' show kFreeReviewPeriod;

/// [period] as the server named it; [on] = the IST day Home first said it, or
/// [kReviewNewsRead].
typedef ReviewNews = ({String period, String on});

/// Put away, the review's screen was opened, or the review is written.
const String kReviewNewsRead = 'read';

/// The IST days the notice stands, the first one counted.
const int kReviewNewsDays = 3;

/// Whether [news] speaks of the period the phone holds this user for.
bool reviewNewsCovers(ReviewNews? news,
        {required bool pro, required String todayKey}) =>
    news != null &&
    news.period ==
        (pro ? 'pro_${todayKey.substring(0, 7)}' : kFreeReviewPeriod);

/// Whether the notice stands on [todayKey].
bool reviewNewsShows(ReviewNews? news, String todayKey) {
  final on = news == null ? null : parseDayKey(news.on);
  final today = parseDayKey(todayKey);
  if (on == null || today == null) return false;
  final days = today.difference(on).inDays;
  return days >= 0 && days < kReviewNewsDays;
}

/// One map in the user's own box; never pushed, no fallback to the shared box.
/// The caller has checked the account in the same synchronous stretch.
class ReviewNewsStore {
  ReviewNewsStore._();

  static const String key = 'progress_review_news';

  /// [readable] false: the box threw or holds another shape. The caller then
  /// shows nothing and writes nothing.
  static ({bool readable, ReviewNews? news}) read() {
    try {
      final raw = HiveService.instance.userBox.get(key);
      if (raw == null) return (readable: true, news: null);
      if (raw case {'for': final String period, 'on': final String on}) {
        return (readable: true, news: (period: period, on: on));
      }
    } catch (_) {
      // Falls through: unreadable.
    }
    return (readable: false, news: null);
  }

  static Future<void> write(ReviewNews news) async {
    try {
      await HiveService.instance.userBox
          .put(key, {'for': news.period, 'on': news.on});
    } catch (_) {
      // Told again at a later look: one notice too many.
    }
  }
}
