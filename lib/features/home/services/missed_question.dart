// Which missed workout Home asks about and when (first month 3a, plan
// docs/plans/2026-12-29-first-month-3a-missed-card.md). Pure: IST dates as
// `YYYY-MM-DD`, IST minutes of the day.

import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/services/missed_question_store.dart'
    show MissedQuestionRecord;
import 'package:icanbefitter/core/utils/clock_text.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';

/// 8 PM: from here a morning person's workout of today counts as missed.
const int kMissedEveningFrom = 20 * 60;

/// The IST minute of the day of an instant.
int istMinuteOf(DateTime at) {
  final ist = istDateOf(at);
  return ist.hour * 60 + ist.minute;
}

/// Trains before noon.
bool? isMorningPerson({required int? usualMinute, required String? partOfDay}) =>
    usualMinute != null
        ? usualMinute < 12 * 60
        : partOfDay == null
            ? null
            : partOfDay == 'morning';

/// [isMorningPerson] of [profile]'s usual time, else of what the person said.
bool? morningPersonOf(Map<String, dynamic> profile,
    MissedQuestionRecord? record, String? partOfDay) {
  final usual = clockOf(profile['preferred_workout_time']);
  return isMorningPerson(
      usualMinute: usual == null ? null : minuteOfClock(usual),
      partOfDay: record?.partOfDay ?? partOfDay);
}

/// The first name, empty when there is none.
String firstNameOf(Map<String, dynamic> profile) {
  final full = profile['full_name'];
  final first = full is String ? full.trim().split(' ').first : '';
  return first == 'User' ? '' : first;
}

/// The day the question is about, null when there is none to ask. `evening`:
/// asked on the missed day itself, else on the day after. [asked] is the day
/// that already took this week. Never a Sunday: the next slot would be in
/// another week, where nothing may move.
({String day, bool evening})? missedQuestionDay({
  required String today,
  required int minute,
  required bool? morningPerson,
  required String? asked,
  required bool Function(String date) missed,
}) {
  final yesterday = DaySwapRules.addDays(today, -1);
  bool mayAsk(String day) => asked == null || asked == day;
  if (DaySwapRules.mondayOf(yesterday) == DaySwapRules.mondayOf(today) &&
      mayAsk(yesterday) &&
      missed(yesterday)) {
    return (day: yesterday, evening: false);
  }
  // Once asked it stands, also when the person then changes the usual time.
  if ((asked == today ||
          (morningPerson == true && minute >= kMissedEveningFrom)) &&
      DaySwapRules.utcDate(today).weekday != DateTime.sunday &&
      mayAsk(today) &&
      missed(today)) {
    return (day: today, evening: true);
  }
  return null;
}
