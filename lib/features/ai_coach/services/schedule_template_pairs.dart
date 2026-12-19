import '../../../core/utils/ist_date.dart';

// The one reader of a `scheduleTemplate` intent payload (Landing 2b, diagnose
// `9d4e1b`). Pure, and kept apart from the planner: the planner reads Hive
// schedule rows, this reads the coach's payload.

/// One (date, template) entry of a `schedule_template` intent.
typedef ScheduleTemplatePair = ({String date, String templateId});

final RegExp _isoDay = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// Reads the (date, template) pairs out of a `schedule_template` payload.
///
/// Two shapes: `assignments: [{template_id, date}]` (each date names its own
/// template), and the older `{template_id, dates}` (an older server, a
/// replayed intent), which is that ONE template on each date.
///
/// An entry is left out, and counted in `dropped`, when its date is not a real
/// `YYYY-MM-DD` day, when its template id is not a non-empty string, or when
/// its date was already named by an earlier entry (the FIRST pair of a date
/// wins: two writes to one date would report two days and leave one). Pure.
({List<ScheduleTemplatePair> pairs, int dropped}) scheduleTemplatePairsOf(
    Map<dynamic, dynamic> payload) {
  final raw = <({Object? id, Object? date})>[];
  final listed = payload['assignments'];
  if (listed is List) {
    for (final e in listed) {
      raw.add(e is Map
          ? (id: e['template_id'], date: e['date'])
          : (id: null, date: null));
    }
  } else {
    final id = payload['template_id'];
    final dates = payload['dates'];
    if (dates is List) {
      for (final d in dates) {
        raw.add((id: id, date: d));
      }
    }
  }

  final pairs = <ScheduleTemplatePair>[];
  final seenDates = <String>{};
  var dropped = 0;
  for (final e in raw) {
    final id = e.id;
    final date = e.date;
    if (id is! String ||
        id.trim().isEmpty ||
        date is! String ||
        !_isoDay.hasMatch(date) ||
        utcDateOfIstDateStr(date) == null ||
        !seenDates.add(date)) {
      dropped++;
      continue;
    }
    pairs.add((date: date, templateId: id));
  }
  return (pairs: pairs, dropped: dropped);
}
