import 'package:hive/hive.dart';

import '../../../core/services/hive_service.dart';
import '../../../core/services/workout_schedule_read_service.dart';
import '../../../core/utils/ist_date.dart';
import 'schedule_template_pairs.dart';

export 'schedule_template_pairs.dart';

/// Why a row of a `scheduleTemplate` preview will not be written.
class ScheduleTemplateSkip {
  ScheduleTemplateSkip._();

  /// The day is already completed: history is never overwritten.
  static const completed = 'completed';

  /// The template named for the day is not in the library.
  static const templateMissing = 'template_missing';

  /// The day is before IST today.
  static const past = 'past';
}

/// The sentence for a request with no readable (template, date) entry.
const String kScheduleTemplateUnreadable =
    'This schedule request is not readable. Ask the coach again.';

/// One date in a `scheduleTemplate` plan (display row).
///
/// [willSkip] rows are shown and never written; [skipReason] (a
/// [ScheduleTemplateSkip] code) says why. [willReplace] is true when an
/// existing entry that is neither completed nor a moved / dropped audit row
/// will be displaced by the template.
class ScheduleTemplateAssignment {
  /// YYYY-MM-DD calendar date.
  final String date;

  /// The template id the request named for this date.
  final String templateId;

  /// That template's own name; empty when it is not in the library.
  final String templateName;

  /// Existing schedule entry's name, if any (used in the "was: …" line).
  final String? currentWorkoutName;

  /// True when displacing an existing non-completed entry.
  final bool willReplace;

  /// True when this date will NOT be written.
  final bool willSkip;

  /// A [ScheduleTemplateSkip] code when [willSkip] is true, else null.
  final String? skipReason;

  const ScheduleTemplateAssignment({
    required this.date,
    required this.templateId,
    required this.templateName,
    this.currentWorkoutName,
    required this.willReplace,
    required this.willSkip,
    this.skipReason,
  });
}

/// Aggregate result returned by [ScheduleTemplatePlanner.plan].
class ScheduleTemplateResult {
  /// One row per readable (date, template) entry: skipped and assigned both.
  final List<ScheduleTemplateAssignment> assignments;

  /// The template's name when every entry names one template that is in the
  /// library, else `N templates`.
  final String title;

  /// How many different templates the entries name.
  final int templateCount;

  /// How many dates will actually receive a write.
  final int willScheduleCount;

  /// Dates skipped because they are completed.
  final int skipCompletedCount;

  /// Dates skipped because their template is not in the library.
  final int skipMissingCount;

  /// Dates skipped because they are before IST today.
  final int skipPastCount;

  /// Entries of the request that were left out before planning (not readable,
  /// or a date listed twice): see [scheduleTemplatePairsOf].
  final int droppedCount;

  const ScheduleTemplateResult({
    required this.assignments,
    required this.title,
    required this.templateCount,
    required this.willScheduleCount,
    required this.skipCompletedCount,
    this.skipMissingCount = 0,
    this.skipPastCount = 0,
    this.droppedCount = 0,
  });

  /// What APPLY answers when no date will be written. Pure: built from the
  /// counts, so the sentence names the real reason (it used to say every date
  /// was already completed, whatever the reason).
  String get nothingToScheduleText {
    if (assignments.isEmpty) return kScheduleTemplateUnreadable;
    if (skipMissingCount == 0 && skipPastCount == 0) {
      return 'All target dates were already completed — nothing to schedule.';
    }
    String days(int n) => n == 1 ? '1 day' : '$n days';
    final parts = <String>[
      if (skipCompletedCount > 0)
        '${days(skipCompletedCount)} already completed',
      if (skipMissingCount > 0)
        '${days(skipMissingCount)} with a template that is no longer in '
            'your library',
      if (skipPastCount > 0) '${days(skipPastCount)} already passed',
    ];
    return 'Nothing to schedule: ${parts.join(', ')}.';
  }
}

/// Plans calendar-date assignments for the AI coach `scheduleTemplate` tool.
///
/// One rule, the app's own: a template is ONE workout, put on a date (Train
/// SCHEDULE, Template Builder, `assignTemplateToDate`). The request names a
/// template FOR EACH date; nothing is resolved behind the model's back. (Until
/// Landing 2b a "group" of days was resolved from any one id through fields
/// that only the creating device held, and only until its next template
/// restore: diagnose `9d4e1b`.)
///
/// Two-phase contract (as [RegeneratePlanPlanner]):
///   1. The diff widget calls [plan] in `initState` and caches the display
///      rows AND the (date, templateId) pairs to write via [cache], keyed on
///      `intent.id`. It caches in every case, also with nothing to write, so
///      APPLY can answer with [ScheduleTemplateResult.nothingToScheduleText].
///   2. On Confirm, the dispatcher reads [getCachedAssignments] and writes each
///      through `WorkoutScheduleService.assignTemplateToDate`.
///   3. [clearCache] runs after execution.
class ScheduleTemplatePlanner {
  ScheduleTemplatePlanner._();
  static final ScheduleTemplatePlanner instance = ScheduleTemplatePlanner._();

  final Map<String, ScheduleTemplateResult> _cache = {};

  /// Per-intent cache of (date, templateId) pairs the dispatcher executes.
  final Map<String, List<ScheduleTemplatePair>> _assignmentCache = {};

  /// Returns a `(plan, assignments)` record. [pairs] come from
  /// [scheduleTemplatePairsOf] (real days, each date once); [droppedCount] is
  /// its `dropped`, carried so the preview can say entries were left out.
  Future<
      ({
        ScheduleTemplateResult plan,
        List<ScheduleTemplatePair> assignments
      })> plan({
    required List<ScheduleTemplatePair> pairs,
    int droppedCount = 0,
  }) async {
    final box = HiveService.instance.workoutBox;
    final today = istTodayStr();

    final displayRows = <ScheduleTemplateAssignment>[];
    final assignments = <ScheduleTemplatePair>[];
    final templateIds = <String>{};
    final namesFound = <String>{};
    var skipCompletedCount = 0;
    var skipMissingCount = 0;
    var skipPastCount = 0;

    for (final pair in pairs) {
      final date = pair.date;
      templateIds.add(pair.templateId);
      final template = _findTemplateById(box, pair.templateId);
      final templateName =
          template == null ? '' : (template['name'] ?? 'Workout').toString();
      if (template != null) namesFound.add(templateName);

      final existing = box.get('schedule_$date');
      final existingMap =
          existing is Map ? Map<String, dynamic>.from(existing) : null;
      final isCompleted =
          existingMap != null && existingMap['status'] == 'completed';
      // b3d5f8: a moved / dropped row is an audit record; its workout lives on
      // another day (or was dropped). It is not "replaced" and its old name is
      // not shown as what the day "was".
      final isTerminal = existingMap != null &&
          WorkoutScheduleReadService.isTerminalScheduleRow(
              existingMap['status'] as String?);
      final existingName = existingMap == null || isTerminal
          ? null
          : (existingMap['workout_name'] ?? existingMap['name'] ?? 'Workout')
              .toString();

      // One reason per row. A past day is refused whatever sits on it (Train's
      // date picker cannot select one); then a template that is not there;
      // then a completed day.
      final String? skipReason;
      if (date.compareTo(today) < 0) {
        skipReason = ScheduleTemplateSkip.past;
        skipPastCount++;
      } else if (template == null) {
        skipReason = ScheduleTemplateSkip.templateMissing;
        skipMissingCount++;
      } else if (isCompleted) {
        skipReason = ScheduleTemplateSkip.completed;
        skipCompletedCount++;
      } else {
        skipReason = null;
        assignments.add(pair);
      }

      displayRows.add(ScheduleTemplateAssignment(
        date: date,
        templateId: pair.templateId,
        templateName: templateName,
        currentWorkoutName: existingName,
        willReplace: skipReason == null &&
            existingMap != null &&
            !isCompleted &&
            !isTerminal,
        willSkip: skipReason != null,
        skipReason: skipReason,
      ));
    }

    // A template that is not in the library has no name to show.
    final title = templateIds.length == 1 && namesFound.length == 1
        ? namesFound.single
        : templateIds.length == 1
            ? '1 template'
            : '${templateIds.length} templates';

    final result = ScheduleTemplateResult(
      assignments: displayRows,
      title: title,
      templateCount: templateIds.length,
      willScheduleCount: assignments.length,
      skipCompletedCount: skipCompletedCount,
      skipMissingCount: skipMissingCount,
      skipPastCount: skipPastCount,
      droppedCount: droppedCount,
    );

    return (plan: result, assignments: assignments);
  }

  void cache(
    String intentId,
    ScheduleTemplateResult plan,
    List<ScheduleTemplatePair> assignments,
  ) {
    _cache[intentId] = plan;
    _assignmentCache[intentId] = assignments;
  }

  ScheduleTemplateResult? getCachedPlan(String intentId) => _cache[intentId];

  List<ScheduleTemplatePair>? getCachedAssignments(String intentId) =>
      _assignmentCache[intentId];

  void clearCache(String intentId) {
    _cache.remove(intentId);
    _assignmentCache.remove(intentId);
  }

  /// The template row for [templateId], or null. Only a row that IS a template
  /// counts (`type == 'template'`, or a `tmpl_` key for older rows that lack
  /// the field): the id comes from the model, and any other Map in the box (a
  /// `schedule_<date>` row, a log) must not be scheduled as a workout.
  Map<String, dynamic>? _findTemplateById(Box<dynamic> box, String templateId) {
    bool isTemplate(Object key, Map<dynamic, dynamic> row) =>
        row['type'] == 'template' || key.toString().startsWith('tmpl_');

    // Fast path: direct key lookup.
    final raw = box.get(templateId);
    if (raw is Map && isTemplate(templateId, raw)) {
      return Map<String, dynamic>.from(raw);
    }
    // Fallback: a template whose key differs from its `id` field.
    for (final k in box.keys) {
      final v = box.get(k);
      if (v is Map && isTemplate(k, v) && v['id']?.toString() == templateId) {
        return Map<String, dynamic>.from(v);
      }
    }
    return null;
  }
}
