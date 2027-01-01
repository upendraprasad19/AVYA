import 'dart:async';
import 'dart:math' as math;

import 'package:icanbefitter/shared/widgets/sheet_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/copy/first_week_copy.dart';
import 'package:icanbefitter/core/services/exercise_media/exercise_media.dart';
import 'package:icanbefitter/core/services/first_week_store.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/unfinished_workout_store.dart';
import 'package:icanbefitter/core/copy/unfinished_workout_copy.dart';
import 'package:icanbefitter/core/services/workout_schedule_read_service.dart';
import 'package:icanbefitter/core/copy/set_log_copy.dart';
import 'package:icanbefitter/core/copy/wardroom_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/utils/assisted_lift.dart';
import 'package:icanbefitter/core/utils/count_label.dart';
import 'package:icanbefitter/core/utils/exercise_name_identity.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/text_room.dart';
import 'package:icanbefitter/core/utils/weight_text.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/exercise_words.dart';
import 'package:icanbefitter/shared/repositories/exercise_repository.dart';
import 'package:icanbefitter/shared/widgets/exercise_plate/exercise_cues.dart';
import 'package:icanbefitter/shared/widgets/exercise_plate/exercise_media_resolver.dart';
import 'package:icanbefitter/shared/widgets/exercise_plate/exercise_plate_sheet.dart';
import 'package:icanbefitter/shared/widgets/exercise_plate/exercise_plate_thumb.dart';
import 'package:icanbefitter/shared/widgets/exercise_plate/plate_flags.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';
import '../../providers/finish_rank_provider.dart';
import '../../providers/next_card_provider.dart';
import '../../providers/train_provider.dart';
import '../../services/active_workout_persistence.dart';
import '../../services/finish_pr_lines.dart';
import '../../services/finish_summary.dart';
import '../../services/chat_logged_exercises.dart';
import '../../services/exercise_move_logic.dart';
import '../../services/log_exercise_flags.dart';
import '../../services/log_exercise_logic.dart';
import '../../services/move_mode_controller.dart';
import '../../services/picker_narrowing.dart';
import '../../services/swap_move_hint.dart';
import '../../widgets/picker_others_heading.dart';
import '../../../home/providers/device_pr_flags_provider.dart';
import '../../../home/providers/home_provider.dart';
import '../../../home/widgets/weekly_calendar.dart';
import '../../../profile/providers/profile_provider.dart' show userProfileProvider;
import '../../widgets/create_custom_exercise_sheet.dart';
import '../../widgets/finish_medal.dart';
import '../../widgets/log_undo_toast.dart';
import '../../widgets/next_workout_card.dart';
import '../../widgets/rank_streak_row.dart';
import '../../providers/week_offer_provider.dart';
import '../../widgets/week_offer_card.dart';
import '../../widgets/exercise_swap_sheet.dart';
import '../../widgets/set_input_row.dart';
import '../../widgets/workout_receipt_card.dart';
import '../../widgets/workout_receipt_sheet.dart';
import 'exercise_entry_handle.dart';
import 'exercise_header_tile.dart';
import 'exercise_media_viewer.dart';
import 'exercise_last_try_lines.dart';

// ⑦ OI-89 seams 6 + 8: the swap sheet and the exercise picker are `part of`
// this library, so their equipment imports must live here.
import 'package:icanbefitter/shared/repositories/picker_rows.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/training_history_analyzer.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/finisher_safety.dart';

part 'coaching_content_panel.dart';
part 'completion_sheet.dart';
part 'exercise_card.dart';
part 'exercise_picker_sheet.dart';
part 'finish_dialog.dart';
part 'finish_dock.dart';
part 'header.dart';
part 'overload_indicator.dart';
part 'swap_sheets.dart';
part 'warmup_cooldown_section.dart';

/// Active Workout screen — live logging UI driven by `logging_type`.
///
/// C3 (tech-debt audit 2026-05-20): originally a 2430-line monolith. Split
/// into sibling part files under `active_workout/` to keep this screen
/// under 800 lines without breaking the existing private widget contracts
/// (`_ExerciseCard`, `_OverloadIndicator`, `_ExercisePickerSheet`,
/// `_WarmupCooldownSection`). Part files share the library's private scope
/// so the underscore-private widgets keep their names + visibility.
class ActiveWorkoutScreen extends ConsumerStatefulWidget {
  const ActiveWorkoutScreen({super.key});

  @override
  ConsumerState<ActiveWorkoutScreen> createState() =>
      _ActiveWorkoutScreenState();
}

class _ActiveWorkoutScreenState extends ConsumerState<ActiveWorkoutScreen>
    with WidgetsBindingObserver {
  final ScrollController _scrollController = ScrollController();
  /// Keyed by exercise NAME so the GlobalKey follows the exercise across
  /// index changes (e.g. after another exercise is removed).
  final Map<String, GlobalKey> _exerciseKeys = {};
  bool _hasShownWarmUpHint = false;

  /// Bug #15b — Index of the user-focused (manually expanded) exercise card.
  /// `null` = no manual override → fall back to "first non-done" computed in
  /// [_effectiveFocusedIndex]. When the focused exercise becomes done, the
  /// fallback automatically advances to the next non-done exercise.
  int? _focusedExerciseIndex;

  /// Obs 1 (2026-09-21, diagnose swap-undo-snackbar-completion-dismiss) — the
  /// swap-undo SnackBar is shown via `ScaffoldMessenger.of(context)` from
  /// `_openCreateAndAutoSwap` (swap_sheets.dart), a top-level function that
  /// does not otherwise outlive the sheet it's called from. Captured here so
  /// BOTH exit paths below can dismiss the SAME messenger instance: the
  /// immediate completion listener (screen stays mounted, only its build
  /// output changes) and dispose() (the backstop for every path that DOES
  /// unmount the screen — cancel dialog's context.go, system back-gesture —
  /// without needing to enumerate each one).
  ScaffoldMessengerState? _swapUndoMessenger;

  /// One LOG per exercise (flag `enable_log_exercise_button`): the LOG
  /// decision + input guard live HERE, not on a card — the guard must protect
  /// the NEXT card's button, which belongs to a different State. Monotonic
  /// clock: `nowWall()` is frozen under the dev clock override.
  final Stopwatch _logClock = Stopwatch()..start();
  late final LogExerciseController _logController =
      LogExerciseController(clock: () => _logClock.elapsed);

  /// Batch 2 UNDO toast (docs/plans/log-exercise-batch2.md §5.1): an in-tree
  /// overlay, never a SnackBar, so it cannot outlive this screen. The latest
  /// LOG wins; the Timer clears only its own generation.
  LogUndoRecord? _logUndo;
  int _logUndoGeneration = 0;
  Timer? _logUndoTimer;

  /// ⇄ swap / ⇅ move (docs/plans/active-workout-swap-move.md): which exercise
  /// is moving, its UNDO, and the once-per-account first-use hint. Every
  /// decision lives in the controller; this State only wires it.
  /// First month 4: a new account finds out here how a set is logged.
  late final bool _newHere = FirstWeekStore.enabled &&
      inFirstWeek(FirstWeekStore.instance.marks, istTodayStr());
  bool _helpOpen = false;

  late final MoveModeController _move =
      MoveModeController(hintSeen: swapMoveHintSeen());
  Timer? _justMovedTimer;
  String? _justMovedName;

  /// Finish panel (finish_dock.dart): open under the list, waiting to open, or
  /// off the screen while a save runs or a set's keyboard is up.
  bool _finishPanelOpen = false;
  Timer? _finishPanelTimer;
  bool _finishSaving = false;
  bool _keyboardForSetBox = false;
  final FocusNode _finishDockFocus =
      FocusNode(debugLabel: 'finish dock', skipTraversal: true);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    FocusManager.instance.addListener(_updateKeyboardOwner);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(activeWorkoutProvider.notifier)
        ..restoreDraft()
        ..ensureRunning();
    });
  }

  @override
  void didChangeMetrics() => _updateKeyboardOwner();

  static bool _isTextFocus(FocusNode? node) =>
      node?.context?.findAncestorWidgetOfExactType<EditableText>() != null;

  /// Whose keyboard is up: a set's box hides the dock, the panel's own boxes do
  /// not. The inset comes from the View: the tab shell's Scaffold takes it out
  /// of the MediaQuery this screen sees. No text focus with the keyboard still
  /// up means it is closing: the answer stays.
  void _updateKeyboardOwner() {
    if (!mounted) return;
    final bool next;
    if (View.of(context).viewInsets.bottom <= 0 || _finishDockFocus.hasFocus) {
      next = false;
    } else if (_isTextFocus(FocusManager.instance.primaryFocus)) {
      next = true;
    } else {
      return;
    }
    if (next != _keyboardForSetBox) setState(() => _keyboardForSetBox = next);
  }

  /// Everything logged: the panel opens after [kFinishPanelDelay], and the
  /// keyboard of "type the weight, tap LOG" closes so it can be seen. Something
  /// no longer logged: it closes. Runs in the provider listener: the change
  /// itself rebuilds the screen, so no setState here.
  void _onFinishReadyChanged(ActiveWorkoutData? previous, ActiveWorkoutData next) {
    if (!LogExerciseFlags.logExerciseButtonEnabled) return;
    final was = previous != null && finishReady(previous);
    final ready = finishReady(next);
    if (ready == was) return;
    _finishPanelTimer?.cancel();
    if (!ready) {
      _finishPanelOpen = false;
      return;
    }
    final focus = FocusManager.instance.primaryFocus;
    if (_isTextFocus(focus)) focus!.unfocus();
    _finishPanelTimer = Timer(kFinishPanelDelay, () {
      if (mounted) setState(() => _finishPanelOpen = true);
    });
  }

  void _setFinishPanel(bool open) {
    _finishPanelTimer?.cancel();
    if (mounted) setState(() => _finishPanelOpen = open);
  }

  /// The fixed FINISH: the panel when everything is logged, else the dialog,
  /// which names what is not.
  void _onFixedFinish() {
    final data = ref.read(activeWorkoutProvider);
    if (finishReady(data)) {
      _setFinishPanel(true);
    } else {
      _openFinishDialog(data, logMode: true);
    }
  }

  void _openFinishDialog(ActiveWorkoutData data, {required bool logMode}) =>
      _showFinishDialog(context, ref, data,
          logMode: logMode,
          onComplete: _clearLogUndo,
          onSaving: _trackFinishSave);

  void _onPanelComplete(int duration) => _submitFinish(
        ref,
        duration: duration,
        requireReady: true,
        close: () => _setFinishPanel(false),
        onComplete: _clearLogUndo,
        onSaving: _trackFinishSave,
      );

  /// No FINISH while a save runs; after a failed one it comes back.
  void _trackFinishSave(Future<void> save) {
    if (!mounted) {
      unawaited(save);
      return;
    }
    setState(() => _finishSaving = true);
    unawaited(save.whenComplete(() {
      if (mounted) setState(() => _finishSaving = false);
    }));
  }

  /// + ADD EXERCISE on the panel: the list may stand anywhere, so the new card
  /// is brought into view.
  Future<void> _addExerciseFromPanel() async {
    final before = ref.read(activeWorkoutProvider).exercises.length;
    await _showExercisePickerSheet(context, ref);
    if (!mounted) return;
    final after = ref.read(activeWorkoutProvider).exercises.length;
    if (after <= before) return;
    setState(() => _focusedExerciseIndex = null);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || !_scrollController.hasClients) return;
    await _scrollController.animateTo(
      _scrollController.position.maxScrollExtent,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
    if (mounted) _scrollToExercise(after - 1);
  }

  /// The list with the finish dock under it. LOG mode: the SAME shape whether
  /// or not the dock shows, so the list keeps its State. OFF: the bare list.
  Widget _withFinishDock(bool logMode, ActiveWorkoutData data,
      {required Widget child}) {
    if (!logMode) return child;
    final show = data.everythingLoggedOnce &&
        !data.isSaved &&
        !_finishSaving &&
        !_move.active &&
        !data.isSupersetGroupMode;
    return LayoutBuilder(
      builder: (context, box) => Column(
        children: [
          Expanded(child: child),
          if (show)
            Offstage(
              offstage: _keyboardForSetBox,
              child: Focus(
                focusNode: _finishDockFocus,
                canRequestFocus: false,
                child: ExcludeFocus(
                  excluding: _keyboardForSetBox,
                  child: _finishPanelOpen
                      ? _FinishPanel(
                          // Another list, another last LOG: a removed or
                          // swapped exercise starts the boxes again.
                          key: ValueKey(
                              data.exercises.map((e) => e.name).join('|')),
                          data: data,
                          maxHeight: math.min(
                              MediaQuery.sizeOf(context).height * 0.5,
                              box.maxHeight * 0.7),
                          onComplete: _onPanelComplete,
                          onAddExercise: _addExerciseFromPanel,
                          onNotYet: () => _setFinishPanel(false),
                        )
                      : _FixedFinishButton(onPressed: _onFixedFinish),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// The hint is retired on the first icon tap, "Got it", or the first
  /// checked set after it showed; persisted once per account.
  void _dismissHintAndPersist() {
    if (_move.dismissHint()) unawaited(markSwapMoveHintSeen());
  }

  /// ⇅ on a card: start moving it, or stop on the card already moving.
  void _onMoveTap(int exIdx) {
    _dismissHintAndPersist();
    setState(() => _move.enter(ref.read(activeWorkoutProvider), exIdx));
  }

  /// Place the moving exercise at [target] (session-only), then offer UNDO.
  void _completeMove(int target) {
    final notifier = ref.read(activeWorkoutProvider.notifier);
    final p = _move.place(ref.read(activeWorkoutProvider), target);
    if (p == null) {
      setState(() {});
      return;
    }
    final ok = notifier.applyExerciseMove(p.result);
    if (!ok) {
      // Saving, review mode, or a stale list: no move, no toast.
      setState(() {});
      return;
    }
    // Same event as the apply, so no frame can show a stale index-keyed swap
    // UNDO (swap_sheets.dart) or the warm-up toast against the new order.
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    setState(() {
      _focusedExerciseIndex = null; // indexes moved: auto-focus decides
      _justMovedName = p.exerciseName;
    });
    _clearLogUndo(); // the LOG undo record is index-keyed
    _justMovedTimer?.cancel();
    _justMovedTimer = Timer(const Duration(milliseconds: 1000), () {
      if (mounted) setState(() => _justMovedName = null);
    });
    _swapUndoMessenger = messenger;
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.card,
        duration: const Duration(seconds: 5),
        persist: false, // OI-676
        content: Text(
          WardroomCopy.activeMovedTemplate
              .replaceAll('{exercise}', p.exerciseName)
              .replaceAll('{n}', '${p.to + 1}'),
          style: AppTypography.bodySm,
        ),
        action: SnackBarAction(
          label: WardroomCopy.activeUndo,
          textColor: AppColors.accent,
          onPressed: () {
            if (!mounted) return;
            final r = _move.undo(ref.read(activeWorkoutProvider), p);
            if (r != null &&
                ref.read(activeWorkoutProvider.notifier).applyExerciseMove(r)) {
              _clearLogUndo();
              setState(() {
                // A move picked since holds an index the undo just shifted.
                _move.cancel();
                _focusedExerciseIndex = null;
              });
            }
          },
        ),
      ),
    );
  }

  /// Applies the controller's outcome: clear the manual focus so the next
  /// non-done exercise expands, and reveal a superset partner.
  LogOutcomeKind _onLogExercise(int exIdx, Set<int> setIdxs) {
    final before = ref.read(activeWorkoutProvider);
    final outcome = _logController.log(
      exerciseIndex: exIdx,
      setIndexes: setIdxs,
      logSets: ref.read(activeWorkoutProvider.notifier).logSets,
      readState: () => ref.read(activeWorkoutProvider),
    );
    if (outcome.clearFocus) {
      setState(() {
        _focusedExerciseIndex = null;
      });
    }
    final partner = outcome.revealPartner;
    if (partner != null) {
      Future.delayed(const Duration(milliseconds: 200), () {
        if (mounted) _scrollToExercise(partner);
      });
    }
    if (outcome.kind == LogOutcomeKind.logged) _showLogUndo(exIdx, before);
    return outcome.kind;
  }

  void _showLogUndo(int exIdx, ActiveWorkoutData before) {
    final record = undoRecordFor(
      before: before,
      after: ref.read(activeWorkoutProvider),
      exerciseIndex: exIdx,
      shownAt: _logClock.elapsed,
      generation: ++_logUndoGeneration,
      // No toast while a save is running: its UNDO would do nothing.
      completing: ref.read(activeWorkoutProvider.notifier).isCompleting,
    );
    if (record == null) return;
    _logUndoTimer?.cancel();
    setState(() => _logUndo = record);
    _logUndoTimer = Timer(kLogUndoWindow, () {
      if (!mounted || _logUndo?.generation != record.generation) return;
      setState(() => _logUndo = null);
    });
  }

  void _clearLogUndo() {
    _logUndoTimer?.cancel();
    _logUndoTimer = null;
    if (_logUndo != null) setState(() => _logUndo = null);
  }

  void _onLogUndo() {
    final record = _logUndo;
    if (record == null) return;
    if (shouldIgnoreUndo(now: _logClock.elapsed, shownAt: record.shownAt)) {
      return;
    }
    _clearLogUndo();
    // The coach snapshot (ActiveWorkoutPersistence) is left as the LOG wrote
    // it: clearing it would tell the coach the session is over.
    final undone = ref.read(activeWorkoutProvider.notifier).unlogSets(
        record.exerciseIndex, record.setIndexes,
        exerciseName: record.exerciseName);
    if (undone) _focusExercise(record.exerciseIndex);
  }

  /// RE-OPEN (flip batch §1, founder "amend log"): a tap on LOGGED unchecks the
  /// exercise through the controller (its guard ignores the "did it register?"
  /// second tap). Clears a toast for THIS exercise only, focuses the card and
  /// tells TalkBack. The coach snapshot is left as LOG wrote it (as UNDO).
  void _onReopenExercise(int exIdx) {
    final outcome = _logController.reopen(
      exerciseIndex: exIdx,
      readState: () => ref.read(activeWorkoutProvider),
      unlogSets: ref.read(activeWorkoutProvider.notifier).unlogSets,
      reopenChatLogged:
          ref.read(activeWorkoutProvider.notifier).reopenChatLogged,
    );
    if (outcome.kind != LogOutcomeKind.reopened) return;
    if (_logUndo?.exerciseIndex == exIdx) _clearLogUndo();
    _focusExercise(exIdx);
    final name = ref.read(activeWorkoutProvider).exercises[exIdx].name;
    unawaited(SemanticsService.sendAnnouncement(
      View.of(context),
      WardroomCopy.activeReopenedAnnouncementTemplate
          .replaceAll('{exercise}', name),
      TextDirection.ltr,
    ));
  }

  /// The exercise list with the UNDO toast over its top edge (LOG mode only).
  Widget _withLogUndoToast(bool logMode, ActiveWorkoutData data, Widget list) {
    final undo =
        logMode ? visibleUndoRecord(_logUndo, _logClock.elapsed, data) : null;
    return LogUndoToastHost(
      enabled: logMode,
      list: list,
      toast: undo == null
          ? null
          : LogUndoToast(text: logToastText(undo, data), onUndo: _onLogUndo),
    );
  }

  void _dismissSwapUndoSnackBar() {
    _swapUndoMessenger?.hideCurrentSnackBar();
    _swapUndoMessenger = null;
  }

  @override
  void dispose() {
    _scrollController.dispose();
    // Backstop for the swap-undo snackbar: covers every exit path that
    // unmounts this screen (cancel dialog's context.go, back-gesture pop)
    // without needing to name each one individually.
    _dismissSwapUndoSnackBar();
    _logUndoTimer?.cancel();
    _justMovedTimer?.cancel();
    _finishPanelTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    FocusManager.instance.removeListener(_updateKeyboardOwner);
    _finishDockFocus.dispose();
    // A7: clear mid-workout snapshot on any screen exit (back-button, system
    // nav, or auto-dismiss). Completion/cancellation paths also call this
    // explicitly so the AI coach sees null state immediately rather than
    // waiting for the next app lifecycle event.
    ActiveWorkoutPersistence.clearState();
    super.dispose();
  }

  /// Bug #15b — Resolves which exercise card should be expanded right now.
  /// Manual focus wins unconditionally (including Done exercises, so the user
  /// can tap back to review/edit logged values). When no manual override is
  /// set we fall back to the first non-done exercise from the start of the
  /// list (NOT from focused+1) so that any earlier skipped exercise gets
  /// surfaced again on completion.
  int _effectiveFocusedIndex(ActiveWorkoutData data) {
    final manual = _focusedExerciseIndex;
    if (manual != null &&
        manual >= 0 &&
        manual < data.exercises.length) {
      return manual;
    }
    for (int i = 0; i < data.exercises.length; i++) {
      if (!data.isExerciseDone(i)) return i;
    }
    // All exercises complete — keep the last card expanded so the screen
    // never has zero expanded cards.
    return data.exercises.isEmpty ? 0 : data.exercises.length - 1;
  }

  /// Bug #15b — Whether the card at [exIdx] should render its set inputs.
  /// Returns `true` for the focused exercise AND for any superset partner of
  /// the focused exercise (so paired members expand together).
  bool _isExerciseExpanded(int exIdx, ActiveWorkoutData data) {
    // Move mode shows headers only; the focus is kept, so leaving the mode
    // without a move re-opens the same card.
    if (_move.active) return false;
    if (exIdx < 0 || exIdx >= data.exercises.length) return false;
    final focused = _effectiveFocusedIndex(data);
    if (exIdx == focused) return true;
    final myGroup = data.exercises[exIdx].supersetGroup;
    if (myGroup == null) return false;
    if (focused < 0 || focused >= data.exercises.length) return false;
    final focusedGroup = data.exercises[focused].supersetGroup;
    return focusedGroup != null && focusedGroup == myGroup;
  }

  /// Bug #15b — Handler for tap-to-focus on a card header. Sets the manual
  /// override and triggers a rebuild so the previously focused card collapses
  /// and the tapped one expands.
  void _focusExercise(int exIdx) {
    setState(() {
      _focusedExerciseIndex = exIdx;
    });
    // Smoothly bring the freshly focused card into view.
    Future.delayed(const Duration(milliseconds: 60), () {
      if (mounted) _scrollToExercise(exIdx);
    });
  }

  /// Scroll to the exercise at [exerciseIndex] with animation.
  void _scrollToExercise(int exerciseIndex) {
    final exercises = ref.read(activeWorkoutProvider).exercises;
    if (exerciseIndex < 0 || exerciseIndex >= exercises.length) return;
    final key = _exerciseKeys[exercises[exerciseIndex].name];
    if (key?.currentContext != null) {
      Scrollable.ensureVisible(
        key!.currentContext!,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeInOut,
        alignment: 0.1,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(activeWorkoutProvider);
    ref.watch(restTimerProvider);

    // Obs 1 — completion doesn't unmount this screen (build() just switches
    // to _buildCompleteScreen below), so dispose() never fires here. Dismiss
    // the swap-undo snackbar immediately on the false->true transition
    // instead of leaving it to linger until its own 5s timer elapses.
    ref.listen<ActiveWorkoutData>(activeWorkoutProvider, (previous, next) {
      if (next.isComplete && previous?.isComplete != true) {
        _dismissSwapUndoSnackBar();
        _move.cancel();
        _logUndoTimer?.cancel();
        _logUndo = null;
      }
      _onFinishReadyChanged(previous, next);
    });

    // No workout started
    if (data.workoutDay == null) {
      final missed = UnfinishedWorkoutStore.missedDay();
      return Scaffold(
        backgroundColor: AppColors.bg,
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.screenPadding),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.fitness_center,
                      color: AppColors.textGhost, size: 48),
                  const SizedBox(height: 12),
                  Text(
                    // Open past its last three hours: say why it ended.
                    missed == null
                        ? 'No workout in progress'
                        : missedWorkoutLine(missed, today: istTodayStr()),
                    textAlign: TextAlign.center,
                    style:
                        AppTypography.body.copyWith(color: AppColors.textDim),
                  ),
                  const SizedBox(height: 16),
                  WardButton(
                    label: 'GO TO TRAINING',
                    onPressed: () {
                      if (Navigator.canPop(context)) {
                        context.pop();
                      } else {
                        context.go('/train');
                      }
                    },
                    fullWidth: false,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    // Workout complete
    if (data.isComplete) {
      return _buildCompleteScreen(context, ref, data);
    }

    // Read ONCE per build and passed down, so it cannot change between a
    // card's didUpdateWidget and its build within one frame.
    final logMode = LogExerciseFlags.logExerciseButtonEnabled;
    final allLogged = logMode && allExercisesLogged(data);
    final finishFixed =
        logMode && !data.isSaved && data.everythingLoggedOnce;
    // LOG mode counts what the save writes, warm-ups out of the total too
    // (flip §3); the per-set path keeps its own getters.
    final counts = logMode ? workingSetCounts(data) : null;
    final progress =
        counts != null ? workingProgress(counts) : data.progressPercent;
    final pctInt = (progress * 100).round();

    // The first checked set after the hint showed retires it (once).
    if (_move.shouldDismissHintOnData(data)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(_dismissHintAndPersist);
      });
    }
    final showHint = _move.showHint(data);
    final movingIndex = _move.sourceIndex;

    // System back leaves move mode before it leaves the screen. The header's
    // back arrow (context.pop) bypasses this and simply ends the screen.
    return PopScope(
      canPop: !_move.active,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(_move.cancel);
      },
      child: Scaffold(
      backgroundColor: AppColors.bg,
      body: Stack(
        children: [
          Column(
            children: [
              // Header
              _buildHeader(context, data, counts: counts),

              // Progress bar
              _buildProgressBar(progress, pctInt),

              // ⑦(b) session detraining resume banner — shown when a gap cut is
              // active (sessionDetrainingFactor < 1.0). Non-shaming re-entry copy:
              // explains the lighter prefill without quantifying the break.
              if (data.sessionDetrainingFactor < 1.0)
                Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  color: AppColors.accentSoft,
                  child: Row(
                    children: [
                      const Icon(Icons.restart_alt,
                          size: 14, color: AppColors.accent),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'WELCOME BACK — TODAY\'S WEIGHTS EASED SO YOU RAMP BACK UP SAFELY',
                          style: AppTypography.monoXs.copyWith(
                            color: AppColors.accent,
                            letterSpacing: 1.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              // Superset group mode floating chip
              if (data.isSupersetGroupMode)
                Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  color: AppColors.accentSoft,
                  child: Row(
                    children: [
                      const Icon(Icons.link,
                          size: 14, color: AppColors.accent),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'TAP ANOTHER EXERCISE TO CREATE SUPERSET',
                          style: AppTypography.monoXs.copyWith(
                            color: AppColors.accent,
                            letterSpacing: 1.5,
                          ),
                        ),
                      ),
                      GestureDetector(
                        onTap: () => ref
                            .read(activeWorkoutProvider.notifier)
                            .cancelSupersetGrouping(),
                        child: const WardChip(
                          label: 'CANCEL',
                          tone: WardChipTone.bad,
                        ),
                      ),
                    ],
                  ),
                ),

              // Move mode bar: what to do next, and the way out.
              if (movingIndex != null && movingIndex < data.exercises.length)
                Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  color: AppColors.accentSoft,
                  child: Row(
                    children: [
                      const Icon(Icons.swap_vert,
                          size: 14, color: AppColors.accent),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          WardroomCopy.activeMoveBarTemplate.replaceAll(
                              '{exercise}',
                              data.exercises[movingIndex].name),
                          style: AppTypography.bodySm
                              .copyWith(color: AppColors.accent),
                        ),
                      ),
                      GestureDetector(
                        onTap: () => setState(_move.cancel),
                        child: const WardChip(
                          label: WardroomCopy.activeMoveCancel,
                          tone: WardChipTone.neutral,
                        ),
                      ),
                    ],
                  ),
                ),

              // Exercise cards list
              Expanded(
                child: _withFinishDock(logMode, data,
                    child: _withLogUndoToast(
                  logMode,
                  data,
                  ListView(
                  controller: _scrollController,
                  padding: const EdgeInsets.only(top: 6, bottom: 10),
                  children: [
                    // Warm-up section (collapsible)
                    if (data.workoutDay?.warmup.isNotEmpty == true)
                      _WarmupCooldownSection(
                        title: 'WARM-UP',
                        icon: Icons.local_fire_department_rounded,
                        color: AppColors.warn,
                        exercises: data.workoutDay!.warmup,
                        startedAt: data.sessionStartedAt,
                        initiallyExpanded: !data.isComplete,
                      ),

                    // First-use hint: its own list child AFTER the unkeyed
                    // warm-up section (inserting before it would recreate its
                    // State) and outside every card's keyed Column (removing
                    // it there would recreate the card and drop typed input).
                    if (showHint || _helpOpen)
                      _SwapMoveHint(
                        key: const ValueKey('swap_move_hint'),
                        howToLog: _newHere && logMode,
                        onDismiss: () => setState(() {
                          _helpOpen = false;
                          _dismissHintAndPersist();
                        }),
                      )
                    else if (_newHere && !data.isSaved)
                      Align(
                        key: const ValueKey('how_this_works'),
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: () => setState(() => _helpOpen = true),
                          child: Text(
                            FirstWeekCopy.howItWorks,
                            style: AppTypography.bodySm
                                .copyWith(color: AppColors.accent),
                          ),
                        ),
                      ),

                    ...data.exercises.asMap().entries.map((entry) {
                      final exIdx = entry.key;
                      final exercise = entry.value;
                      final isDone = data.isExerciseDone(exIdx);
                      // First non-done exercise is the active one
                      final isActive = !isDone &&
                          !data.exercises
                              .asMap()
                              .entries
                              .where((e) => e.key < exIdx)
                              .any((e) => !data.isExerciseDone(e.key));

                      // Bug #15b — Only the focused exercise (and any of its
                      // superset partners) renders set inputs. All others
                      // collapse to header-only with a chevron.
                      final isExpanded = _isExerciseExpanded(exIdx, data);

                      // Ensure a GlobalKey exists for this exercise (keyed by name)
                      _exerciseKeys.putIfAbsent(exercise.name, () => GlobalKey());

                      // Superset grouping visual logic
                      final supersetGroup = exercise.supersetGroup;
                      final isInSuperset = supersetGroup != null;
                      final isFirstInGroup = isInSuperset &&
                          (exIdx == 0 || data.exercises[exIdx - 1].supersetGroup != supersetGroup);
                      final isLastInGroup = isInSuperset &&
                          (exIdx == data.exercises.length - 1 ||
                              data.exercises[exIdx + 1].supersetGroup != supersetGroup);

                      // Build superset label between paired exercises
                      Widget? supersetLabel;
                      if (isInSuperset && !isFirstInGroup) {
                        final groupColor = ActiveWorkoutData.supersetColor(supersetGroup);
                        supersetLabel = Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 2),
                          child: Row(
                            children: [
                              const SizedBox(width: 4),
                              Container(
                                width: 3,
                                height: 12,
                                decoration: BoxDecoration(
                                  color: groupColor,
                                  borderRadius: BorderRadius.circular(1.5),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'SUPERSET',
                                style: AppTypography.monoXs.copyWith(
                                  fontSize: 8,
                                  color: groupColor.withValues(alpha: 0.8),
                                  letterSpacing: 1.8,
                                ),
                              ),
                            ],
                          ),
                        );
                      }

                      return Column(
                        key: _exerciseKeys[exercise.name],
                        children: [
                          ?supersetLabel,
                          _ExerciseCard(
                            exerciseIndex: exIdx,
                            exercise: exercise,
                            isDone: isDone,
                            isActive: isActive || exIdx == 0,
                            data: data,
                            supersetGroup: supersetGroup,
                            isFirstInSupersetGroup: isFirstInGroup,
                            isLastInSupersetGroup: isLastInGroup,
                            isInSupersetGroupMode: data.isSupersetGroupMode,
                            isGroupModeSource: data.supersetGroupingSourceIndex == exIdx,
                            isExpanded: isExpanded,
                            isFocused: exIdx == _effectiveFocusedIndex(data),
                            onFocus: () => _focusExercise(exIdx),
                            onLogExercise: logMode
                                ? (setIdxs) => _onLogExercise(exIdx, setIdxs)
                                : null,
                            onReopenExercise: logMode && !data.isSaved
                                ? () => _onReopenExercise(exIdx)
                                : null,
                            onKeepChatLogged: logMode && !data.isSaved
                                ? () => ref
                                    .read(activeWorkoutProvider.notifier)
                                    .keepChatLogged(exIdx, exercise.name)
                                : null,
                            onToggleSet: (setIdx) {
                              final wasChecked =
                                  data.isSetChecked(exIdx, setIdx);
                              ref
                                  .read(activeWorkoutProvider.notifier)
                                  .toggleSet(exIdx, setIdx);

                              // If checking (not unchecking) and the exercise
                              // just became Done, clear manual focus so
                              // auto-advance picks the next non-done exercise.
                              if (!wasChecked) {
                                final updatedData = ref.read(activeWorkoutProvider);
                                if (updatedData.isExerciseDone(exIdx)) {
                                  // Clear manual focus → auto-advance to next
                                  setState(() {
                                    _focusedExerciseIndex = null;
                                  });

                                  // Smart-scroll to superset partner if applicable
                                  if (isInSuperset) {
                                    final partners = updatedData.getSupersetPartners(exIdx);
                                    for (final partnerIdx in partners) {
                                      if (!updatedData.isExerciseDone(partnerIdx)) {
                                        Future.delayed(const Duration(milliseconds: 200), () {
                                          _scrollToExercise(partnerIdx);
                                        });
                                        return;
                                      }
                                    }
                                  }
                                }
                              }
                            },
                            onToggleWarmUp: (setIdx) {
                              ref.read(activeWorkoutProvider.notifier).toggleWarmUp(exIdx, setIdx);
                              // While a route covers the screen (the logging
                              // viewer) the hint would paint over it, unseen:
                              // neither show it nor consume it.
                              if (!_hasShownWarmUpHint &&
                                  ModalRoute.of(context)?.isCurrent != false) {
                                _hasShownWarmUpHint = true;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    backgroundColor: AppColors.card,
                                    behavior: SnackBarBehavior.floating,
                                    duration: const Duration(seconds: 3),
                                    shape: RoundedRectangleBorder(
                                      borderRadius:
                                          BorderRadius.circular(AppRadius.sharp),
                                      side: BorderSide(
                                          color: AppColors.warn
                                              .withValues(alpha: 0.3)),
                                    ),
                                    content: Text(
                                      'Warm-up set — not counted in volume',
                                      style: AppTypography.bodySm.copyWith(
                                        color: AppColors.warn,
                                      ),
                                    ),
                                  ),
                                );
                              }
                            },
                            onSwap: () {
                              _dismissHintAndPersist();
                              setState(_move.cancel);
                              _showSwapSheet(context, ref, exIdx, this);
                            },
                            moveModeActive: _move.active,
                            moveRole:
                                moveRoleFor(data, movingIndex, exIdx),
                            moveTargetAbove:
                                movingIndex != null && exIdx < movingIndex,
                            // No ⇅ in review mode, while saving, or while
                            // picking a superset partner.
                            canMove: hasMoveCandidates(data) &&
                                canMoveExercise(data, exIdx) &&
                                !data.isSupersetGroupMode &&
                                !data.isSaved &&
                                !ref
                                    .read(activeWorkoutProvider.notifier)
                                    .isCompleting,
                            onMove: () => _onMoveTap(exIdx),
                            onMoveHere: () => _completeMove(exIdx),
                            showHintRing: showHint && exIdx == 0,
                            justMoved: exercise.name == _justMovedName,
                            onLongPressHeader: () {
                              if (data.isSupersetGroupMode) {
                                ref.read(activeWorkoutProvider.notifier).pairSuperset(exIdx);
                              } else {
                                ref.read(activeWorkoutProvider.notifier).startSupersetGrouping(exIdx);
                              }
                            },
                          ),
                        ],
                      );
                    }),

                    // Unit 3C (OI-396): the cardio finisher, after the main lifts and before the cool-down. A
                    // checklist like the warm-up (never logged). Both sections are keyed so the cool-down keeps its
                    // state when the finisher appears or goes.
                    if (data.workoutDay?.finisher.isNotEmpty == true)
                      _WarmupCooldownSection(
                        key: const ValueKey('finisher_section'),
                        title: 'FINISHER',
                        icon: Icons.bolt_rounded,
                        color: AppColors.accentHi,
                        exercises: data.workoutDay!.finisher,
                        startedAt: data.sessionStartedAt,
                        initiallyExpanded: !data.isComplete,
                        trailingLabel: FinisherSafety.minutesLabel(data.workoutDay!.finisherSeconds),
                      ),

                    // Cool-down section (collapsible)
                    if (data.workoutDay?.cooldown.isNotEmpty == true)
                      _WarmupCooldownSection(
                        key: const ValueKey('cooldown_section'),
                        title: 'COOL-DOWN',
                        icon: Icons.air_rounded,
                        color: AppColors.info,
                        exercises: data.workoutDay!.cooldown,
                        startedAt: data.sessionStartedAt,
                        initiallyExpanded: false,
                      ),

                    // Add Exercise button — disabled in review mode (already saved)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 5),
                      child: Opacity(
                        opacity: data.isSaved ? 0.3 : 1.0,
                        child: WardButton(
                          label: WardroomCopy.activeAddExercise,
                          variant: WardButtonVariant.outline,
                          size: WardButtonSize.small,
                          onPressed: data.isSaved
                              ? null
                              : () =>
                                  _showExercisePickerSheet(context, ref),
                        ),
                      ),
                    ),

                    // Batch 2 last-exercise emphasis (LOG mode): FINISH is an
                    // outline until every exercise is logged, then gold with
                    // this line above it. OFF and review mode: as before.
                    if (allLogged && !finishFixed)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                        child: Text(
                          WardroomCopy.activeAllExercisesLogged,
                          textAlign: TextAlign.center,
                          style: AppTypography.bodySm
                              .copyWith(color: AppColors.accent),
                        ),
                      ),

                    // Finish Workout button; once saved (review mode) it returns
                    // to the finish screen (`completeWorkout` writes nothing).
                    // Once everything was logged it stands fixed under the list.
                    if (!finishFixed)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                        child: WardButton(
                          label: data.isSaved
                              ? '✓ SAVED · SEE SUMMARY'
                              : WardroomCopy.activeFinishButton,
                          variant: logMode && !data.isSaved && !allLogged
                              ? WardButtonVariant.outline
                              : WardButtonVariant.primary,
                          onPressed: data.isSaved
                              ? () => ref
                                  .read(activeWorkoutProvider.notifier)
                                  .completeWorkout()
                              : () => _openFinishDialog(data, logMode: logMode),
                        ),
                      ),

                    // Cancel button
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                      child: WardButton(
                        label: '✕ CANCEL',
                        variant: WardButtonVariant.danger,
                        size: WardButtonSize.small,
                        onPressed: () => _showCancelDialog(context, ref),
                      ),
                    ),
                  ],
                ),
                )),
              ),
            ],
          ),

          // Rest timer removed — users found the auto-popup disruptive.
          // Timer infrastructure kept in provider for future opt-in use.
        ],
      ),
      ),
    );
  }
}

/// First-use hint for the card header's ⇄ / ⇅ (shown once per account; the
/// matching gold ring sits on the first card's icons). Non-modal: no scrim,
/// never over the set inputs.
class _SwapMoveHint extends StatelessWidget {
  const _SwapMoveHint(
      {super.key, required this.onDismiss, this.howToLog = false});

  final bool howToLog;

  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final line = AppTypography.bodySm.copyWith(color: AppColors.textPrimary);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.cardHi,
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(color: AppColors.accent.withValues(alpha: 0.5)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      WardroomCopy.activeSwapMoveHintTitle,
                      style: AppTypography.monoXs.copyWith(
                        color: AppColors.accent,
                        letterSpacing: 1.5,
                      ),
                    ),
                    const SizedBox(height: 4),
                    if (howToLog) ...[
                      Text('✓  ${FirstWeekCopy.howToLog}', style: line),
                      const SizedBox(height: 2),
                    ],
                    Text('⇄  ${WardroomCopy.activeSwapMoveHintSwap}',
                        style: line),
                    const SizedBox(height: 2),
                    Text('⇅  ${WardroomCopy.activeSwapMoveHintMove}',
                        style: line),
                  ],
                ),
              ),
              TextButton(
                onPressed: onDismiss,
                child: Text(
                  WardroomCopy.activeSwapMoveHintDismiss,
                  style: AppTypography.bodySm
                      .copyWith(color: AppColors.accent),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
