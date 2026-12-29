import 'template_service.dart'
    show
        AssignTemplateRejected,
        AssignTemplateRejectionReason,
        AssignTemplateResult;

/// The user's words for days a template could not be scheduled on (diagnose
/// `7c2e91`). ONE wording for the app's two routes (Train SCHEDULE, Template
/// Builder save); the coach route reports the same reasons through
/// `tool_outcome.dart`. Pure.
///
/// Before this, Train SCHEDULE explained only an already-completed day (a
/// deleted template was announced as scheduled) and Template Builder blamed
/// the phase end for every zero result and said nothing about a partial one.
abstract final class TemplateAssignCopy {
  /// Tallies [reason] into [rejected] (the map both call sites build).
  static void count(
    Map<AssignTemplateRejectionReason, int> rejected,
    AssignTemplateRejectionReason reason,
  ) {
    rejected[reason] = (rejected[reason] ?? 0) + 1;
  }

  static String _days(int n) => n == 1 ? '1 day' : '$n days';

  /// One line per reason that occurred, in a fixed order. Empty when nothing
  /// was rejected.
  static List<String> skippedLines(
      Map<AssignTemplateRejectionReason, int> rejected) {
    final lines = <String>[];
    final missing = rejected[AssignTemplateRejectionReason.templateMissing] ?? 0;
    final completed =
        rejected[AssignTemplateRejectionReason.alreadyCompleted] ?? 0;
    final failed = rejected[AssignTemplateRejectionReason.writeFailed] ?? 0;
    if (missing > 0) {
      lines.add('This template no longer exists, so it was not scheduled.');
    }
    if (completed > 0) {
      lines.add("${_days(completed)} already completed — can't reschedule a "
          'logged workout.');
    }
    final sick = rejected[AssignTemplateRejectionReason.sickDay] ?? 0;
    if (sick > 0) {
      lines.add("${_days(sick)} left out: a sick day stays until you tap I'M "
          'BETTER on Home.');
    }
    if (failed > 0) {
      lines.add('${_days(failed)} could not be saved. Try again.');
    }
    return lines;
  }

  /// Template Builder's line after a save that tried to schedule days, or
  /// null when every attempted day was scheduled (nothing to add). [scheduled]
  /// is the number of days written.
  static String? builderSummary({
    required int scheduled,
    required Map<AssignTemplateRejectionReason, int> rejected,
  }) {
    final lines = skippedLines(rejected);
    if (lines.isEmpty) return null;
    final head = scheduled == 0
        ? 'Template saved, but no day was scheduled.'
        : 'Template saved and scheduled on ${_days(scheduled)}.';
    return '$head ${lines.join(' ')}';
  }

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  /// Train SCHEDULE's two messages for one run. [results] holds one entry per
  /// day tried, in order, with the service's own answer for it, so the screen
  /// keeps no tally of its own (B-pass B4: a screen-side list of skipped days
  /// could be dropped and every refused day announced as scheduled).
  /// `skipped`: the days left out, by reason, or null. `scheduled`: the days
  /// written, or null when none was.
  static ({String? skipped, String? scheduled}) scheduleMessages({
    required String name,
    required List<({DateTime date, AssignTemplateResult result})> results,
  }) {
    final rejected = <AssignTemplateRejectionReason, int>{};
    final written = <DateTime>[];
    for (final r in results) {
      final result = r.result;
      if (result is AssignTemplateRejected) {
        count(rejected, result.reason);
      } else {
        written.add(r.date);
      }
    }
    final lines = skippedLines(rejected);
    final String? scheduled;
    if (written.isEmpty) {
      scheduled = null;
    } else if (written.length == 1) {
      final d = written.single;
      scheduled = 'Scheduled "$name" for ${_months[d.month - 1]} ${d.day}';
    } else {
      scheduled = 'Scheduled "$name" for ${written.length} days';
    }
    return (
      skipped: lines.isEmpty ? null : lines.join(' '),
      scheduled: scheduled,
    );
  }

  /// The phase-end line of Template Builder (a save that picked days of which
  /// none could even be tried).
  static const String builderPhaseEndLine =
      'Template saved. No days could be scheduled — your current Phase ends '
      'soon. Schedule it manually after your next Phase commences.';

  /// Template Builder's line after a save, or null for nothing to say: the
  /// refusal summary when a tried day was refused; the phase-end line ONLY
  /// when days were picked and none was tried; never both (B-pass B4).
  /// [scheduledOnPicked]: of [scheduled], those on a picked day of the week. A
  /// date planned one by one, which keeps the template (OI-771), is no answer
  /// to a picked day that got none.
  static String? builderLine({
    required bool daysPicked,
    required int scheduled,
    int? scheduledOnPicked,
    required Map<AssignTemplateRejectionReason, int> rejected,
  }) {
    final refused = builderSummary(scheduled: scheduled, rejected: rejected);
    if (refused != null) return refused;
    if (daysPicked && (scheduledOnPicked ?? scheduled) == 0) return builderPhaseEndLine;
    return null;
  }
}
