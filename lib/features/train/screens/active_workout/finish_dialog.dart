part of 'screen.dart';

// ── Finish + Cancel Dialogs ──────────────────────────────────────

/// Coach workout parity 1c (C6, founder F3/F4): the line under a blocked
/// FINISH (nothing new to save), chosen over the LIVE exercise list:
/// - every live exercise is chat-done: everything is already logged in chat;
/// - some live slot has a chat entry (done or re-opened) but not every slot
///   is chat-done: no new sets this session (the mixed-day line);
/// - no live slot has a chat entry: today's zero-set line.
/// COMPLETE stays disabled in all three (OI-361).
String finishBlockedLine(ActiveWorkoutData data) {
  final n = data.exercises.length;
  var allChatDone = n > 0;
  var anyChatEntry = false;
  for (var i = 0; i < n; i++) {
    if (!data.isChatLoggedDone(i)) allChatDone = false;
    if (data.isChatLogged(i)) anyChatEntry = true;
  }
  if (allChatDone) return WardroomCopy.activeFinishAllLoggedInChat;
  if (anyChatEntry) return WardroomCopy.activeFinishNoNewSets;
  return WardroomCopy.activeFinishZeroSetBlocked;
}

/// The workout duration the finish dialog's two boxes hold, in seconds, or
/// null while they do not hold one: a box is empty or not a whole number, or
/// the seconds are above 59 (number-field 3c-2b, d6c2f4). Nothing is clamped:
/// the old dialog saved a pasted `90` seconds as 59, `-5` as 0 and an empty
/// box as the timer's value, without saying so.
int? finishDurationSeconds(String minutesText, String secondsText) {
  final m = int.tryParse(minutesText.trim());
  final s = int.tryParse(secondsText.trim());
  if (m == null || s == null || m < 0 || s < 0 || s > 59) return null;
  return m * 60 + s;
}

/// The one way a workout completes, from the dialog and from the finish panel
/// (finish_dock.dart). Returns false, after [close], when nothing happens: the
/// live state has nothing to save, a save already runs, or ([requireReady], the
/// panel) something is no longer logged.
///
/// The caller's state is a snapshot, so the live one is read again before any
/// side effect: a state that lost its last saveable set never clears the coach
/// snapshot or the UNDO toast for a completion the notifier then refuses (flip
/// R7-05), and the surface closes rather than keep a COMPLETE that does nothing
/// (B-pass finding 7). [onSaving] gets the running save, which is not awaited.
bool _submitFinish(
  WidgetRef ref, {
  required int duration,
  required VoidCallback close,
  VoidCallback? onComplete,
  void Function(Future<void> save)? onSaving,
  bool requireReady = false,
}) {
  final live = ref.read(activeWorkoutProvider);
  final notifier = ref.read(activeWorkoutProvider.notifier);
  if (!live.isSaved &&
      (!live.hasSaveableSet ||
          notifier.isCompleting ||
          (requireReady && !finishReady(live)))) {
    close();
    return false;
  }
  // Apply the duration the boxes hold, exactly as typed.
  notifier.setElapsedSeconds(duration);
  // A7: clear mid-workout state immediately on completion so the AI coach
  // snapshot reflects null (session over) right away.
  ActiveWorkoutPersistence.clearState();
  onComplete?.call();
  close();
  final save = notifier.completeWorkout();
  onSaving?.call(save);
  return true;
}

/// DURATION with its MIN and SEC boxes and, while they hold no duration, the
/// line that says so. The host owns the controllers and rebuilds [onChanged].
class _FinishDurationBoxes extends StatelessWidget {
  const _FinishDurationBoxes({
    required this.minCtrl,
    required this.secCtrl,
    required this.onChanged,
  });

  final TextEditingController minCtrl;
  final TextEditingController secCtrl;
  final VoidCallback onChanged;

  InputDecoration get _boxDecoration => InputDecoration(
        filled: true,
        fillColor: AppColors.bgRaise,
        // Horizontal 4, not 8 (3c-2b, plan fold P2-7): three digits of
        // Fraunces at 22 px measure 40 px at w600 (digit advances 937..1350
        // of 2000 em, letter spacing -1.5), exactly the 40 px an 8 px pad
        // left in the 56 px box; 4 leaves 48. The box stays 56 so U-D5 holds.
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.sharp),
          borderSide: const BorderSide(color: AppColors.line2),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.sharp),
          borderSide: const BorderSide(color: AppColors.line2),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.sharp),
          borderSide: const BorderSide(color: AppColors.accent, width: 1.5),
        ),
      );

  Widget _box(TextEditingController c,
          {required int ints, required bool last}) =>
      SizedBox(
        width: 56,
        child: WardNumberInput(
          controller: c,
          maxIntDigits: ints,
          maxDecimals: 0,
          last: last,
          onChanged: (_) => onChanged(),
          textAlign: TextAlign.center,
          style: AppTypography.numeric.copyWith(
            fontSize: 22,
            color: AppColors.accent,
          ),
          decoration: _boxDecoration,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final duration = finishDurationSeconds(minCtrl.text, secCtrl.text);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'DURATION',
          style: AppTypography.mono.copyWith(
            color: AppColors.textMute,
            letterSpacing: 2,
          ),
        ),
        const SizedBox(height: 6),
        // A Wrap, not a Row: at 320 dp or a large font the fixed 56 px
        // fields + label overflowed (flip R4B-05). spacing 0: the `:` padding
        // and the SizedBox(8) are the gaps, so it lays out like the Row
        // until the Row would overflow.
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: 6,
          children: [
            // Minutes field: whole minutes, up to 999 typed (a longer
            // timer value stays editable by the old-text rule).
            _box(minCtrl, ints: 3, last: false),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                ':',
                style: AppTypography.numeric.copyWith(
                  fontSize: 22,
                  color: AppColors.textDim,
                ),
              ),
            ),
            // Seconds field: 0..59, anything else disables COMPLETE.
            _box(secCtrl, ints: 2, last: true),
            const SizedBox(width: 8),
            Text(
              'MIN : SEC',
              key: const Key('finish_duration_label'),
              style: AppTypography.monoXs.copyWith(
                color: duration == null ? AppColors.warn : AppColors.textDim,
                letterSpacing: 1.5,
              ),
            ),
          ],
        ),
        // Why COMPLETE is disabled, in words (not colour alone).
        if (duration == null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              kFinishDurationInvalidMessage,
              key: const Key('finish_duration_error'),
              style: AppTypography.bodySm.copyWith(color: AppColors.warn),
            ),
          ),
      ],
    );
  }
}

/// [onComplete] runs in the COMPLETE handler, before the dialog closes and the
/// (un-awaited) save starts: the screen clears its UNDO toast there (batch 2).
///
/// [logMode] (flag `enable_log_exercise_button`): the count is the WORKING sets
/// the save writes, and the guard lines name what will not be saved
/// (docs/plans/log-exercise-flip.md §3). Both modes: with nothing to save,
/// COMPLETE is disabled (OI-361, §3b).
void _showFinishDialog(
    BuildContext context, WidgetRef ref, ActiveWorkoutData data,
    {bool logMode = false,
    VoidCallback? onComplete,
    void Function(Future<void> save)? onSaving}) {
  showDialog(
    context: context,
    builder: (ctx) => _FinishDurationDialog(
      ref: ref,
      data: data,
      logMode: logMode,
      onComplete: onComplete,
      onSaving: onSaving,
    ),
  );
}

/// The finish dialog's body (3c-2b): it owns the MIN and SEC controllers,
/// disposes them in its own [State.dispose] (never after the `showDialog`
/// future, which completes while the exit transition still shows the boxes),
/// and rebuilds per keystroke so COMPLETE is disabled while the duration is
/// not one ([finishDurationSeconds] null).
class _FinishDurationDialog extends StatefulWidget {
  const _FinishDurationDialog({
    required this.ref,
    required this.data,
    required this.logMode,
    required this.onComplete,
    this.onSaving,
  });

  final WidgetRef ref;
  final ActiveWorkoutData data;
  final bool logMode;
  final VoidCallback? onComplete;
  final void Function(Future<void> save)? onSaving;

  @override
  State<_FinishDurationDialog> createState() => _FinishDurationDialogState();
}

class _FinishDurationDialogState extends State<_FinishDurationDialog> {
  // Pre-fill with the duration so far — user can edit before confirming.
  late final int _start =
      widget.logMode ? finishSeconds(widget.data) : widget.data.elapsedSeconds;
  late final TextEditingController minCtrl =
      TextEditingController(text: '${_start ~/ 60}');
  late final TextEditingController secCtrl = TextEditingController(
      text: (_start % 60).toString().padLeft(2, '0'));

  @override
  void dispose() {
    minCtrl.dispose();
    secCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final ref = widget.ref;
    final logMode = widget.logMode;
    final blocked = !data.isSaved && !data.hasSaveableSet;
    final duration = finishDurationSeconds(minCtrl.text, secCtrl.text);
    final disabled = blocked || duration == null;
    return AlertDialog(
      // OFF stays non-scrolling (byte-identical) unless the block line or
      // the duration line is shown: at 320 dp, a large font and the keyboard
      // up it can overflow (flip R7-01; 3c-2b).
      scrollable: logMode || blocked || duration == null,
      backgroundColor: AppColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.card),
        side: const BorderSide(color: AppColors.line2),
      ),
      title: Text(
        'Complete Workout?',
        style: AppTypography.h2.copyWith(fontSize: 18),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ..._finishSummaryLines(data, logMode: logMode, blocked: blocked),
          const SizedBox(height: 14),
          _FinishDurationBoxes(
            minCtrl: minCtrl,
            secCtrl: secCtrl,
            onChanged: () => setState(() {}),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            'CONTINUE',
            style: AppTypography.mono.copyWith(
              fontSize: 11,
              color: AppColors.textDim,
              letterSpacing: 2,
            ),
          ),
        ),
        TextButton(
          // OI-361: nothing to save, nothing to complete. Cancel stays on the
          // screen; the line above says how out. 3c-2b: a duration the boxes
          // do not hold disables it too (never clamped, never the timer's).
          onPressed: disabled
              ? null
              : () => _submitFinish(
                    ref,
                    duration: duration,
                    close: () => Navigator.of(context).pop(),
                    onComplete: widget.onComplete,
                    onSaving: widget.onSaving,
                  ),
          child: Text(
            'COMPLETE',
            style: AppTypography.mono.copyWith(
              fontSize: 11,
              color: disabled ? AppColors.textMute : AppColors.accent,
              letterSpacing: 2,
            ),
          ),
        ),
      ],
    );
  }
}

/// The count line and, in LOG mode, the guard lines (flip §3); the zero-set
/// block line in both modes (OI-361), above the re-opened / typed lines.
/// Guard lines have no maxLines: the dialog scrolls in LOG mode and when
/// blocked, and `capNames` caps the length.
List<Widget> _finishSummaryLines(ActiveWorkoutData data,
    {required bool logMode, required bool blocked}) {
  Widget line(String text, Color color) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(text, style: AppTypography.bodySm.copyWith(color: color)),
      );
  final blockedLine = line(finishBlockedLine(data), AppColors.warn);
  if (!logMode) {
    return [
      Text(
        '${data.completedSets}/${data.totalSets} sets logged',
        style: AppTypography.bodySm.copyWith(color: AppColors.textDim),
      ),
      if (blocked) blockedLine,
    ];
  }
  final counts = workingSetCounts(data);
  final lines = <Widget>[
    Text(
      WardroomCopy.activeFinishCountTemplate
          .replaceAll('{saved}', '${counts.saved}')
          .replaceAll('{total}', '${counts.total}'),
      style: AppTypography.bodySm.copyWith(color: AppColors.textDim),
    ),
  ];
  if (blocked) lines.add(blockedLine);
  final guard = finishGuard(data);
  if (guard.reopenedUnsaved.isNotEmpty) {
    lines.add(line(
        WardroomCopy.activeFinishReopenedTemplate
            .replaceAll('{names}', capNames(guard.reopenedUnsaved)),
        AppColors.warn));
  }
  if (guard.typedUnsaved.isNotEmpty) {
    lines.add(line(
        WardroomCopy.activeFinishTypedTemplate
            .replaceAll('{names}', capNames(guard.typedUnsaved)),
        AppColors.warn));
  }
  // Blocked: the re-opened / typed lines still say what is pending; the
  // skip and partial lists add nothing when nothing saves (flip R7-04).
  if (blocked) return lines;
  if (guard.skipped.isNotEmpty) {
    lines.add(line(
        WardroomCopy.activeFinishSkippedTemplate
            .replaceAll('{names}', capNames(guard.skipped)),
        AppColors.textDim));
  }
  if (guard.partial.isNotEmpty) {
    lines.add(line(
        WardroomCopy.activeFinishPartialTemplate.replaceAll(
            '{items}',
            capNames([
              for (final p in guard.partial)
                WardroomCopy.activeFinishPartialItemTemplate
                    .replaceAll('{name}', p.name)
                    .replaceAll('{saved}', '${p.saved}')
                    .replaceAll('{working}', '${p.working}'),
            ])),
        AppColors.textDim));
  }
  return lines;
}

void _showCancelDialog(BuildContext context, WidgetRef ref) {
  showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.card),
        side: const BorderSide(color: AppColors.line2),
      ),
      title: Text(
        'Cancel Workout?',
        style: AppTypography.h2.copyWith(fontSize: 18),
      ),
      content: Text(
        'All progress will be lost.',
        style: AppTypography.bodySm.copyWith(color: AppColors.textDim),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(
            'KEEP GOING',
            style: AppTypography.mono.copyWith(
              fontSize: 11,
              color: AppColors.textDim,
              letterSpacing: 2,
            ),
          ),
        ),
        TextButton(
          onPressed: () {
            // A7: clear mid-workout state immediately on abandonment.
            ActiveWorkoutPersistence.clearState();
            Navigator.of(ctx).pop();
            ref.read(activeWorkoutProvider.notifier).cancelWorkout();
            context.go('/train');
          },
          child: Text(
            'CANCEL',
            style: AppTypography.mono.copyWith(
              fontSize: 11,
              color: AppColors.bad,
              letterSpacing: 2,
            ),
          ),
        ),
      ],
    ),
  );
}
