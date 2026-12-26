import '../services/restore_health.dart';
import '../utils/ist_date.dart';

/// The words of the "your data is not fully refreshed" banner on Home
/// (plan `docs/plans/restore-honest-result.md` 2.5).
abstract final class RestoreCopy {
  static const String retry = 'Retry';

  /// Null when there is nothing to say.
  static String? line(RestoreStatus status, {required DateTime now}) {
    final issue = status.issue;
    if (issue == null) return null;
    if (status.retrying) return 'Refreshing your data…';
    switch (status.note) {
      case RestoreRetryNote.unreachable:
        return "Still can't reach the server. Try again in a minute.";
      case RestoreRetryNote.tooSoon:
        return 'That was just tried. Give it a minute, then try again.';
      case RestoreRetryNote.running:
        return 'A refresh is already running.';
      case RestoreRetryNote.inWorkout:
        return 'Finish your workout first, then tap Retry.';
      case RestoreRetryNote.none:
        break;
    }
    final what = issue.whole
        ? "Couldn't refresh your data."
        : "Couldn't refresh some of your data.";
    final at = status.lastOkAt;
    // A stored day after today means the phone's clock is behind: name no time.
    if (at != null && istDateStr(at).compareTo(istDateStr(now)) > 0) return what;
    return at == null ? what : '$what Last refreshed ${when(at, now: now)}.';
  }

  static const List<String> _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  /// IST: "today 10:32 AM", "yesterday 9:05 PM", else "18 Dec".
  static String when(DateTime at, {required DateTime now}) {
    final ist = istDateOf(at);
    final day = istDateStr(at);
    final hour = ist.hour % 12 == 0 ? 12 : ist.hour % 12;
    final clock = '$hour:${ist.minute.toString().padLeft(2, '0')}\u00A0' // AM never alone on a line
        '${ist.hour < 12 ? 'AM' : 'PM'}';
    if (day == istDateStr(now)) return 'today $clock';
    if (day == istDateStr(now.subtract(const Duration(days: 1)))) {
      return 'yesterday $clock';
    }
    return '${ist.day} ${_months[ist.month - 1]}';
  }
}
