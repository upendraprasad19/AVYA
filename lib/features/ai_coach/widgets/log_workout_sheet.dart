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

import '../../../core/copy/set_log_copy.dart'
    show kSetKmMaxMessage, kSetMinutesMaxMessage, kSetSecondsMaxMessage;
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
    show
        asksMetres,
        cardioMinutesToSeconds,
        distanceBoxKm,
        distanceMaxMessage,
        kEnterDistanceMessage,
        kEnterDurationMessage,
        logSetBoundsError,
        logSetTypeFieldError,
        planRepsPrefill;
import '../models/tool_intent.dart';
import '../providers/pending_tool_intents_provider.dart';
import '../services/tool_dispatcher.dart' show coachExerciseNameForId;
import 'tool_confirm_card.dart' show logSetCardSummary;

/// One number box of a row beside SETS: its label and the most digits it
/// takes, before and after the point. Train's own (`SetInputRow._limits`),
/// except REPS: this box has always taken three and says what is wrong with a
/// 100, Train's refuses the third digit.
enum _Box {
  reps('REPS', 3, 0),
  seconds('SEC', 5, 0),
  minutes('MIN', 3, 2),
  km('KM', 3, 2),
  metres('M', 6, 0),
  kg('KG', 4, 2);

  const _Box(this.label, this.ints, this.decimals);
  final String label;
  final int ints;
  final int decimals;
}

/// One capture row: a scheduled exercise plus the controllers for its sets.
class _ExerciseCapture {
  final String exerciseId;
  final String name;

  /// OI-693: the name the dispatcher will log this row under and the type
  /// that exercise has (`WorkoutWriteService.loggingTypeOf`: the library's,
  /// else the one its owner gave it), read once when the sheet loads (null:
  /// nobody knows the name, or the boxes could not be read).
  final String logName;
  final String? knownType;

  /// What this row asks for: the exercise's own type, else the one the plan's
  /// row carries, else a weight row. In this order, because the log is stored
  /// by the exercise's type (`WorkoutWriteService.logExercise`). Train's card
  /// reads the plan's row alone; the two differ only on a day planned before
  /// its owner changed the exercise's type, or before OI-759.
  final String type;
  final TextEditingController sets = TextEditingController();
  final Map<_Box, TextEditingController> values = {};

  _ExerciseCapture({
    required this.exerciseId,
    required this.name,
    required this.logName,
    required this.knownType,
    required String? planType,
    required String? planSets,
    required String? planReps,
    required String? planWeight,
  }) : type = knownType ?? planType ?? 'weight_reps' {
    sets.text = planSets ?? '';
    for (final b in boxes) {
      values[b] = TextEditingController(
          text: switch (b) {
        _Box.reps => planReps,
        _Box.kg => planWeight,
        // Plan text such as "30-60 sec" or "20 min" is a range or a unit of
        // its own: a time or a distance is typed.
        _Box.seconds || _Box.minutes || _Box.km || _Box.metres => null,
      });
    }
  }

  /// OI-697: the boxes Train's card shows for this type
  /// (`SetInputRow._buildInputs`), so one exercise is asked the same thing in
  /// both places. Until then every row asked for reps and kg: a run had no
  /// place for its minutes, and a push-up stayed incomplete until somebody
  /// typed a 0 for its weight.
  List<_Box> get boxes => switch (type) {
        'bodyweight_reps' => const [_Box.reps],
        'timed' => const [_Box.seconds],
        'cardio' => const [_Box.minutes, _Box.km],
        'distance' => const [_Box.metres, _Box.kg],
        _ => const [_Box.reps, _Box.kg],
      };

  /// The box this type cannot do without; the other one may stay blank (Train
  /// takes a run without its km, a carry or a dip without its weight). A plain
  /// weight row needs both.
  bool _mayBeBlank(_Box b) =>
      (b == _Box.km && type == 'cardio') ||
      (b == _Box.kg && (type == 'distance' || type == 'weighted_bodyweight'));

  /// The number in [b]: null when the row has no such box or its text is not
  /// one. A blank box that may be blank is 0, and so is a lone dot in it, as in
  /// Train.
  double? _value(_Box b) {
    final t = values[b]?.text.trim();
    if (t == null) return null;
    if (t.isEmpty || t == '.') return _mayBeBlank(b) ? 0 : null;
    return double.tryParse(t);
  }

  int? get _sets => int.tryParse(sets.text.trim());
  int get _reps => _value(_Box.reps)?.toInt() ?? 0;
  double get _kg => _value(_Box.kg) ?? 0;

  /// Always km: a carry's box holds metres (OI-760).
  double get _km =>
      distanceBoxKm(
          type, values[asksMetres(type) ? _Box.metres : _Box.km]?.text ?? '') ??
      0;

  /// Whole seconds: typed as such, or minutes through Train's one parser.
  int get _seconds =>
      _value(_Box.seconds)?.toInt() ??
      cardioMinutesToSeconds(values[_Box.minutes]?.text ?? '') ??
      0;

  bool get isComplete {
    if (_sets == null || boxes.any((b) => _value(b) == null)) return false;
    // A typed 0 for the one thing a time or distance row is about is an
    // incomplete row, like a blank one, so the sheet never confirms a log the
    // dispatcher has nothing to store for. A 0 for reps is the rule's to refuse.
    return switch (type) {
      'timed' || 'cardio' => _seconds > 0,
      'distance' => _km > 0,
      _ => true,
    };
  }

  /// OI-604: the app's one logging rule ([logSetBoundsError]) over this row,
  /// with a NULL type, exactly as the dispatcher's `_executeLogSet` runs it,
  /// so the sheet never confirms what the dispatcher then refuses. Null while
  /// a box is empty or unparsable (that is seen), not for a typed 0 time or
  /// distance.
  String? get boundsError {
    if (!isComplete) {
      // Every box holds a number, so a 0 stands in the one the row is about:
      // Train's own words for it.
      if (_sets == null || boxes.any((b) => _value(b) == null)) return null;
      return type == 'distance' ? kEnterDistanceMessage : kEnterDurationMessage;
    }
    final int? reps = boxes.contains(_Box.reps) ? _reps : null;
    final int? seconds = _seconds > 0 ? _seconds : null;
    final bounds = logSetBoundsError(
      weightKg: _kg,
      reps: reps,
      durationSec: seconds,
      distanceKm: _km > 0 ? _km : null,
      sets: _sets,
      loggingType: null,
    );
    // The box holds MINUTES: Train's own sentence, not the 6-hour one.
    if (bounds == kSetSecondsMaxMessage && type == 'cardio') {
      return kSetMinutesMaxMessage;
    }
    if (bounds == kSetKmMaxMessage) return distanceMaxMessage(type);
    // OI-693: the dispatcher's type-field check, on the same name and type.
    return bounds ??
        logSetTypeFieldError(
          name: logName,
          // As the dispatcher: the exercise's type, else today's stored row's.
          type: knownType ??
              WorkoutWriteService.knownLoggingTypeOf(logName, nowWall()),
          reps: reps,
          durationSec: seconds,
        );
  }

  /// The `log_set` payload of this row: a rep row's is key for key what it
  /// always was; a time or a distance is sent beside `reps: 0`.
  Map<String, dynamic> payload(String dateKey) => {
        'exerciseId': exerciseId,
        'weightKg': _kg,
        'reps': _reps,
        'sets': _sets ?? 1,
        if (_seconds > 0) 'durationSeconds': _seconds,
        if (_km > 0) 'distanceKm': _km,
        // A name nobody knows any more (an own exercise deleted since the day
        // was planned): minutes alone would be stored as a timed hold.
        if (type == 'cardio' && knownType == null) 'loggingTypeHint': type,
        'date': dateKey,
      };

  void dispose() {
    sets.dispose();
    for (final c in values.values) {
      c.dispose();
    }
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
      final (logName, knownType) = _logNameAndType(exerciseId);
      captures.add(_ExerciseCapture(
        exerciseId: exerciseId,
        name: name,
        logName: logName,
        knownType: knownType,
        planType: switch (m['logging_type']) {
          final String s => s,
          _ => null,
        },
        planSets: planSetsText(m['sets']),
        planReps: planRepsText(m['reps']),
        planWeight: planWeightText(m['suggested_weight']),
      ));
    }
    setState(() {
      _captures = captures;
      _loaded = true;
    });
  }

  /// OI-693: the name the dispatcher logs [exerciseId] under
  /// (`coachExerciseNameForId(id) ?? id`) and that exercise's type. Any
  /// failure to read the boxes (not open, no session) is "no type": the row
  /// then goes by the plan's.
  static (String, String?) _logNameAndType(String exerciseId) {
    try {
      final logName = coachExerciseNameForId(exerciseId) ?? exerciseId;
      return (logName, WorkoutWriteService.loggingTypeOf(logName));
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
      final payload = c.payload(dateKey);
      intents.add(ToolIntent(
        id: 'sheet_log_${now.millisecondsSinceEpoch}_$i',
        type: 'log_set',
        payload: payload,
        confirmationClass: ConfirmationClass.trivial,
        // The confirm card's own line, for whoever reads the intent later.
        previewSummary: 'Log ${logSetCardSummary(c.name, payload)}',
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
              _field('SETS', c.sets, 64, ints: 2, decimals: 0),
              for (final b in c.boxes) ...[
                const SizedBox(width: 8),
                if (b == c.boxes.last)
                  Expanded(
                      child: _field(b.label, c.values[b]!, null,
                          ints: b.ints,
                          decimals: b.decimals,
                          last: identical(c, _captures.last)))
                else
                  _field(b.label, c.values[b]!, b == _Box.reps ? 64 : 76,
                      ints: b.ints, decimals: b.decimals),
              ],
            ],
          ),
        ],
      ),
    );
  }

  /// One number box on the shared field (number-field 3c-1): SETS 2.0, the
  /// others as [_Box] says (a field width only, not a coach rule); Next moves
  /// along the row and on to the next row, the last box of the last row says
  /// Done.
  Widget _field(String label, TextEditingController ctrl, double? width,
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

