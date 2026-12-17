// B1 (ai-coach-ux-tool-integrity spec 2026-09-18) — structured capture for
// "Log my workout". Replaces the /LOG text-prefill that made the model
// interrogate the user for exercises/sets/reps.
//
// Reads today's scheduled exercises, prefills sets/reps/weight from the plan
// prescription (suggested_weight), and on confirm submits one `log_set`
// ToolIntent per exercise through PendingToolIntentsNotifier — the SAME
// confirm plumbing the model's tool calls use, so completion derivation
// (_maybeCompleteScheduledDay), provider invalidation and sync all run
// through ToolDispatcher.execute unchanged. Zero Gemini tokens:
// deterministic, works offline.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/hive_service.dart';
import '../../../core/services/workout_write_service.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/spacing.dart';
import '../../../core/theme/typography.dart';
import '../../../core/utils/ist_date.dart';
import '../../../core/utils/weight_text.dart';
import '../../../shared/widgets/wardroom/ward_button.dart';
import '../../../shared/widgets/wardroom/ward_number_input.dart';
import '../../train/services/log_exercise_logic.dart'
    show logSetBoundsError, logSetTypeFieldError, planRepsPrefill;
import '../models/tool_intent.dart';
import '../providers/pending_tool_intents_provider.dart';
import '../services/tool_dispatcher.dart' show coachExerciseNameForId;

/// One capture row: a scheduled exercise plus the controllers for its sets.
class _ExerciseCapture {
  final String exerciseId;
  final String name;

  /// OI-693: the name the dispatcher will log this row under and the
  /// library's logging type for it, read once when the sheet loads (null: the
  /// library does not know the name, or could not be read; a rep row).
  final String logName;
  final String? libraryType;
  final TextEditingController sets;

  /// The middle box: reps, or SECONDS for a [isTimed] row.
  final TextEditingController reps;
  final TextEditingController weight;

  _ExerciseCapture({
    required this.exerciseId,
    required this.name,
    required this.logName,
    required this.libraryType,
    required String? planSets,
    required String? planReps,
    required String? planWeight,
  })  : sets = TextEditingController(text: planSets ?? ''),
        reps = TextEditingController(text: planReps ?? ''),
        weight = TextEditingController(text: planWeight ?? '');

  /// A library `timed` exercise (a plank, a hold): logged by seconds. Its
  /// reps were stored as an empty set before OI-693.
  bool get isTimed => libraryType == 'timed';

  /// The kg typed; a blank box on a timed row is 0 (the writer keeps no
  /// weight for a timed set, so the row does not ask for one).
  double? get _weightValue {
    final t = weight.text.trim();
    if (t.isEmpty && isTimed) return 0;
    return double.tryParse(t);
  }

  bool get isComplete {
    final setsTxt = sets.text.trim();
    final repsTxt = reps.text.trim();
    final weightTxt = weight.text.trim();
    if (isTimed) {
      // Seconds above 0: a typed 0 is an incomplete row, like a blank one,
      // so the sheet never confirms a log the dispatcher has nothing to store
      // for.
      return int.tryParse(setsTxt) != null &&
          (int.tryParse(repsTxt) ?? 0) > 0 &&
          _weightValue != null;
    }
    if (setsTxt.isEmpty || repsTxt.isEmpty || weightTxt.isEmpty) return false;
    // Review round 1 (e8f4a3) finding 9 — parse validity: garbage like
    // 'abc' must DISABLE confirm, not coerce to 0.0 / 0 / 1 at dispatch.
    return double.tryParse(weightTxt) != null &&
        int.tryParse(repsTxt) != null &&
        int.tryParse(setsTxt) != null;
  }

  /// OI-604: the app's one logging rule ([logSetBoundsError]) over this row,
  /// with a NULL type, exactly as the dispatcher's `_executeLogSet` runs it,
  /// so the sheet never confirms what the dispatcher then refuses. Null while
  /// a box is empty or unparsable (that row is incomplete, not out of range).
  String? get boundsError {
    if (!isComplete) return null;
    final value = int.parse(reps.text.trim());
    final bounds = logSetBoundsError(
      weightKg: _weightValue,
      reps: isTimed ? null : value,
      durationSec: isTimed ? value : null,
      sets: int.parse(sets.text.trim()),
      loggingType: null,
    );
    // OI-693: the dispatcher's type-field check, on the same name and type.
    return bounds ??
        logSetTypeFieldError(
          name: logName,
          // As the dispatcher: the library's type, else today's stored row's.
          type: libraryType ??
              WorkoutWriteService.knownLoggingTypeOf(logName, nowWall()),
          reps: isTimed ? null : value,
          durationSec: isTimed ? value : null,
        );
  }

  /// The `log_set` payload of this row: a rep row's is key for key what it
  /// always was; a timed row sends its seconds and `reps: 0`.
  Map<String, dynamic> payload(String dateKey) => {
        'exerciseId': exerciseId,
        'weightKg': _weightValue ?? 0.0,
        'reps': isTimed ? 0 : (int.tryParse(reps.text.trim()) ?? 0),
        'sets': int.tryParse(sets.text.trim()) ?? 1,
        if (isTimed) 'durationSeconds': int.tryParse(reps.text.trim()) ?? 0,
        'date': dateKey,
      };

  String get previewSummary => isTimed
      ? 'Log $name — ${sets.text.trim()}×${reps.text.trim()}s'
      : 'Log $name — ${sets.text.trim()}×${reps.text.trim()} '
          '@ ${weight.text.trim()}kg';

  void dispose() {
    sets.dispose();
    reps.dispose();
    weight.dispose();
  }
}

/// Shows the log-workout capture sheet. [ref] comes from the coach screen's
/// ConsumerState (the composer), so intents land in the SAME
/// PendingToolIntentsNotifier the chat thread renders.
Future<void> showLogWorkoutSheet(BuildContext context, WidgetRef ref) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppColors.bg,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (_) => const LogWorkoutSheet(),
  );
}

class LogWorkoutSheet extends ConsumerStatefulWidget {
  const LogWorkoutSheet({super.key});

  @override
  ConsumerState<LogWorkoutSheet> createState() => _LogWorkoutSheetState();
}

class _LogWorkoutSheetState extends ConsumerState<LogWorkoutSheet> {
  List<_ExerciseCapture> _captures = const [];
  bool _loaded = false;
  // OI-228 (Bug A) — distinguishes "nothing scheduled today" from "today's
  // workout is scheduled but already completed" so _buildEmpty() doesn't
  // show the same "NO WORKOUT SCHEDULED" copy for both. Only set when the
  // schedule row's status is 'completed'; other terminal statuses (e.g.
  // 'moved') still fall through to the generic empty state below.
  bool _alreadyCompleted = false;
  // e8f4a3 B-pass P3c — double-tap latch: the button stays live until the
  // route finishes popping, and intent ids embed millisecondsSinceEpoch, so
  // a second tap lands a NEW id that addIntents' id-dedup and the
  // dispatcher's dispatched_at marker both miss (duplicate log_set
  // dispatch). First confirm wins; every later call is a no-op.
  bool _submitted = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final todayKey = istDateStr(nowWall());
    final raw = HiveService.instance.workoutBox.get('schedule_$todayKey');
    if (raw is! Map) {
      setState(() => _loaded = true);
      return;
    }
    final row = Map<String, dynamic>.from(raw);
    final status = row['status']?.toString();
    // Terminal/completed rows are not loggable from here (a 'moved' row's
    // workout lives on another date; a completed day is already done).
    if (status != null && status != 'planned') {
      setState(() {
        _alreadyCompleted = status == 'completed';
        _loaded = true;
      });
      return;
    }
    final exercisesRaw = row['exercises'];
    final exercises = exercisesRaw is List ? exercisesRaw : const [];
    final captures = <_ExerciseCapture>[];
    for (final ex in exercises) {
      if (ex is! Map) continue;
      final m = Map<String, dynamic>.from(ex);
      final name = (m['exercise_name'] as String?) ?? '';
      if (name.isEmpty) continue;
      final exerciseId = (m['exercise_id'] as String?) ?? name;
      final (logName, libraryType) = _logNameAndType(exerciseId);
      captures.add(_ExerciseCapture(
        exerciseId: exerciseId,
        name: name,
        logName: logName,
        libraryType: libraryType,
        planSets: planSetsText(m['sets']),
        // A timed row's box holds SECONDS: plan text such as "30-60 sec"
        // would prefill 21 through the reps range rule, so it starts blank.
        planReps: libraryType == 'timed' ? null : planRepsText(m['reps']),
        planWeight: planWeightText(m['suggested_weight']),
      ));
    }
    setState(() {
      _captures = captures;
      _loaded = true;
    });
  }

  /// OI-693: the name the dispatcher logs [exerciseId] under
  /// (`coachExerciseNameForId(id) ?? id`) and the library's type for it. Any
  /// failure to read the boxes (not open, no session) is "no type": the row
  /// is then the rep row it always was.
  static (String, String?) _logNameAndType(String exerciseId) {
    try {
      final logName = coachExerciseNameForId(exerciseId) ?? exerciseId;
      return (logName, WorkoutWriteService.libraryLoggingTypeOf(logName));
    } catch (_) {
      return (exerciseId, null);
    }
  }

  @override
  void dispose() {
    for (final c in _captures) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _allComplete =>
      _captures.isNotEmpty && _captures.every((c) => c.isComplete);

  /// OI-604: the first row the logging rule refuses, worded with its name.
  String? get _firstBoundsError {
    for (final c in _captures) {
      final e = c.boundsError;
      if (e != null) return '${c.name}: $e';
    }
    return null;
  }

  void _confirm() {
    if (_submitted) return; // e8f4a3 B-pass P3c double-tap latch
    if (!_allComplete) return;
    if (_firstBoundsError != null) return;
    _submitted = true;
    final dateKey = istDateStr(nowWall());
    final now = DateTime.now();
    final intents = <ToolIntent>[];
    for (var i = 0; i < _captures.length; i++) {
      final c = _captures[i];
      intents.add(ToolIntent(
        id: 'sheet_log_${now.millisecondsSinceEpoch}_$i',
        type: 'log_set',
        payload: c.payload(dateKey),
        confirmationClass: ConfirmationClass.trivial,
        previewSummary: c.previewSummary,
        createdAt: now,
      ));
    }
    ref.read(pendingToolIntentsProvider.notifier).addIntents(intents);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.gutter,
          14,
          AppSpacing.gutter,
          18 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: !_loaded
            ? const SizedBox(
                height: 120,
                child: Center(child: CircularProgressIndicator()))
            : _captures.isEmpty
                ? _buildEmpty()
                : _buildForm(context),
      ),
    );
  }

  Widget _buildEmpty() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 24),
        Text(
          _alreadyCompleted
              ? 'WORKOUT ALREADY LOGGED'
              : 'NO WORKOUT SCHEDULED TODAY',
          style: AppTypography.mono.copyWith(
            fontSize: 11,
            letterSpacing: 2,
            fontWeight: FontWeight.w800,
            color: AppColors.accent,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 10),
        Text(
          _alreadyCompleted
              ? "Today's workout is already logged. Head to Train to review it."
              : 'Log anything you did from the Train screen — or ask the '
                  'coach for a travel workout.',
          style: AppTypography.bodyS.copyWith(color: AppColors.textMute),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 18),
        WardButton(
          label: 'CLOSE',
          variant: WardButtonVariant.outline,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }

  Widget _buildForm(BuildContext context) {
    final boundsError = _firstBoundsError;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.border,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'LOG TODAY\'S WORKOUT',
          style: AppTypography.mono.copyWith(
            fontSize: 11,
            letterSpacing: 2,
            fontWeight: FontWeight.w800,
            color: AppColors.accent,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Prefilled from your plan. Confirm logs every exercise.',
          style: AppTypography.bodyS.copyWith(color: AppColors.textMute),
        ),
        const SizedBox(height: 12),
        Flexible(
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: _captures.length,
            separatorBuilder: (ctx2, i2) => const SizedBox(height: 10),
            itemBuilder: (ctx, i) => _buildRow(_captures[i]),
          ),
        ),
        const SizedBox(height: 14),
        if (boundsError != null) ...[
          Text(
            boundsError,
            key: const Key('log_workout_sheet_bounds_error'),
            style: AppTypography.bodyS.copyWith(color: AppColors.red),
          ),
          const SizedBox(height: 8),
        ],
        WardButton(
          label: 'LOG WORKOUT',
          onPressed: _allComplete && boundsError == null ? _confirm : null,
        ),
      ],
    );
  }

  Widget _buildRow(_ExerciseCapture c) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.line2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(c.name,
              style: AppTypography.body
                  .copyWith(fontSize: 13, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Row(
            children: [
              _field(c, 'SETS', c.sets, 64, ints: 2, decimals: 0),
              const SizedBox(width: 8),
              c.isTimed
                  ? _field(c, 'SEC', c.reps, 76, ints: 5, decimals: 0)
                  : _field(c, 'REPS', c.reps, 64, ints: 3, decimals: 0),
              const SizedBox(width: 8),
              Expanded(
                  child: _field(c, 'KG', c.weight, null,
                      ints: 4,
                      decimals: 2,
                      last: identical(c, _captures.last))),
            ],
          ),
        ],
      ),
    );
  }

  /// One number box on the shared field (number-field 3c-1): SETS 2.0,
  /// REPS 3.0 (a field width only, not a coach rule), KG 4.2; Next moves
  /// along the row and on to the next row, the last row's KG says Done.
  Widget _field(
      _ExerciseCapture c, String label, TextEditingController ctrl,
      double? width,
      {required int ints, required int decimals, bool last = false}) {
    final field = WardNumberInput(
      controller: ctrl,
      maxIntDigits: ints,
      maxDecimals: decimals,
      last: last,
      onChanged: (_) => setState(() {}),
      style: AppTypography.body.copyWith(fontSize: 13),
      decoration: InputDecoration(
        isDense: true,
        labelText: label,
        labelStyle: AppTypography.bodyS
            .copyWith(fontSize: 10, color: AppColors.textMute),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: AppColors.line2),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: AppColors.accent),
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      ),
    );
    if (width == null) return field;
    return SizedBox(width: width, child: field);
  }
}

// ── Plan prefills (number-field 3c-0, diagnose 7b3d9e) ─────────────────────
// The schedule row's exercises are written by `PlannedExercise.toMap`
// (`lib/shared/repositories/plan_engine/models.dart`): `reps` is TEXT
// (`"8-12"`, `"10"`, `"AMRAP"`), `sets` an int, `suggested_weight` a double.
// Each reader takes a number OR text and never throws, so no row shape can
// crash the sheet (it threw `String is not a subtype of num?` on every
// planned day).

/// The SETS prefill: a whole number, or null.
@visibleForTesting
String? planSetsText(Object? v) {
  if (v is num) return v.round().toString();
  if (v is String) return int.tryParse(v.trim())?.toString();
  return null;
}

/// The REPS prefill: the plan text through the Train card's own rule
/// ([planRepsPrefill]); null (a blank box) for text that is not a number.
@visibleForTesting
String? planRepsText(Object? v) {
  if (v is num) return v.round().toString();
  if (v is String) return planRepsPrefill(v)?.toString();
  return null;
}

/// The KG prefill: the app's weight text (no float noise), or null.
@visibleForTesting
String? planWeightText(Object? v) {
  final w = v is num ? v.toDouble() : (v is String ? double.tryParse(v.trim()) : null);
  if (w == null || !w.isFinite || w <= 0) return null;
  return formatWeightDisplayValue(w);
}

