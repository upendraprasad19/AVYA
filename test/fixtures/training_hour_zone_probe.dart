// The zone probe of AS1c1 (OI-704), run as a plain `dart` child by
// test/contracts/training_hour_zone_probe_test.dart under several TZ values.
// It prints, one item per line:
//   offset=<minutes>      the child's own zone, so a child that ignored TZ is seen
//   zoned=<h,h,..>        the hours of the rows stored as instants
//   nozone=<h,h,..>       the hours of the rows stored with no zone
//   walk=<h,h,..>         recentCompletionHours over all rows, limit 4
// With `--base` the hours come from the body the rule replaced
// (`toLocal().hour`), which follows the child's zone for an instant.
// ignore_for_file: avoid_print
import 'package:icanbefitter/features/train/services/training_hour.dart';

/// Stored as instants: either side of IST midnight, and an afternoon.
const zonedRows = <String>[
  '2026-12-20T14:45:00.000Z', // 20:15 IST
  '2026-12-20T18:29:00.000Z', // 23:59 IST
  '2026-12-20T18:30:00.000Z', // 00:00 IST, the next day
  '2026-12-20T05:40:00+05:30', // 05:40 IST
  '2026-12-19T23:10:00+00:00', // 04:40 IST
];

/// Stored with no zone: the hour is the one written.
const noZoneRows = <String>['2026-12-18T19:10:00', '2026-12-17 06:05:00'];

int? baseHour(String raw) => DateTime.tryParse(raw)?.toLocal().hour;

void main(List<String> args) {
  final base = args.contains('--base');
  int? hourOf(String raw) => base ? baseHour(raw) : istHourOfCompletion(raw);
  print('offset=${DateTime(2026, 12, 1, 12).timeZoneOffset.inMinutes}');
  print('zoned=${zonedRows.map(hourOf).join(',')}');
  print('nozone=${noZoneRows.map(hourOf).join(',')}');
  final rows = <Map<String, Object?>>[
    {'completed_at': zonedRows[0]},
    {'completed_at': 'not a time'},
    {'completed_at': noZoneRows[0]},
    {'completed_at': zonedRows[2]},
    {'completed_at': zonedRows[3]},
    {'completed_at': zonedRows[4]},
  ];
  final walk = base
      ? [for (final r in rows) baseHour(r['completed_at']! as String)]
          .whereType<int>()
          .take(4)
          .toList()
      : recentCompletionHours(rows, limit: 4);
  print('walk=${walk.join(',')}');
}
