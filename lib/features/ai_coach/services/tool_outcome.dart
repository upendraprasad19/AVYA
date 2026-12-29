/// What a coach action really did (Landing 2a, diagnoses `7c2e91` / `b3d5f8`).
///
/// A coach action that applies a list of changes (reschedule week, hotel
/// workout, regenerate plan, switch goal, schedule template, modify for
/// injury) reports every change it offered and did not make under the result
/// key `not_applied`. This file is the ONE reader of that key and the ONE
/// place that turns it into words; the dispatcher writes it
/// (`ToolDispatcher._gap`), the confirm sheet, the applied pill and the intent
/// read it through the functions below. Pure: no clock, no locale, no Hive.
library;

import 'package:icanbefitter/core/utils/ist_date.dart' show utcDateOfIstDateStr;

/// Why an offered change was not made. A closed set: the dispatcher writes
/// only these, and an unknown code still reads as a sentence ([reasonText]).
abstract final class NotAppliedReason {
  /// The day (for a move: the destination) was completed between preview
  /// and APPLY.
  static const completed = 'completed';

  /// Move: the destination is a `moved` / `dropped` row. Injury: the day's
  /// workout was moved away after the preview.
  static const rescheduledElsewhere = 'rescheduled_elsewhere';

  /// Template: a sick day keeps its rest until "I'm better" (first month 3b).
  static const sickDay = 'sick_day';

  /// Move or drop: the source row is gone.
  static const sourceMissing = 'source_missing';

  /// Move: the new day was written, the old day could not be stamped `moved`.
  static const sourceNotCleared = 'source_not_cleared';

  /// The write service returned a failure.
  static const writeFailed = 'write_failed';

  /// The template was deleted.
  static const templateMissing = 'template_missing';

  /// The date did not parse.
  static const invalidDate = 'invalid_date';

  /// The day is before IST today (a template is scheduled today or later).
  static const past = 'past';

  /// Injury: the exercise swap was refused for any other reason.
  static const swapFailed = 'swap_failed';

  /// Anything thrown.
  static const error = 'error';
}

/// One offered change that was not made. [date] is the IST day
/// (`YYYY-MM-DD`) the preview showed the change on: the day itself, or for a
/// reschedule the workout's ORIGINAL day, with [to] the day it was going to.
class ToolNotApplied {
  const ToolNotApplied({required this.date, required this.reason, this.to});

  final String date;
  final String reason;
  final String? to;

  Map<String, dynamic> toMap() =>
      <String, dynamic>{'date': date, 'reason': reason, 'to': ?to};

  /// Null for anything that is not a `{date, reason}` map (never throws: a
  /// malformed entry must not turn an applied action into a crash).
  static ToolNotApplied? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final date = raw['date'];
    final reason = raw['reason'];
    if (date is! String || date.isEmpty) return null;
    if (reason is! String || reason.isEmpty) return null;
    final to = raw['to'];
    return ToolNotApplied(
      date: date,
      reason: reason,
      to: to is String && to.isNotEmpty ? to : null,
    );
  }
}

/// The counted outcome of a SUCCESSFUL coach action.
class ToolOutcome {
  const ToolOutcome({required this.applied, required this.notApplied});

  /// Changes made (the length of the tool's done list).
  final int applied;

  /// Changes offered and not made.
  final List<ToolNotApplied> notApplied;

  bool get hasGaps => notApplied.isNotEmpty;

  /// Every change the preview offered. The dispatcher puts a change in
  /// exactly one of the two lists, so this never counts one twice.
  int get offered => applied + notApplied.length;
}

/// The result key that holds each tool's done list.
const Map<String, String> kToolDoneListKey = <String, String>{
  'reschedule_week': 'moves',
  'generate_hotel_workout': 'schedules',
  'regenerate_plan_block': 'schedules',
  'switch_goal': 'schedules',
  'schedule_template': 'scheduled',
  'modify_workout_for_injury': 'swaps',
};

/// The success-data key the dispatcher sets (`ToolDispatcher._settle`, OI-538
/// Landing 3c) when a list action changed NOTHING: no day written, no other
/// state changed, nothing left out. Absent on every other result, so those
/// keep today's exact data.
const String kNothingChangedKey = 'nothing_changed';

/// The card's executed line, and what the coach is told, for such a result.
const String kNothingChangedText = 'No changes were made';

/// True when [data] carries the dispatcher's [kNothingChangedKey] flag.
bool isNothingChanged(Object? data) =>
    data is Map && data[kNothingChangedKey] == true;

/// Reads [data] (a `ToolExecutionResult.data`) of a successful [type] action.
/// A tool with no done list, or data that is not a map, has no gaps.
ToolOutcome toolOutcomeOf(String type, Object? data) {
  if (data is! Map) return const ToolOutcome(applied: 0, notApplied: []);
  final doneKey = kToolDoneListKey[type];
  final done = doneKey == null ? null : data[doneKey];
  final raw = data['not_applied'];
  final gaps = <ToolNotApplied>[];
  if (raw is List) {
    for (final entry in raw) {
      final parsed = ToolNotApplied.tryParse(entry);
      if (parsed != null) gaps.add(parsed);
    }
  }
  return ToolOutcome(
    applied: done is List ? done.length : 0,
    notApplied: gaps,
  );
}

/// The user's words for a reason code.
String reasonText(String code) {
  switch (code) {
    case NotAppliedReason.completed:
      return 'already completed';
    case NotAppliedReason.rescheduledElsewhere:
      return 'that day was changed by an earlier reschedule';
    case NotAppliedReason.sickDay:
      return 'a sick day';
    case NotAppliedReason.sourceMissing:
      return 'no workout found on that day';
    case NotAppliedReason.sourceNotCleared:
      return 'copied, but it still shows on the old day too';
    case NotAppliedReason.writeFailed:
      return 'could not be saved';
    case NotAppliedReason.templateMissing:
      return 'the template no longer exists';
    case NotAppliedReason.past:
      return 'that day has passed';
    default:
      return 'could not be changed';
  }
}

const List<String> _weekdays = <String>[
  'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun', //
];
const List<String> _months = <String>[
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// `2026-12-01` -> `Tue 1 Dec`. Built from the three numbers alone, so it is
/// the same on every device. A string that is not a real date is returned
/// unchanged (the user still sees which entry it was).
String dayLabel(String istDate) {
  // The one IST-day parser (null for anything that is not a real day).
  final day = utcDateOfIstDateStr(istDate);
  if (day == null) return istDate;
  return '${_weekdays[day.weekday - 1]} ${day.day} ${_months[day.month - 1]}';
}

/// `Tue 1 Dec (already completed)`, or for a move
/// `Tue 1 Dec to Thu 3 Dec (could not be saved)`.
String notAppliedText(ToolNotApplied entry) {
  final to = entry.to;
  final where = to == null
      ? dayLabel(entry.date)
      : '${dayLabel(entry.date)} to ${dayLabel(to)}';
  return '$where (${reasonText(entry.reason)})';
}

/// How many entries [notAppliedList] spells out before `+N more`.
const int kOutcomeNoteMaxEntries = 3;

/// The entries of [gaps] as one line, at most [kOutcomeNoteMaxEntries] of
/// them. Empty for an empty list.
String notAppliedList(List<ToolNotApplied> gaps) {
  if (gaps.isEmpty) return '';
  final shown = gaps.take(kOutcomeNoteMaxEntries).map(notAppliedText).join(', ');
  final rest = gaps.length - kOutcomeNoteMaxEntries;
  return rest > 0 ? '$shown, +$rest more' : shown;
}

/// What was left out, or null when nothing was.
String? toolOutcomeNote(ToolOutcome outcome) =>
    outcome.hasGaps ? notAppliedList(outcome.notApplied) : null;

/// A failure's sentence: `Could not move any workouts. Tue 1 Dec to Wed 2 Dec
/// (already completed)`.
String failureText(String lead, List<ToolNotApplied> gaps) =>
    gaps.isEmpty ? '$lead.' : '$lead. ${notAppliedList(gaps)}';

/// The executed line of a success with gaps. [base] is the tool's ordinary
/// executed text (`Plan regenerated`). With nothing applied (a success only
/// because something else changed) the line must not read as applied.
String partialLine(String type, String base, ToolOutcome outcome) {
  if (outcome.applied > 0) {
    final n = outcome.notApplied.length;
    return '$base in part · $n of ${outcome.offered} '
        '${outcome.offered == 1 ? 'change' : 'changes'} had a problem';
  }
  switch (type) {
    case 'regenerate_plan_block':
      return 'Old plan days cleared, no new days saved';
    case 'switch_goal':
      return 'Goal switched, plan not rebuilt';
    case 'reschedule_week':
      return 'Week not fully reshuffled';
    default:
      return '$base in part';
  }
}

/// The applied pill's label for a success with gaps.
String partialPillLabel(ToolOutcome outcome) =>
    outcome.applied > 0 ? 'Applied in part' : 'Changed, not finished';
