// Home's question about a missed workout (first month 3a, plan
// docs/plans/2026-12-29-first-month-3a-missed-card.md).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show TextInputFormatter;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/copy/missed_question_copy.dart';
import 'package:icanbefitter/core/constants/equipment_defaults.dart';
import 'package:icanbefitter/core/copy/no_gym_copy.dart';
import 'package:icanbefitter/core/copy/sick_days_copy.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_result.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/services/missed_question_store.dart';
import 'package:icanbefitter/core/services/no_gym/no_gym_service.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_service.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_store.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/clock_text.dart';
import 'package:icanbefitter/core/utils/equipment_vocab.dart';
import 'package:icanbefitter/core/utils/injury_vocab.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show restoreCompletedTickProvider;
import 'package:icanbefitter/features/profile/providers/profile_provider.dart'
    show subscriptionInfoProvider, userProfileProvider;
import 'package:icanbefitter/features/profile/services/plan_change.dart';
import 'package:icanbefitter/features/profile/services/sore_part.dart';
import 'package:icanbefitter/features/profile/services/workout_reminder_reach.dart';
import 'package:icanbefitter/features/profile/services/workout_time_save.dart';
import 'package:icanbefitter/features/train/providers/day_swap_provider.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';
import 'package:icanbefitter/shared/widgets/workout_time_sheet.dart';

import '../providers/missed_question_provider.dart';
import '../services/missed_question.dart';
import 'sick_days_card.dart';

/// Nothing while there is nothing to ask. What was answered comes from the
/// store, so a closed app goes on where it was; only what is being typed or
/// chosen right now lives here.
class MissedQuestionCard extends ConsumerStatefulWidget {
  const MissedQuestionCard({super.key});

  @override
  ConsumerState<MissedQuestionCard> createState() => _MissedQuestionCardState();
}

class _MissedQuestionCardState extends ConsumerState<MissedQuestionCard> {
  late final AppLifecycleListener _lifecycle;
  final _note = TextEditingController();
  Timer? _evening;

  /// The day the fields below belong to.
  String? _day;
  bool _otherOpen = false;
  bool _sickOpen = false;
  bool _gymOpen = false;

  /// "Something hurts": where, and whether the longer list is open.
  bool _hurtOpen = false;
  bool _hurtElsewhere = false;
  String? _hurtPart;

  /// Days without a gym; `days` null is "from now on".
  ({int? days})? _gymFor;
  bool _timeSettled = false;
  bool _choosingTime = false;
  bool _busy = false;

  MissedQuestionStore get _store => MissedQuestionStore.instance;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _look);
    _armEvening();
    unawaited(_store.sync());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _evening?.cancel();
    _note.dispose();
    super.dispose();
  }

  void _look() {
    if (!mounted) return;
    ref.invalidate(missedQuestionProvider);
    _armEvening();
    unawaited(_store.sync());
  }

  /// 8 PM while Home is open. A new day refreshes today's row by itself.
  void _armEvening() {
    _evening?.cancel();
    final now = nowWall();
    final left = kMissedEveningFrom * 60 -
        istMinuteOf(now) * 60 -
        now.second;
    if (left > 0) _evening = Timer(Duration(seconds: left + 1), _look);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(restoreCompletedTickProvider, (_, _) => _look());
    final q = ref.watch(missedQuestionProvider);
    if (q == null) return const SizedBox.shrink();
    if (_day != q.day) {
      _day = q.day;
      _otherOpen = _sickOpen = _gymOpen = _hurtOpen = _hurtElsewhere = false;
      _hurtPart = null;
      _timeSettled = _choosingTime = false;
      _gymFor = null;
      _note.clear();
    }
    if (q.record == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _store.asked(q.day);
      });
    }
    final (title, body) = _step(q);
    return Container(
      key: const ValueKey('missed-question'),
      margin: const EdgeInsets.fromLTRB(
          AppSpacing.screenPadding, 0, AppSpacing.screenPadding, 12),
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppRadius.cardM),
        border: Border.all(color: AppColors.accent.withValues(alpha: 0.33)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  MissedQuestionCopy.eyebrow(q.workout, evening: q.evening),
                  style: AppTypography.mono
                      .copyWith(color: AppColors.accent, letterSpacing: 2),
                ),
              ),
              Semantics(
                label: 'Close',
                button: true,
                child: InkWell(
                  key: const ValueKey('missed-question-close'),
                  onTap: _busy ? null : () => _close(q),
                  child: const SizedBox(
                    width: 44,
                    height: 44,
                    child: Icon(Icons.close,
                        size: 18, color: AppColors.textSecondary),
                  ),
                ),
              ),
            ],
          ),
          Text(title, style: AppTypography.h3),
          ...body,
        ],
      ),
    );
  }

  (String, List<Widget>) _step(MissedQuestion q) {
    final answer = q.record?.answer;
    if (answer == null && q.morningPerson == null) {
      return (MissedQuestionCopy.partQuestion, [
        _choice(MissedQuestionCopy.mornings,
            () => _store.answerPartOfDay(q.day, 'morning')),
        _choice(MissedQuestionCopy.evenings,
            () => _store.answerPartOfDay(q.day, 'evening')),
      ]);
    }
    if (answer == null) {
      return _hurtOpen
          ? _hurt(q)
          : _gymOpen
          ? _gym(q)
          : _sickOpen
          ? _sick(q)
          : _otherOpen
              ? _other(q)
              : _question(q);
    }
    if (answer == MissedAnswer.forgot && !_timeSettled) return _time(q);
    if (answer == MissedAnswer.other) {
      return (
        MissedQuestionCopy.stayStrong(_name, q.nextInDays, q.next),
        [_okay(q)]
      );
    }
    return _offer(q, promise: answer == MissedAnswer.forgot);
  }

  (String, List<Widget>) _question(MissedQuestion q) {
    void say(String answer) => _store.answer(q.day, answer);
    return (MissedQuestionCopy.question, [
      _choice(MissedQuestionCopy.noTime, () => say(MissedAnswer.noTime)),
      _choice(MissedQuestionCopy.tooTired, () => say(MissedAnswer.tooTired)),
      _choice(MissedQuestionCopy.forgot, () => say(MissedAnswer.forgot)),
      _choice(MissedQuestionCopy.another,
          () => setState(() => _otherOpen = true)),
    ]);
  }

  (String, List<Widget>) _other(MissedQuestion q) =>
      (MissedQuestionCopy.whatWasIt, [
        if (_mayHaveNoGym)
          _choice(MissedQuestionCopy.noGym,
              () => setState(() => _gymOpen = true)),
        _choice(MissedQuestionCopy.sickOrHurt,
            () => setState(() => _sickOpen = true)),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey('missed-question-note'),
          controller: _note,
          maxLength: kMissedNoteLength,
          inputFormatters: [
            TextInputFormatter.withFunction(_noteLimit),
          ],
          buildCounter: (_,
                  {required currentLength, required isFocused, maxLength}) =>
              Text('${_note.text.runes.length}/$kMissedNoteLength',
                  style: AppTypography.bodySm
                      .copyWith(color: AppColors.textDim)),
          minLines: 1,
          maxLines: 4,
          style: AppTypography.body,
          decoration: const InputDecoration(
              hintText: MissedQuestionCopy.tellUs,
              filled: true,
              fillColor: AppColors.bgRaise),
        ),
        ListenableBuilder(
          listenable: _note,
          builder: (_, _) => _button(
              MissedQuestionCopy.send,
              _note.text.trim().isEmpty
                  ? null
                  : () => _store.answer(q.day, MissedAnswer.other,
                      note: _note.text.trim())),
        ),
      ]);

  /// As `LengthLimitingTextInputFormatter`, in the server's code points: a full
  /// field takes no more, a long paste is cut.
  static TextEditingValue _noteLimit(
      TextEditingValue before, TextEditingValue after) {
    final runes = after.text.runes;
    if (runes.length <= kMissedNoteLength) return after;
    if (before.text.runes.length == kMissedNoteLength &&
        before.selection.isCollapsed) {
      return before;
    }
    final cut = String.fromCharCodes(runes.take(kMissedNoteLength));
    return TextEditingValue(
        text: cut, selection: TextSelection.collapsed(offset: cut.length));
  }

  bool get _mayHaveNoGym =>
      NoGymService.enabled &&
      NoGymService.instance.current() == null &&
      equipmentAccessOf(ref.watch(userProfileProvider)) != 'bodyweight';

  /// Asked in the evening it starts tomorrow, else today.
  String _gymFrom(MissedQuestion q) =>
      q.evening ? DaySwapRules.addDays(q.day, 1) : istTodayStr();

  (String, List<Widget>) _gym(MissedQuestion q) {
    final length = _gymFor;
    if (length == null) {
      return (NoGymCopy.howLong, [
        for (final (label, days) in NoGymCopy.lengths)
          _choice(label, () => setState(() => _gymFor = (days: days))),
      ]);
    }
    final no = _button(NoGymCopy.no,
        () => _store.answer(q.day, MissedAnswer.noGym,
            outcome: MissedOutcome.notNow),
        variant: WardButtonVariant.ghost);
    final days = length.days;
    if (days == null) {
      return (NoGymCopy.wantForGood, [
        _line(NoGymCopy.forGood),
        _button(NoGymCopy.yes, () => _switchForGood(q)),
        no,
      ]);
    }
    final from = _gymFrom(q);
    final target = q.target;
    final rows = NoGymService.instance.preview(from, days,
        moved: target == null ? null : (day: q.day, to: target));
    if (rows.isEmpty) {
      return (NoGymCopy.nothing, [
        _button(
            MissedQuestionCopy.ok,
            () => _store.answer(q.day, MissedAnswer.noGym,
                outcome: MissedOutcome.done),
            variant: WardButtonVariant.ghost),
      ]);
    }
    return (NoGymCopy.want, [
      for (final row in rows)
        _line(NoGymCopy.day(
            MissedQuestionCopy.weekday(
                DaySwapRules.utcDate(row['date'] as String)),
            row)),
      _line('${NoGymCopy.comeBack} ${NoGymCopy.ownStay}'),
      _button(NoGymCopy.yes, () => _startNoGym(q, from, days)),
      no,
    ]);
  }

  (String, List<Widget>) _sick(MissedQuestion q) {
    if (!SickDaysStore.enabled) return _hurt(q);
    final isPro = ref.watch(subscriptionInfoProvider.select((s) => s.isPro));
    return (SickDaysCopy.noTraining, [
      _line(SickDaysCopy.doctor),
      _line(SickDaysCopy.offer(SickDaysService.instance.next(isPro: isPro))),
      _button(SickDaysCopy.imSick, () => _startSick(q, isPro: isPro)),
      _button(SoreCopy.hurts, () => setState(() => _hurtOpen = true),
          variant: WardButtonVariant.ghost),
    ]);
  }

  (String, List<Widget>) _hurt(MissedQuestion q) {
    final part = _hurtPart;
    if (part != null) {
      return (SoreCopy.workAround, [
        _line(SoreCopy.how),
        _line(SoreCopy.doctor),
        _button(SoreCopy.yes, () => _workAround(q, part)),
        _button(SoreCopy.notNow,
            () => _store.answer(q.day, MissedAnswer.hurt,
                outcome: MissedOutcome.notNow),
            variant: WardButtonVariant.ghost),
      ]);
    }
    return (SoreCopy.where, [
      for (final p in _hurtElsewhere ? SoreCopy.others : SoreCopy.first)
        _choice(InjuryVocab.chipLabel(p), () => setState(() => _hurtPart = p)),
      if (!_hurtElsewhere)
        _choice(
            SoreCopy.elsewhere, () => setState(() => _hurtElsewhere = true)),
    ]);
  }

  (String, List<Widget>) _time(MissedQuestion q) {
    final usual = q.usual;
    if (usual != null && !_choosingTime) {
      return (MissedQuestionCopy.stillRight(clockWords(usual)), [
        _button(MissedQuestionCopy.keepTime,
            () => setState(() => _timeSettled = true)),
        _button(MissedQuestionCopy.changeTime,
            () => setState(() => _choosingTime = true),
            variant: WardButtonVariant.ghost),
      ]);
    }
    return (MissedQuestionCopy.whichTime, [
      const SizedBox(height: 10),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final time in const ['06:00', '07:00', '18:00', '19:00'])
            _chip(clockWords(time), () => _saveTime(time)),
          _chip(MissedQuestionCopy.pickTime, () async {
            final picked = await pickWorkoutTime(context, stored: usual);
            if (picked != null) await _saveTime(picked);
          }),
        ],
      ),
    ]);
  }

  (String, List<Widget>) _offer(MissedQuestion q, {required bool promise}) {
    final target = q.target;
    final at = promise
        ? workoutReminderReaching(ref.watch(userProfileProvider))
        : null;
    final reminder = at == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              MissedQuestionCopy.reminder(clockWords(clockOfMinute(at))),
              style: AppTypography.body.copyWith(color: AppColors.textDim),
            ),
          );
    if (target == null) {
      return (
        MissedQuestionCopy.lifeHappens(_name, q.nextInDays, q.next),
        [?reminder, _okay(q)]
      );
    }
    return (
      q.evening
          ? MissedQuestionCopy.offerTomorrow(q.workout)
          : MissedQuestionCopy.offerToday(
              MissedQuestionCopy.weekday(DaySwapRules.utcDate(q.day)),
              q.workout,
              morningPerson: q.morningPerson ?? false),
      [
        ?reminder,
        _button(
            q.evening
                ? MissedQuestionCopy.moveToTomorrow
                : MissedQuestionCopy.moveToToday,
            () => _move(q, target)),
        if (q.evening)
          _button(MissedQuestionCopy.tonight,
              () => _store.finish(q.day, MissedOutcome.tonight),
              variant: WardButtonVariant.ghost),
        _button(MissedQuestionCopy.notThisTime,
            () => _store.finish(q.day, MissedOutcome.notNow),
            variant: WardButtonVariant.ghost),
      ]
    );
  }

  // ── Parts ──────────────────────────────────────────────────────

  /// The first name, empty when there is none.
  String get _name {
    final full = ref.watch(userProfileProvider)['full_name'];
    final first = full is String ? full.trim().split(' ').first : '';
    return first == 'User' ? '' : first;
  }

  Widget _line(String text) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(text,
            style: AppTypography.body.copyWith(color: AppColors.textDim)),
      );

  Widget _choice(String label, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Semantics(
          button: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadius.sharp),
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              alignment: Alignment.centerLeft,
              padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.bgRaise,
                borderRadius: BorderRadius.circular(AppRadius.sharp),
                border: Border.all(color: AppColors.line2),
              ),
              child: Text(label, style: AppTypography.body),
            ),
          ),
        ),
      );

  Widget _chip(String label, VoidCallback onTap) => Semantics(
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.sharp),
          onTap: _busy ? null : onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            decoration: BoxDecoration(
              color: AppColors.bgRaise,
              borderRadius: BorderRadius.circular(AppRadius.sharp),
              border: Border.all(color: AppColors.line2),
            ),
            child: Text(label, style: AppTypography.body),
          ),
        ),
      );

  Widget _button(String label, VoidCallback? onTap,
          {WardButtonVariant variant = WardButtonVariant.primary}) =>
      Padding(
        padding: const EdgeInsets.only(top: 10),
        child: WardButton(
            label: label, variant: variant, onPressed: _busy ? null : onTap),
      );

  Widget _okay(MissedQuestion q) => _button(MissedQuestionCopy.ok,
      () => _store.finish(q.day, MissedOutcome.done),
      variant: WardButtonVariant.ghost);

  // ── What a tap does ────────────────────────────────────────────

  void _close(MissedQuestion q) {
    if (q.record?.answer == null) {
      _store.answer(q.day, MissedAnswer.closed, outcome: MissedOutcome.done);
      _say(ScaffoldMessenger.of(context), MissedQuestionCopy.closed);
    } else {
      _store.finish(q.day,
          q.target == null || q.record?.answer == MissedAnswer.other
              ? MissedOutcome.done
              : MissedOutcome.notNow);
    }
  }

  void _say(ScaffoldMessengerState messenger, String text) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _saveTime(String time) async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.of(context);
    final providers = ProviderScope.containerOf(context, listen: false);
    setState(() => _busy = true);
    final saved = await saveWorkoutTime(providers, time);
    if (!saved) _say(messenger, MissedQuestionCopy.timeNotSaved);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (saved) _timeSettled = true;
    });
  }

  Future<void> _startSick(MissedQuestion q, {required bool isPro}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await changeSickDays(ProviderScope.containerOf(context, listen: false),
          () => SickDaysService.instance.add(isPro: isPro));
    } finally {
      // Closes this card, and only now. Also when the plan could not follow:
      // the days are stored, and asked again it would add three more.
      _store.answer(q.day, MissedAnswer.sick, outcome: MissedOutcome.done);
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _startNoGym(MissedQuestion q, String from, int days) async {
    if (_busy) return;
    setState(() => _busy = true);
    final providers = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final target = q.target;
    var moved = false;
    if (target != null) {
      moved = await ref.read(daySwapControllerProvider).swap(
          dateA: q.day,
          dateB: target,
          origin: DaySwapOrigin.missedCard) is DaySwapDone;
      if (!moved) {
        _say(messenger, MissedQuestionCopy.notMoved);
        if (mounted) setState(() => _busy = false);
        return;
      }
    }
    try {
      await changeSickDays(
          providers, () => NoGymService.instance.start(from, days));
    } finally {
      _store.answer(q.day, MissedAnswer.noGym,
          outcome: moved ? MissedOutcome.moved : MissedOutcome.done);
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _workAround(MissedQuestion q, String part) async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final swaps = ref.read(daySwapControllerProvider);
    // From the missed day on: its workout is built around the place too, and
    // moves as it is then.
    final done = await workAroundSorePart(
        ProviderScope.containerOf(context, listen: false), part,
        from: istMidnight(DaySwapRules.utcDate(q.day)));
    if (!done) {
      _say(messenger, SoreCopy.failed);
      if (mounted) setState(() => _busy = false);
      return;
    }
    final target = q.target;
    final moved = target != null &&
        await swaps.swap(
            dateA: q.day,
            dateB: target,
            origin: DaySwapOrigin.missedCard) is DaySwapDone;
    _store.answer(q.day, MissedAnswer.hurt,
        outcome: moved ? MissedOutcome.moved : MissedOutcome.done);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _switchForGood(MissedQuestion q) async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    List<String> kept(Object? stored, List<String> tier) =>
        EquipmentVocab.fromProfile(stored).where(tier.contains).toList();
    final done = await changePlanProfile(
      ProviderScope.containerOf(context, listen: false),
      (profile) => {
        'equipment_access': 'bodyweight',
        // As Edit Profile does when the tier changes.
        'equipment_exclusions': EquipmentVocab.pruneToTier(
            EquipmentVocab.fromProfile(profile['equipment_exclusions']),
            'bodyweight'),
        'equipment_owned': kept(profile['equipment_owned'],
            EquipmentVocab.tierOwnableItems('bodyweight')),
      },
      from: istMidnight(nowWall()).add(Duration(days: q.evening ? 1 : 0)),
    );
    if (done) {
      _store.answer(q.day, MissedAnswer.noGym, outcome: MissedOutcome.done);
    } else {
      _say(messenger, NoGymCopy.failed);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _move(MissedQuestion q, String target) async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    // The controller refreshes the card at once, and a moved day is no longer
    // missed: the outcome is stored whether or not this card still stands.
    final result = await ref.read(daySwapControllerProvider).swap(
        dateA: q.day, dateB: target, origin: DaySwapOrigin.missedCard);
    if (result is DaySwapDone) {
      _store.finish(q.day, MissedOutcome.moved);
      _say(messenger, MissedQuestionCopy.moved(q.workout, toToday: !q.evening));
    } else {
      _say(messenger, MissedQuestionCopy.notMoved);
    }
    if (mounted) setState(() => _busy = false);
  }
}
