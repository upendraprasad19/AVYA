import 'template_service.dart' show AssignTemplateRejectionReason;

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
}
