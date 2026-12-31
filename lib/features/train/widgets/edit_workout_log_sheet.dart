import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:icanbefitter/core/copy/set_log_copy.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/workout_read_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/number_input.dart';
import 'package:icanbefitter/core/utils/weight_text.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/features/train/services/log_exercise_logic.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

/// Bottom sheet for editing the aggregate values of a completed workout's
/// exercise logs. Reads directly from Hive (`exercise_log_index_YYYY-MM-DD`
/// → `exlog_*`), shows one editable row per exercise shaped by logging_type,
/// writes back to the same Hive keys on Save, recomputes volume_kg (PRs come
/// from the app's PR rule over the rows), invalidates affected providers, and
/// triggers cloud sync +
/// pushSnapshot so the AI coach sees the correction.
///
/// When `sets_detail` is present in the log (new logs), the sheet renders
/// individual set rows for per-set editing. For old logs without `sets_detail`,
/// it falls back to the flattened aggregate view.
///
/// This is the **only** edit path for completed workout logs. Entry points:
///   - WorkoutReceiptSheet (covers post-completion, Home "View Card",
///     calendar day detail)
///   - Train screen expanded view (for past completed days)
class EditWorkoutLogSheet extends ConsumerStatefulWidget {
  final DateTime date;

  const EditWorkoutLogSheet({super.key, required this.date});

  /// Test seam (OI-538 4e-i-b2a-i): when set, `_save` awaits it before its
  /// first write, so a test can dismiss the sheet mid-save.
  @visibleForTesting
  static Completer<void>? debugSaveGate;

  /// Convenience: show as a modal bottom sheet.
  static void show(BuildContext context, DateTime date) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => EditWorkoutLogSheet(date: date),
    );
  }

  @override
  ConsumerState<EditWorkoutLogSheet> createState() =>
      _EditWorkoutLogSheetState();
}

class _EditWorkoutLogSheetState extends ConsumerState<EditWorkoutLogSheet> {
  /// One entry per exlog row — preserves original id + loggingType and
  /// carries the live controllers the user edits.
  late final List<EditLogExerciseRow> _rows;
  bool _saving = false;

  /// The log being deleted. SAVE waits for it, and a delete waits for SAVE.
  String? _deleting;

  @override
  void initState() {
    super.initState();
    _rows = _loadRows();
  }

  List<EditLogExerciseRow> _loadRows() {
    // WorkoutRepository handles both the O(1) index path AND the legacy
    // full-scan fallback for pre-index data, so this covers every log shape.
    final logs =
        WorkoutRepository.instance.getExerciseLogsForDate(widget.date);
    return logs
        .where((log) => log['id'] is String)
        .map((log) => EditLogExerciseRow.fromLog(log['id'] as String, log)
          ..setsWhenRead = WorkoutReadService.aggregateSetCount(log))
        .toList();
  }

  @override
  void dispose() {
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  // ── Save handler ──────────────────────────────────────────────
  // Plan A Task A-14: per-row edits route through WorkoutWriteService.editLog.
  // We construct a per-loggingType updates map (excluding the canonical
  // `sets` key — service only recomputes from sets when present, and our
  // existing schema uses `sets_detail` with field names that don't match
  // ExerciseSet.fromMap exactly). Service handles fire-and-forget sync; PRs
  // are the app's PR rule over the rows (no stored flag, OI-538 4e-i-b3-ii-b).
  Future<void> _save() async {
    if (_saving || _deleting != null) return;
    setState(() => _saving = true);
    // OI-538 4e-i-b2a-i: captured before the first await. A sheet dismissed
    // mid-save is disposed, and its `ref` then throws (`_assertNotDisposed`,
    // release builds too); the container has no mounted check, so the saved
    // rows still refresh every reader (the PR list and the device PR rule).
    final container = ProviderScope.containerOf(context, listen: false);

    // OI-389 U7: a row that is refused (a bound, or minutes that do not parse)
    // is named, and the sheet stays open with the typed values instead of
    // claiming "Workout log updated".
    final failedNames = <String>[];
    final first = EditSheetFirstFailure();
    var savedCount = 0;
    try {
      final gate = EditWorkoutLogSheet.debugSaveGate;
      if (gate != null) await gate.future;
      for (final row in _rows) {
        final built = editSheetUpdatesFor(row);
        if (built.errorCode != null) {
          failedNames.add(row.exerciseName);
          first.record(code: built.errorCode, type: row.loggingType);
          continue;
        }
        final updates = built.updates;
        updates['edited_at'] = DateTime.now().toIso8601String();

        final result = await WorkoutWriteService.instance.editLog(
          logKey: row.logId,
          updates: updates,
          source: WriteSource.editSheet,
          setsWhenRead: row.setsWhenRead,
        );
        if (!result.success) {
          debugPrint(
              '[EditWorkoutLogSheet] editLog failed for ${row.logId}: ${result.errorMessage}');
          failedNames.add(row.exerciseName);
          first.record(
              code: result.code,
              type: row.loggingType,
              raw: result.errorMessage);
        } else {
          savedCount++;
          // The sheet may stay open for another row and save this one again.
          row.setsWhenRead = result.setCount;
        }
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }

    // Invalidate every provider the completion flow invalidates. Riverpod
    // batches these within the same frame. Service already fired
    // syncWorkoutData + pushSnapshot fire-and-forget per row. Runs on a
    // partial failure too, so the rows that did save show at once, and on a
    // dismissed sheet (through the captured container, OI-538 4e-i-b2a-i).
    _refreshReaders(container);

    if (!mounted) return;

    if (failedNames.isNotEmpty) {
      final text = savedCount == 0
          ? toFailureCopy(first.code,
              loggingType: first.type ?? 'cardio',
              raw: first.raw,
              repsTooHighMessage: kRepsTooHighMessage,
              weightTooHighMessage: kWeightTooHighMessage,
              setsTooManyMessage: kSetsTooManyMessage)
          : partialSaveCopy(failedNames,
              firstCode: first.code,
              loggingType: first.type ?? 'cardio',
              repsTooHighMessage: kRepsTooHighMessage,
              weightTooHighMessage: kWeightTooHighMessage,
              setsTooManyMessage: kSetsTooManyMessage);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            text,
            style: AppTypography.bodySm.copyWith(fontWeight: FontWeight.w700),
          ),
          behavior: SnackBarBehavior.floating,
          backgroundColor: AppColors.card,
        ),
      );
      return;
    }

    // Capture the messenger before pop — context becomes invalid after.
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop(true);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'Workout log updated',
          style: AppTypography.bodySm
              .copyWith(fontWeight: FontWeight.w700),
        ),
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.card,
      ),
    );
  }

  void _refreshReaders(ProviderContainer container) {
    container.invalidate(currentPlanProvider);
    container.invalidate(calendarWeekProvider);
    container.invalidate(streakProvider);
    container.invalidate(todayWorkoutProvider);
    container.invalidate(allExercisePRsProvider);
    container.invalidate(lastPerformanceProvider); // AS5a-0: the LAST line
  }

  // ── Delete handler (web check O7) ─────────────────────────────
  /// Deletes one logged exercise with all its sets, here and in the cloud
  /// (`deleteLog` queues the cloud's row). The day itself is not touched: one
  /// marked as done stays done.
  Future<void> _delete(EditLogExerciseRow row) async {
    if (_saving || _deleting != null) return;
    final container = ProviderScope.containerOf(context, listen: false);
    final owner = HiveUserSession.currentOwnerFullId;
    setState(() => _deleting = row.logId);
    var gone = false;
    try {
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => _DeleteLogDialog(
            name: row.exerciseName, last: _rows.length == 1),
      );
      if (yes != true) return;
      // The key is the same for every account.
      if (owner != HiveUserSession.currentOwnerFullId) return;
      final result = await WorkoutWriteService.instance.deleteLog(
        logKey: row.logId,
        allowUndo: false,
        source: WriteSource.editSheet,
      );
      gone = result.success;
      if (gone) {
        _refreshReaders(container);
        if (container.exists(activeWorkoutProvider)) {
          container.read(activeWorkoutProvider.notifier).dropDeletedChatLogs();
        }
      }
      if (!gone && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Could not delete ${row.exerciseName}. Please try again.',
              style: AppTypography.bodySm.copyWith(fontWeight: FontWeight.w700),
            ),
            behavior: SnackBarBehavior.floating,
            backgroundColor: AppColors.card,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _deleting = null;
          if (gone) _rows.remove(row);
        });
        // Its boxes are still on screen until the next frame.
        if (gone) {
          WidgetsBinding.instance.addPostFrameCallback((_) => row.dispose());
        }
      }
    }
  }

  // The save delegates to WorkoutWriteService.editLog (Plan A Task A-14). No
  // PR flag is stored: every reader computes PRs with the app's PR rule
  // (OI-538 4e-i-b3-ii-b).

  // ── UI ────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: Container(
        margin: const EdgeInsets.all(16),
        constraints: BoxConstraints(
          maxHeight: mq.size.height * 0.85,
        ),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(color: AppColors.line2, width: 1),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildHeader(),
            if (_rows.isEmpty)
              _buildEmptyState()
            else
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Column(
                    children: [
                      for (final row in _rows) _buildEditRow(row),
                    ],
                  ),
                ),
              ),
            _buildFooter(),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final monthAbbr = const [
      'JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN',
      'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC',
    ][widget.date.month - 1];
    final dateLabel =
        '$monthAbbr ${widget.date.day.toString().padLeft(2, '0')} · ${widget.date.year}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'EDIT WORKOUT',
                  style: AppTypography.monoXs.copyWith(
                    color: AppColors.accent,
                    letterSpacing: 2.5,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Review sets',
                  style: AppTypography.h2,
                ),
                const SizedBox(height: 2),
                Text(
                  dateLabel,
                  style: AppTypography.mono.copyWith(
                    color: AppColors.textMute,
                    letterSpacing: 2,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close,
                color: AppColors.textDim, size: 20),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Column(
        children: [
          Icon(Icons.fitness_center,
              color: AppColors.textDim.withValues(alpha: 0.4), size: 36),
          const SizedBox(height: 12),
          Text(
            'No exercise logs for this day',
            style: AppTypography.bodySm.copyWith(
              color: AppColors.textDim,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEditRow(EditLogExerciseRow row) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: WardCard(
        variant: WardCardVariant.inset,
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    row.exerciseName,
                    style: AppTypography.h3.copyWith(fontSize: 14),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  key: ValueKey('delete_log_${row.logId}'),
                  tooltip: 'Delete ${row.exerciseName}',
                  constraints:
                      const BoxConstraints(minWidth: 48, minHeight: 48),
                  icon: const Icon(Icons.delete_outline,
                      color: AppColors.textDim, size: 20),
                  onPressed: _saving || _deleting != null
                      ? null
                      : () => _delete(row),
                ),
              ],
            ),
            const SizedBox(height: 4),
            if (row.hasPerSetData)
              _buildPerSetFields(row)
            else
              _buildFlattenedFields(row),
          ],
        ),
      ),
    );
  }

  /// Per-set editing: renders a header row + individual set rows.
  Widget _buildPerSetFields(EditLogExerciseRow row) {
    return Column(
      children: [
        // Header labels
        _buildSetHeader(row.loggingType),
        const SizedBox(height: 6),
        // Individual set rows
        for (int i = 0; i < row.setRows.length; i++) ...[
          _buildSetRow(row.setRows[i], i + 1, row.loggingType),
          if (i < row.setRows.length - 1) const SizedBox(height: 6),
        ],
      ],
    );
  }

  Widget _buildSetHeader(String loggingType) {
    final labels = _fieldsForLoggingType(loggingType);
    return Padding(
      padding: const EdgeInsets.only(left: 36),
      child: Row(
        children: [
          for (int i = 0; i < labels.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: Text(
                labels[i],
                style: AppTypography.monoXs.copyWith(
                  color: AppColors.textMute,
                  letterSpacing: 2,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Returns the field labels for a given logging type.
  List<String> _fieldsForLoggingType(String loggingType) {
    switch (loggingType) {
      case 'bodyweight_reps':
        return ['REPS'];
      case 'weighted_bodyweight':
        return ['+KG', 'REPS'];
      case 'timed':
        return ['SECONDS'];
      case 'cardio':
        return ['MINUTES', 'DIST (KM)'];
      case 'distance':
        return ['DIST (M)', 'LOAD (KG)'];
      default: // weight_reps
        return ['KG', 'REPS'];
    }
  }

  Widget _buildSetRow(EditLogSetRow setRow, int setNumber, String loggingType) {
    return SizedBox(
      height: 44,
      child: Row(
        children: [
          // Set number badge — sharp square in Wardroom voice
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: AppColors.accent,
              borderRadius: BorderRadius.circular(AppRadius.sharp),
            ),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '$setNumber',
                  style: AppTypography.mono.copyWith(
                    fontSize: 11,
                    color: AppColors.bgDeep,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          // Input fields based on logging type
          ..._buildSetInputFields(setRow, loggingType),
        ],
      ),
    );
  }

  List<Widget> _buildSetInputFields(EditLogSetRow setRow, String loggingType) {
    switch (loggingType) {
      case 'bodyweight_reps':
        return [
          Expanded(child: _compactField(setRow.repsCtrl, ints: 2, last: true)),
        ];
      case 'weighted_bodyweight':
        return [
          Expanded(
              child: _compactField(setRow.weightCtrl, ints: 4, decimals: 2)),
          const SizedBox(width: 8),
          Expanded(child: _compactField(setRow.repsCtrl, ints: 2, last: true)),
        ];
      case 'timed':
        return [
          Expanded(
              child: _compactField(setRow.durationCtrl, ints: 5, last: true)),
        ];
      case 'cardio':
        return [
          // OI-389 (D2): decimal minutes.
          Expanded(
              child: _compactField(setRow.durationCtrl, ints: 3, decimals: 2)),
          const SizedBox(width: 8),
          Expanded(
              child: _compactField(setRow.distanceCtrl,
                  ints: 3, decimals: 2, last: true)),
        ];
      case 'distance':
        return [
          Expanded(
              child: _compactField(setRow.distanceCtrl, ints: 6)),
          const SizedBox(width: 8),
          Expanded(
              child: _compactField(setRow.weightCtrl,
                  ints: 4, decimals: 2, last: true)),
        ];
      default: // weight_reps
        return [
          Expanded(
              child: _compactField(setRow.weightCtrl, ints: 4, decimals: 2)),
          const SizedBox(width: 8),
          Expanded(child: _compactField(setRow.repsCtrl, ints: 2, last: true)),
        ];
    }
  }

  /// Compact input field for per-set rows — no label, just the value. The
  /// shared number field (number-field 3c-2c, 5c9e1a): [ints] / [decimals]
  /// are refused past, never cut; Next moves along the row, [last] (the
  /// row's final box) is Done.
  Widget _compactField(TextEditingController ctrl,
      {required int ints, int decimals = 0, bool last = false}) {
    return WardNumberInput(
      controller: ctrl,
      maxIntDigits: ints,
      maxDecimals: decimals,
      last: last,
      textAlign: TextAlign.center,
      style: AppTypography.h3.copyWith(
        fontSize: 16,
        color: AppColors.textPrimary,
      ),
      decoration: InputDecoration(
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        filled: true,
        fillColor: AppColors.bgDeep,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.sharp),
          borderSide: const BorderSide(color: AppColors.line2, width: 2),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.sharp),
          borderSide: const BorderSide(color: AppColors.line2, width: 2),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.sharp),
          borderSide: const BorderSide(color: AppColors.accent, width: 2),
        ),
      ),
    );
  }

  /// Legacy flattened view for old logs without per-set data.
  Widget _buildFlattenedFields(EditLogExerciseRow row) {
    return _buildFieldsForLoggingType(row);
  }

  Widget _buildFieldsForLoggingType(EditLogExerciseRow row) {
    switch (row.loggingType) {
      case 'bodyweight_reps':
        return Row(
          children: [
            Expanded(child: _numField(row.setsCtrl, 'Sets', ints: 2)),
            const SizedBox(width: 8),
            Expanded(
                child: _numField(row.repsCtrl, 'Total Reps',
                    ints: 4, last: true)),
          ],
        );
      case 'weighted_bodyweight':
        return Row(
          children: [
            Expanded(child: _numField(row.setsCtrl, 'Sets', ints: 2)),
            const SizedBox(width: 8),
            Expanded(child: _numField(row.repsCtrl, 'Total Reps', ints: 4)),
            const SizedBox(width: 8),
            Expanded(
                child: _numField(row.weightCtrl, '+Weight (kg)',
                    ints: 4, decimals: 2, last: true)),
          ],
        );
      case 'timed':
        return Column(
          children: [
            Row(
              children: [
                Expanded(child: _numField(row.setsCtrl, 'Sets', ints: 2)),
                const SizedBox(width: 8),
                Expanded(
                    child: _numField(row.durationCtrl, 'Total Duration (s)',
                        ints: 5, last: true)),
              ],
            ),
            _buildDurationHint(row.durationCtrl),
          ],
        );
      case 'cardio':
        // OI-389 (D2): the restored-row path is in decimal minutes too, and
        // shows no seconds hint (`_buildDurationHint` reads the text as
        // seconds: "90" would show "= 1m 30s").
        return Row(
          children: [
            Expanded(
                child: _numField(row.durationCtrl, 'Duration (min)',
                    ints: 3, decimals: 2)),
            const SizedBox(width: 8),
            Expanded(
                child: _numField(row.distanceCtrl, 'Distance (km)',
                    ints: 3, decimals: 2, last: true)),
          ],
        );
      case 'distance':
        return Row(
          children: [
            Expanded(
                child: _numField(row.distanceCtrl, 'Distance (m)', ints: 6)),
            const SizedBox(width: 8),
            Expanded(
                child: _numField(row.weightCtrl, 'Load (kg)',
                    ints: 4, decimals: 2, last: true)),
          ],
        );
      default: // weight_reps
        return Row(
          children: [
            Expanded(child: _numField(row.setsCtrl, 'Sets', ints: 2)),
            const SizedBox(width: 8),
            Expanded(child: _numField(row.repsCtrl, 'Total Reps', ints: 4)),
            const SizedBox(width: 8),
            Expanded(
                child: _numField(row.weightCtrl, 'Weight (kg)',
                    ints: 4, decimals: 2, last: true)),
          ],
        );
    }
  }

  Widget _buildDurationHint(TextEditingController ctrl) {
    return AnimatedBuilder(
      animation: ctrl,
      builder: (context, _) {
        final secs = int.tryParse(ctrl.text) ?? 0;
        if (secs < 60) return const SizedBox.shrink();
        final m = secs ~/ 60;
        final s = secs % 60;
        final formatted = s == 0 ? '${m}m' : '${m}m ${s}s';
        return Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              '= $formatted',
              style: AppTypography.bodySm.copyWith(
                color: AppColors.textMute,
              ),
            ),
          ),
        );
      },
    );
  }

  /// A labelled aggregate box (a log with no per-set data) on the shared
  /// number field (3c-2c): Sets 2.0, Total Reps 4.0 (a day's total; the
  /// cloud holds up to 10000), seconds 5.0, minutes and km 3.2, kg 4.2.
  Widget _numField(TextEditingController ctrl, String label,
      {required int ints, int decimals = 0, bool last = false}) {
    return WardNumberInput(
      controller: ctrl,
      maxIntDigits: ints,
      maxDecimals: decimals,
      last: last,
      style: AppTypography.h3.copyWith(
        fontSize: 16,
        color: AppColors.textPrimary,
      ),
      decoration: InputDecoration(
        labelText: label.toUpperCase(),
        labelStyle: AppTypography.mono.copyWith(
          color: AppColors.textMute,
          letterSpacing: 2,
        ),
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        filled: true,
        fillColor: AppColors.bgDeep,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.sharp),
          borderSide:
              const BorderSide(color: AppColors.line2, width: 2),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.sharp),
          borderSide:
              const BorderSide(color: AppColors.line2, width: 2),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.sharp),
          borderSide: const BorderSide(color: AppColors.accent, width: 2),
        ),
      ),
    );
  }

  Widget _buildFooter() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Row(
        children: [
          Expanded(
            child: WardButton(
              label: 'CANCEL',
              onPressed: _saving ? null : () => Navigator.of(context).pop(),
              variant: WardButtonVariant.ghost,
              size: WardButtonSize.medium,
              fullWidth: true,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: _saving
                ? Container(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    decoration: BoxDecoration(
                      color: AppColors.accent.withValues(alpha: 0.4),
                      borderRadius:
                          BorderRadius.circular(AppRadius.sharp),
                      border: Border.all(
                          color: AppColors.accent.withValues(alpha: 0.4)),
                    ),
                    child: const Center(
                      child: SizedBox(
                        height: 14,
                        width: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.bgDeep,
                        ),
                      ),
                    ),
                  )
                : WardButton(
                    label: 'SAVE CHANGES',
                    onPressed:
                        _rows.isEmpty || _deleting != null ? null : _save,
                    variant: WardButtonVariant.primary,
                    size: WardButtonSize.medium,
                    fullWidth: true,
                  ),
          ),
        ],
      ),
    );
  }
}

class _DeleteLogDialog extends StatelessWidget {
  const _DeleteLogDialog({required this.name, required this.last});

  final String name;

  /// Nothing is left of this day after it.
  final bool last;

  @override
  Widget build(BuildContext context) => AlertDialog(
        backgroundColor: AppColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.cardM),
          side: const BorderSide(color: AppColors.border),
        ),
        title: Text('Delete $name?', style: AppTypography.h3),
        content: SingleChildScrollView(
          child: Text(
            last
                ? 'All its sets are removed from this day. It is the last '
                    'exercise here; a day marked as done stays done.'
                : 'All its sets are removed from this day.',
            style: AppTypography.bodyM.copyWith(color: AppColors.textDim),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text('Keep it',
                style: AppTypography.bodyM.copyWith(color: AppColors.textDim)),
          ),
          TextButton(
            key: const Key('delete_log_confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('Delete',
                style: AppTypography.bodyM.copyWith(
                    color: AppColors.bad, fontWeight: FontWeight.w700)),
          ),
        ],
      );
}

/// The edit sheet's first failed row, recorded as ONE unit (3c-2c B-pass):
/// its code, logging type and raw error always come from the SAME row, so a
/// service failure on one row and a refusal on another never mix into one
/// sentence (the type picks the unit of a duration refusal).
@visibleForTesting
class EditSheetFirstFailure {
  bool _recorded = false;
  String? code;
  String? type;
  String? raw;

  void record({String? code, required String type, String? raw}) {
    if (_recorded) return;
    _recorded = true;
    this.code = code;
    this.type = type;
    this.raw = raw;
  }
}

/// The opening text of a weight or km box: at most 2 decimals
/// (`formatWeightDisplayValue`, 3c-2c), never "0" for a positive value (a
/// 0.004 km shows "0.004", as before; the box keeps its stored value either
/// way). Empty for 0 or less.
@visibleForTesting
String editLogDecimalPrefill(double v) {
  if (v <= 0) return '';
  final t = formatWeightDisplayValue(v);
  return t == '0' ? v.toString() : t;
}

/// Per-set controllers for individual set editing.
/// Per-set edit row. Carries one set's controllers (reps / weight /
/// duration / distance).
///
/// Marked [visibleForTesting] so the contract test at
/// `test/contracts/edit_workout_log_sets_field_contract_test.dart`
/// can drive `fromSetDetail` directly without mounting the widget.
/// Not part of the public widget API.
@visibleForTesting
class EditLogSetRow {
  final TextEditingController repsCtrl;
  final TextEditingController weightCtrl;
  final TextEditingController durationCtrl;
  final TextEditingController distanceCtrl;

  /// The text each box opened with, and the stored value that text came from
  /// (number-field 3c-2c, 5c9e1a): at save a box whose text still equals its
  /// initial text writes the stored value unchanged, so a 22.679 kg shown as
  /// "22.68" is never rounded by a save of another field. Duration is the
  /// stored SECONDS (never re-read from the cardio minutes text).
  final ({String reps, String weight, String duration, String distance})
      initial;
  final ({int reps, double weight, int duration, double distance}) stored;

  EditLogSetRow({
    required this.repsCtrl,
    required this.weightCtrl,
    required this.durationCtrl,
    required this.distanceCtrl,
    required this.initial,
    required this.stored,
  });

  /// APK Test #15.3 / Bug 6 (e1f8a2) — accept BOTH 'duration_sec'
  /// (canonical, written by `ExerciseSet.toMap`) AND 'duration_seconds'
  /// (legacy, written by `SyncService._restoreExerciseLogs` and
  /// pre-Test-#6 edit-sheet payloads).
  ///
  /// Mirrors the dual-name fallback that `ExerciseSet.fromMap` got in
  /// Bug 4c (6e1b45). Without this, modern WriteService rows with
  /// `duration_sec` per-set lose their duration when the edit sheet
  /// re-reads them.
  ///
  /// OI-389 (D2): a `cardio` row's duration box holds decimal minutes
  /// (750 s → "12.5", 30 s → "0.5"). A `distance` row keeps its hidden
  /// duration box in seconds (its layout has no duration box), so a 120 s
  /// distance set round-trips as 120 s.
  factory EditLogSetRow.fromSetDetail(Map<String, dynamic> set,
      {String loggingType = ''}) {
    final reps = (set['reps'] as num?)?.toInt() ?? 0;
    final weight = (set['weight_kg'] as num?)?.toDouble() ?? 0;
    final duration = (set['duration_sec'] as num?)?.toInt() ??
        (set['duration_seconds'] as num?)?.toInt() ??
        0;
    final distance = (set['distance_km'] as num?)?.toDouble() ?? 0;

    // 3c-2c: weight and km show at most 2 decimals (`formatWeightDisplayValue`,
    // no float noise); the stored value keeps the rest.
    final initial = (
      reps: reps > 0 ? reps.toString() : '',
      weight: editLogDecimalPrefill(weight),
      duration: duration > 0
          ? (loggingType == 'cardio'
              ? secondsToMinutesInput(duration)
              : duration.toString())
          : '',
      distance: asksMetres(loggingType)
          ? metresBoxText(distance)
          : editLogDecimalPrefill(distance),
    );
    return EditLogSetRow(
      repsCtrl: TextEditingController(text: initial.reps),
      weightCtrl: TextEditingController(text: initial.weight),
      durationCtrl: TextEditingController(text: initial.duration),
      distanceCtrl: TextEditingController(text: initial.distance),
      initial: initial,
      stored: (
        reps: reps > 0 ? reps : 0,
        weight: weight > 0 ? weight : 0.0,
        duration: duration > 0 ? duration : 0,
        distance: distance > 0 ? distance : 0.0,
      ),
    );
  }

  void dispose() {
    repsCtrl.dispose();
    weightCtrl.dispose();
    durationCtrl.dispose();
    distanceCtrl.dispose();
  }
}

/// Carries the original log id + loggingType + controllers for one exlog row.
///
/// When the log has a non-empty per-set array (either canonical `'sets'`
/// written by `WorkoutWriteService.logExercise` post-Test-#6, OR legacy
/// `'sets_detail'` written by pre-Test-#6 paths), `setRows` is populated
/// and `hasPerSetData` is true. Otherwise, falls back to aggregate
/// controllers (`setsCtrl` / `repsCtrl` / `weightCtrl` / `durationCtrl` /
/// `distanceCtrl`).
///
/// Marked [visibleForTesting] so the contract test at
/// `test/contracts/edit_workout_log_sets_field_contract_test.dart` can
/// drive `fromLog` directly without mounting the widget. Not part of the
/// public widget API.
@visibleForTesting
class EditLogExerciseRow {
  final String logId;
  final String exerciseName;
  final String loggingType;
  final bool hasPerSetData;

  /// The sets the log had when the sheet read it ([WorkoutWriteService.editLog]
  /// refuses when others came in since).
  int? setsWhenRead;

  /// Whether the source row carried ANY set-count signal at all
  /// (`set_number`, `sets_completed`, or a per-set array).
  ///
  /// Unit 7 / OI-50 — distinguishes "the user logged 0 sets" from "every
  /// count key was absent on this row". Both render as an empty box, so
  /// without this flag `save` stamped a fabricated `sets_completed: 0`
  /// over a genuine gap.
  final bool hasAggregateData;

  /// Whether the source row carried ANY duration signal (a per-set duration
  /// to sum, or a top-level `duration_seconds`).
  ///
  /// Unit 7 / OI-50 round-1 F5 — separate from [hasAggregateData] because
  /// duration is the one aggregate whose fabrication is real DATA LOSS: a
  /// restored row's top-level total is the only surviving copy, and both
  /// save branches would otherwise write a computed 0 straight over it.
  final bool hasAggregateDuration;

  /// Whether the ORIGINAL row's per-set entries carried durations.
  ///
  /// Unit 7 / OI-50 round-2 — without this, [hasAggregateDuration] alone made
  /// a duration permanently un-clearable on any row holding BOTH per-set
  /// durations and a top-level total (a restored row whose workout_log_sets
  /// join was non-empty carries both). The user clears every per-set box, the
  /// save guard fires, `editLog` merges rather than replaces, and the stale
  /// top-level value is resurrected on the very next read — forever.
  final bool hadPerSetDuration;

  /// OI-389 — the km twins of [hasAggregateDuration] / [hadPerSetDuration]:
  /// the row carried a km total (per-set or top-level), and the ORIGINAL
  /// per-set entries carried km.
  final bool hasAggregateDistance;
  final bool hadPerSetDistance;

  // Per-set rows (populated when per-set array exists on the log)
  final List<EditLogSetRow> setRows;

  // Legacy aggregate controllers (used when no per-set array)
  final TextEditingController setsCtrl;
  final TextEditingController repsCtrl;
  final TextEditingController weightCtrl;
  final TextEditingController durationCtrl;
  final TextEditingController distanceCtrl;

  /// The aggregate boxes' opening text and the stored values it came from
  /// (3c-2c, see [EditLogSetRow.initial]); empty / zero on a per-set row.
  final ({
    String sets,
    String reps,
    String weight,
    String duration,
    String distance
  }) aggregateInitial;
  final ({int sets, int reps, double weight, int duration, double distance})
      aggregateStored;

  EditLogExerciseRow._({
    required this.logId,
    required this.exerciseName,
    required this.loggingType,
    required this.hasPerSetData,
    required this.hasAggregateData,
    required this.hasAggregateDuration,
    required this.hadPerSetDuration,
    required this.hasAggregateDistance,
    required this.hadPerSetDistance,
    required this.setRows,
    required this.setsCtrl,
    required this.repsCtrl,
    required this.weightCtrl,
    required this.durationCtrl,
    required this.distanceCtrl,
    this.aggregateInitial =
        (sets: '', reps: '', weight: '', duration: '', distance: ''),
    this.aggregateStored =
        (sets: 0, reps: 0, weight: 0.0, duration: 0, distance: 0.0),
  });

  /// APK Test #15.3 / Bug 6 (e1f8a2) — prefer canonical `'sets'`
  /// (written by `WorkoutWriteService.logExercise` post-Test-#6) with
  /// legacy `'sets_detail'` fallback for pre-Test-#6 rows that may
  /// still exist in long-installed devices' Hive (or until the
  /// editLog migration in `WorkoutWriteService.editLog` line 643
  /// promotes them).
  ///
  /// Pre-fix this factory read only `log['sets_detail']`. Modern
  /// WriteService rows have `sets` (not `sets_detail`), so the per-set
  /// path was bypassed and the user fell back to the aggregate view
  /// with empty duration inputs. Same class as Bug 4c (6e1b45) — see
  /// `docs/diagnoses/2026-05-12-edit-log-sets-detail-legacy-e1f8a2.md`.
  factory EditLogExerciseRow.fromLog(
      String logId, Map<String, dynamic> log) {
    final name = (log['exercise_name'] as String?) ?? 'Exercise';
    final type = (log['logging_type'] as String?) ?? 'weight_reps';
    // Canonical `'sets'` first (post-Test-#6); legacy `'sets_detail'`
    // fallback for pre-Test-#6 rows.
    final setsListRaw = log['sets'] ?? log['sets_detail'];
    // Unit 7 / OI-50 — computed once, carried into BOTH branches.
    final hasAggregate = WorkoutReadService.hasAggregateSetCount(log);
    final hasAggregateDur =
        WorkoutReadService.aggregateDurationSeconds(log) != null;
    // Round-2 — did the ORIGINAL per-set entries carry any duration? If they
    // did, clearing them all is a deliberate user action and the save guard
    // must not resurrect the top-level aggregate behind their back.
    final hadPerSetDur = setsListRaw is List &&
        setsListRaw.whereType<Map>().any((s) =>
            (((s['duration_sec'] as num?)?.toInt() ??
                    (s['duration_seconds'] as num?)?.toInt() ??
                    0)) >
                0);
    final hasAggregateDist = WorkoutReadService.aggregateDistanceKm(log) > 0;
    final hadPerSetDist = setsListRaw is List &&
        setsListRaw
            .whereType<Map>()
            .any((s) => ((s['distance_km'] as num?)?.toDouble() ?? 0) > 0);

    // Check if per-set data exists and is a non-empty list
    if (setsListRaw is List && setsListRaw.isNotEmpty) {
      final setRows = setsListRaw
          .whereType<Map>()
          .map((s) => EditLogSetRow.fromSetDetail(
              Map<String, dynamic>.from(s),
              loggingType: type))
          .toList();

      if (setRows.isNotEmpty) {
        return EditLogExerciseRow._(
          logId: logId,
          exerciseName: name,
          loggingType: type,
          hasPerSetData: true,
          hasAggregateData: hasAggregate,
          hasAggregateDuration: hasAggregateDur,
          hadPerSetDuration: hadPerSetDur,
          hasAggregateDistance: hasAggregateDist,
          hadPerSetDistance: hadPerSetDist,
          setRows: setRows,
          // Aggregate controllers unused but need to be initialized
          setsCtrl: TextEditingController(),
          repsCtrl: TextEditingController(),
          weightCtrl: TextEditingController(),
          durationCtrl: TextEditingController(),
          distanceCtrl: TextEditingController(),
        );
      }
    }

    // Fallback: legacy aggregate view
    // Unit 7 / OI-50 — was `log['sets_completed']` alone, which is only
    // the LEGACY key. The restore writer (`sync/sync_workout.dart:762-763`)
    // stamps `set_number` and NEVER `sets_completed`, so every
    // cloud-restored aggregate row rendered a BLANK sets box while the
    // receipt — which already MAXed both keys — showed the real count.
    // Both surfaces now share one reader so they cannot disagree.
    final sets = WorkoutReadService.aggregateSetCount(log);
    final reps = (log['reps_completed'] as num?)?.toInt() ?? 0;
    final weight = (log['weight_kg'] as num?)?.toDouble() ?? 0;
    // Unit 7 / OI-50 — was `bestPerSetDuration`, which is a per-set MAX.
    // This box is the TOTAL: `save` writes it straight to top-level
    // `duration_seconds`, which the writer contract defines as the SUM
    // across sets. `bestPerSetDuration` gates its top-level fallback on
    // `setCount <= 1`, so on a restored MULTI-set timed row it returned 0
    // — the box rendered blank and saving then WIPED the real total to 0.
    final duration = WorkoutReadService.aggregateDurationSeconds(log) ?? 0;
    // OI-389: the reader, never a top-level read (gate
    // no_top_level_distance_km_reads_test).
    final distance = WorkoutReadService.aggregateDistanceKm(log);

    // OI-389 (D2): a cardio box holds decimal minutes, even under 60 s
    // (30 s → "0.5"); every other type keeps seconds. 3c-2c: weight and km
    // show at most 2 decimals; the stored values keep the rest.
    final initial = (
      sets: sets > 0 ? sets.toString() : '',
      reps: reps > 0 ? reps.toString() : '',
      weight: editLogDecimalPrefill(weight),
      duration: duration > 0
          ? (type == 'cardio'
              ? secondsToMinutesInput(duration)
              : duration.toString())
          : '',
      distance: asksMetres(type)
          ? metresBoxText(distance)
          : editLogDecimalPrefill(distance),
    );

    return EditLogExerciseRow._(
      logId: logId,
      exerciseName: name,
      loggingType: type,
      hasPerSetData: false,
      hasAggregateData: hasAggregate,
      hasAggregateDuration: hasAggregateDur,
      hadPerSetDuration: hadPerSetDur,
      hasAggregateDistance: hasAggregateDist,
      hadPerSetDistance: hadPerSetDist,
      setRows: [],
      setsCtrl: TextEditingController(text: initial.sets),
      repsCtrl: TextEditingController(text: initial.reps),
      weightCtrl: TextEditingController(text: initial.weight),
      durationCtrl: TextEditingController(text: initial.duration),
      distanceCtrl: TextEditingController(text: initial.distance),
      aggregateInitial: initial,
      aggregateStored: (
        sets: sets > 0 ? sets : 0,
        reps: reps > 0 ? reps : 0,
        weight: weight > 0 ? weight : 0.0,
        duration: duration > 0 ? duration : 0,
        distance: distance > 0 ? distance : 0.0,
      ),
    );
  }

  void dispose() {
    for (final sr in setRows) {
      sr.dispose();
    }
    setsCtrl.dispose();
    repsCtrl.dispose();
    weightCtrl.dispose();
    durationCtrl.dispose();
    distanceCtrl.dispose();
  }
}

/// The `editLog` update map one sheet row stands for (OI-389 U7), extracted
/// pure so it is testable without mounting the sheet. `errorCode` is set
/// (and `updates` must not be written), in this order:
/// - [kMinutesFormatCode]: a CHANGED cardio minutes box does not parse, or
///   rounds to 0 s (saving it as 0 would erase the set's minutes);
/// - [kNumberUnreadableCode]: any other CHANGED box is not a number (a lone
///   `.`, a `-5` left by a deletion; 3c-2c, 5c9e1a: it saved as 0, the set
///   map dropped it, and the sheet said "Workout log updated");
/// - [kRepsAboveMaxCode]: a CHANGED per-set reps box of a rep-counting type
///   is above [kLogRepsMax] ([repsAboveCeiling], the live path's rule);
/// - [kWeightAboveMaxCode]: a CHANGED per-set weight box of a weight-carrying
///   type is above [kLogWeightMaxKg] ([weightAboveCeiling], OI-604), per
///   set or on an aggregate row;
/// - [kSetsAboveMaxCode]: a CHANGED aggregate Sets box is above [kLogSetsMax].
/// An UNCHANGED box (text equal to the text it opened with) writes its stored
/// value, so a legacy blank, a reps above 60, or a 22.679 kg shown as "22.68"
/// never blocks or changes a save of another field.
@visibleForTesting
({Map<String, dynamic> updates, String? errorCode}) editSheetUpdatesFor(
    EditLogExerciseRow row) {
  final updates = <String, dynamic>{};
  final isCardio = row.loggingType == 'cardio';

  /// A cardio minutes box → seconds (D2). `null` with [bad] set: text that
  /// is not a number ("12.5.", "."), or a positive value that rounds to 0 s.
  /// A deliberate "0" still parses to 0 and clears the duration.
  var bad = false;
  int minutesBox(String text) {
    final t = text.trim();
    if (t.isEmpty) return 0;
    final minutes = double.tryParse(t);
    final secs = cardioMinutesToSeconds(t);
    if (minutes == null || secs == null || (minutes > 0 && secs < 1)) {
      bad = true;
      return 0;
    }
    return secs;
  }

  // 3c-2c: one box's value. Unchanged → the stored value; changed → the
  // shared parser (`parseNumberInput`), blank = 0, unreadable flags the row.
  var unreadable = false;
  var repsHigh = false;
  var weightHigh = false;
  var setsHigh = false;
  double box(TextEditingController c, String initial, num stored) {
    if (c.text == initial) return stored.toDouble();
    final t = c.text.trim();
    if (t.isEmpty) return 0;
    final v = parseNumberInput(t);
    if (v == null) {
      unreadable = true;
      return 0;
    }
    return v;
  }

  int wholeBox(TextEditingController c, String initial, int stored) =>
      box(c, initial, stored).round();
  int durationBox(TextEditingController c, String initial, int stored) {
    if (c.text == initial) return stored;
    return isCardio ? minutesBox(c.text) : wholeBox(c, initial, stored);
  }

  /// The km of a distance box: a carry's holds metres (OI-760).
  double distanceBox(TextEditingController c, String initial, double stored) {
    if (c.text == initial) return stored;
    final v = box(c, initial, stored);
    return asksMetres(row.loggingType) ? v / 1000 : v;
  }

  if (row.hasPerSetData) {
    // ── Per-set data path: recompute aggregates from individual sets ──
    final setsDetail = <Map<String, dynamic>>[];
    double maxWeight = 0;
    int totalReps = 0;
    int totalDuration = 0;
    double totalDistance = 0;
    double volumeKg = 0;
    int bestSingleSetReps = 0;
    int bestSingleSetDuration = 0;

    for (int i = 0; i < row.setRows.length; i++) {
      final setRow = row.setRows[i];
      final init = setRow.initial;
      final stored = setRow.stored;
      final reps = wholeBox(setRow.repsCtrl, init.reps, stored.reps);
      if (setRow.repsCtrl.text != init.reps &&
          repsAboveCeiling(setRow.repsCtrl.text, row.loggingType)) {
        repsHigh = true;
      }
      final weight = box(setRow.weightCtrl, init.weight, stored.weight);
      if (setRow.weightCtrl.text != init.weight &&
          weightAboveCeiling(weight, row.loggingType)) {
        weightHigh = true;
      }
      final duration =
          durationBox(setRow.durationCtrl, init.duration, stored.duration);
      final distance =
          distanceBox(setRow.distanceCtrl, init.distance, stored.distance);

      final setMap = <String, dynamic>{
        'set_number': i + 1,
      };
      if (weight > 0) setMap['weight_kg'] = weight;
      if (reps > 0) setMap['reps'] = reps;
      if (duration > 0) setMap['duration_seconds'] = duration;
      if (distance > 0) setMap['distance_km'] = distance;

      setsDetail.add(setMap);

      // Aggregate
      if (weight > maxWeight) maxWeight = weight;
      totalReps += reps;
      totalDuration += duration;
      totalDistance += distance;
      volumeKg += weight * reps;
      if (reps > bestSingleSetReps) bestSingleSetReps = reps;
      if (duration > bestSingleSetDuration) {
        bestSingleSetDuration = duration;
      }
    }

    final sets = row.setRows.length;

    switch (row.loggingType) {
      case 'weight_reps':
        updates['sets_completed'] = sets;
        updates['reps_completed'] = totalReps;
        updates['weight_kg'] = maxWeight;
        updates['volume_kg'] = volumeKg;
        break;
      case 'bodyweight_reps':
        updates['sets_completed'] = sets;
        updates['reps_completed'] = totalReps;
        updates['volume_kg'] = 0.0;
        break;
      case 'weighted_bodyweight':
        updates['sets_completed'] = sets;
        updates['reps_completed'] = totalReps;
        updates['weight_kg'] = maxWeight;
        updates['volume_kg'] = volumeKg;
        break;
      case 'timed':
        updates['sets_completed'] = sets;
        updates['duration_seconds'] = totalDuration;
        updates['volume_kg'] = 0.0;
        break;
      case 'cardio':
        updates['duration_seconds'] = totalDuration;
        updates['distance_km'] = totalDistance;
        updates['volume_kg'] = 0.0;
        break;
      case 'distance':
        updates['distance_km'] = totalDistance;
        updates['weight_kg'] = maxWeight;
        updates['volume_kg'] = 0.0;
        break;
      default:
        updates['sets_completed'] = sets;
        updates['reps_completed'] = totalReps;
        updates['weight_kg'] = maxWeight;
        updates['volume_kg'] = volumeKg;
    }

    // Unit 7 / OI-50 round-1 F5 — a RESTORED row can carry `sets[]`
    // entries with no per-set durations alongside a real top-level
    // total (`sync_workout.dart:766` writes the aggregate; `:792`
    // only carries a per-set duration when the cloud row had one).
    // The computed total is then 0, and writing it over the
    // surviving aggregate is data loss — visibly so now that the
    // receipt renders that aggregate: the user would watch the
    // duration vanish the moment they saved an unrelated edit.
    // Round-2: `!row.hadPerSetDuration` is load-bearing. Without it a
    // row carrying BOTH per-set durations and a top-level total could
    // never be cleared — the user zeroes every box, this guard drops the
    // write, `editLog` merges (it does not replace), and the stale
    // top-level value is read back forever.
    if (totalDuration == 0 &&
        row.hasAggregateDuration &&
        !row.hadPerSetDuration) {
      updates.remove('duration_seconds');
    }

    // OI-389 U7 — the km twin of the duration guard above. The sum > 0 is
    // sent; a sum of 0 clears the total only when the ORIGINAL per-set
    // entries carried km (the user cleared them: null, so the cloud gets
    // NULL); otherwise (an F5 row whose sets lack km beside a top-level
    // total, or km never entered) the key is left out, so an unrelated save
    // of the day never erases a total and never writes 0.
    if (updates.containsKey('distance_km')) {
      if (totalDistance > 0) {
        updates['distance_km'] = totalDistance;
      } else if (row.hadPerSetDistance) {
        updates['distance_km'] = null;
      } else {
        updates.remove('distance_km');
      }
    }

    updates['sets_detail'] = setsDetail;
    updates['best_single_set_reps'] = bestSingleSetReps;
    updates['best_single_set_duration'] = bestSingleSetDuration;
  } else {
    // ── Legacy flattened path (old logs without sets_detail) ──
    final init = row.aggregateInitial;
    final stored = row.aggregateStored;
    final sets = wholeBox(row.setsCtrl, init.sets, stored.sets);
    final reps = wholeBox(row.repsCtrl, init.reps, stored.reps);
    final weight = box(row.weightCtrl, init.weight, stored.weight);
    // OI-604 (B-pass 337815f99 finding 1): the aggregate row's CHANGED
    // weight and Sets boxes take the same bounds as every other door. Total
    // Reps stays a day total (never refused), and an unchanged legacy value
    // never blocks a save.
    if (row.weightCtrl.text != init.weight &&
        weightAboveCeiling(weight, row.loggingType)) {
      weightHigh = true;
    }
    if (row.setsCtrl.text != init.sets &&
        logSetBoundsError(sets: sets) == kSetsTooManyMessage) {
      setsHigh = true;
    }
    final duration =
        durationBox(row.durationCtrl, init.duration, stored.duration);
    final distance =
        distanceBox(row.distanceCtrl, init.distance, stored.distance);

    switch (row.loggingType) {
      case 'weight_reps':
        updates['sets_completed'] = sets;
        updates['reps_completed'] = reps;
        updates['weight_kg'] = weight;
        updates['volume_kg'] = weight * reps;
        break;
      case 'bodyweight_reps':
        updates['sets_completed'] = sets;
        updates['reps_completed'] = reps;
        updates['volume_kg'] = 0.0;
        break;
      case 'weighted_bodyweight':
        updates['sets_completed'] = sets;
        updates['reps_completed'] = reps;
        updates['weight_kg'] = weight;
        updates['volume_kg'] = weight * reps;
        break;
      case 'timed':
        updates['sets_completed'] = sets;
        updates['duration_seconds'] = duration;
        updates['volume_kg'] = 0.0;
        break;
      case 'cardio':
        updates['duration_seconds'] = duration;
        updates['distance_km'] = distance;
        updates['volume_kg'] = 0.0;
        break;
      case 'distance':
        updates['distance_km'] = distance;
        updates['weight_kg'] = weight;
        updates['volume_kg'] = 0.0;
        break;
      default:
        updates['sets_completed'] = sets;
        updates['reps_completed'] = reps;
        updates['weight_kg'] = weight;
        updates['volume_kg'] = weight * reps;
    }

    // Unit 7 / OI-50 — never stamp a fabricated `sets_completed: 0`
    // over a count that was simply ABSENT. `hasAggregateData` is
    // false only when the row carried no set-count signal at all;
    // combined with a still-blank box that means "unknown", not
    // "zero". A user who deliberately types 0 leaves the text
    // non-empty, so an explicit zero is still written.
    if (!row.hasAggregateData && row.setsCtrl.text.trim().isEmpty) {
      updates.remove('sets_completed');
    }
    if (!row.hasAggregateDuration &&
        row.durationCtrl.text.trim().isEmpty) {
      updates.remove('duration_seconds');
    }
    // OI-389 U7 — the km box follows its duration twin's blank-text rule:
    // blank on a row that never had a km → left out; an explicit 0, or a box
    // that was prefilled with a km and then emptied → null (cleared).
    if (updates.containsKey('distance_km')) {
      final blank = row.distanceCtrl.text.trim().isEmpty;
      if (distance > 0) {
        updates['distance_km'] = distance;
      } else if (blank && !row.hasAggregateDistance) {
        updates.remove('distance_km');
      } else {
        updates['distance_km'] = null;
      }
    }
    // NOTE (round-1 F5, scoped deliberately): `reps_completed`,
    // `weight_kg` and `distance_km` are still written as 0 from an
    // empty box on a row that never carried them. That is cosmetic,
    // not data loss — unlike sets and duration, no OTHER key holds a
    // surviving value for them (nothing reads a second source), so a
    // fabricated 0 destroys nothing. Guarding sets + duration is the
    // proportionate fix; widening to all five would add three more
    // flags for no behavioural gain.
  }
  if (bad) return (updates: updates, errorCode: kMinutesFormatCode);
  if (unreadable) return (updates: updates, errorCode: kNumberUnreadableCode);
  if (repsHigh) return (updates: updates, errorCode: kRepsAboveMaxCode);
  if (weightHigh) return (updates: updates, errorCode: kWeightAboveMaxCode);
  if (setsHigh) return (updates: updates, errorCode: kSetsAboveMaxCode);
  return (updates: updates, errorCode: null);
}
