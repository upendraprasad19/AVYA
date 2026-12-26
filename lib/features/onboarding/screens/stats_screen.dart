import 'package:flutter/material.dart';
import '../onboarding_step_telemetry.dart';
import 'package:go_router/go_router.dart';

import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/bare_input_decoration.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/number_input.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';
import 'package:icanbefitter/features/onboarding/target_weight_check.dart';
import 'package:icanbefitter/features/onboarding/widgets/target_weight_dialog.dart';

/// Step 2/3 of the handoff onboarding flow — baseline stats capture
/// (`design_handoff_wardroom/src/screens/onboarding.jsx` StatsScreen,
/// lines 165–282).
///
/// Collects sex, weight, height, age, body-fat estimate, and activity
/// level outside lifting. Writes via the route extra to PR AB's
/// PlanScreen, which triggers the actual UserRepository.updateProfile
/// + PlanGenerator.generatePhase1 call on "I COMMIT".
/// Said under the tiles and not in a snackbar: one shown on the way out stood
/// over the next step's CONTINUE for three seconds.
const String bodyFatNote =
    'Body fat is optional. Without it we use your weight and height; you can '
    'add it later in Edit Profile.';

class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key, required this.goal, this.initial});

  final String goal;
  final Map<String, dynamic>? initial;

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  late final TextEditingController _weight;
  late final TextEditingController _targetWeight;
  late final TextEditingController _height;
  late final TextEditingController _bodyFat;
  // Target field focus: the invalid-target popup returns focus here on close.
  final FocusNode _targetFocus = FocusNode();
  late String _activity;

  @override
  void initState() {
    super.initState();
    logOnboardingStep('stats');
    final init = widget.initial ?? const <String, dynamic>{};
    // 3a-1 (2026-12-14): weight and height start EMPTY with no route extra
    // (the old '75.0' / '175' seeds had to be backspaced); a value that came
    // back in the extras (BACK then forward) is the user's own.
    _weight = TextEditingController(
      text: (init['weight_kg'] as num?)?.toStringAsFixed(1) ?? '',
    );
    // The target's TEXT is the user's target only: a stored target for the
    // same goal (or a legacy extra with no `seeded_for_goal`). A target kept
    // for another goal is dropped. While the text is empty the hint shows the
    // goal-derived suggestion (`_suggestion`), which CONTINUE commits.
    final stored = init['target_weight_kg'];
    final seededFor = init['seeded_for_goal'];
    final keepStored =
        stored is num && (seededFor == null || seededFor == widget.goal);
    _targetWeight = TextEditingController(
      text: keepStored ? stored.toDouble().toStringAsFixed(1) : '',
    );
    _height = TextEditingController(
      text: (init['height_cm'] as num?)?.toStringAsFixed(0) ?? '',
    );
    // The suggestion follows the typed weight.
    _weight.addListener(_onWeightChanged);
    _targetWeight.addListener(_onWeightChanged);
    // Body fat is OPTIONAL — default blank so users aren't nudged to
    // over-commit to a guess. BmrCalculator falls back to Mifflin-St Jeor
    // (height + weight + age + sex) when body_fat_pct is null, so leaving
    // this blank is first-class.
    _bodyFat = TextEditingController(
      text: (init['body_fat_pct'] as num?)?.toStringAsFixed(0) ?? '',
    );
    _activity = (init['activity_level'] as String?) ?? 'moderate';
  }

  void _onWeightChanged() {
    if (mounted) setState(() {});
  }

  /// The target suggested from the CURRENT weight text, or null when the
  /// weight is not one CONTINUE accepts (30..300 kg: a half-typed "7" shows
  /// no suggestion, B-pass 520 F6) or the suggestion would fail the goal's own rule (the
  /// 40..250 clamp edges, e.g. 40 kg on a Cut): then the hint is `—` and an
  /// empty target at CONTINUE gets the missing-target popup, never a number
  /// the user did not type.
  double? _suggestion() {
    final weight = parseNumberInput(_weight.text);
    if (weight == null || weight < 30 || weight > 300) return null;
    final s = seedTargetWeight(
      goal: widget.goal,
      currentKg: weight,
      storedTarget: null,
      seededForGoal: null,
    );
    final check =
        validateTargetWeight(goal: widget.goal, current: weight, target: s);
    return check == TargetWeightCheck.ok ? s : null;
  }

  @override
  void dispose() {
    _weight.removeListener(_onWeightChanged);
    _targetWeight.removeListener(_onWeightChanged);
    _weight.dispose();
    _targetWeight.dispose();
    _targetFocus.dispose();
    _height.dispose();
    _bodyFat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WardFrame(
        grain: true,
        padBottom: 0,
        child: SafeArea(
          // CONTINUE stands at the bottom, where the other steps have it.
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(22, 32, 22, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _progress(),
                      const SizedBox(height: 24),
                      _header(),
                      const SizedBox(height: 22),
                      _statGrid(),
                      const SizedBox(height: 8),
                      Text(
                        bodyFatNote,
                        style: AppTypography.bodySm
                            .copyWith(color: AppColors.textMute),
                      ),
                      const SizedBox(height: 14),
                      _activitySelector(),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 0, 22, 24),
                child: _cta(context),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _progress() {
    return Row(
      children: [
        Text(
          '03 \u00B7 05',
          style: AppTypography.mono.copyWith(
            color: AppColors.accent,
            letterSpacing: 2,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Stack(
            children: [
              Container(height: 1, color: AppColors.line2),
              FractionallySizedBox(
                widthFactor: 3 / 5,
                child: Container(height: 1, color: AppColors.accent),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Text(
          'STATS',
          style: AppTypography.mono.copyWith(
            color: AppColors.textDim,
            letterSpacing: 1.5,
          ),
        ),
      ],
    );
  }

  Widget _header() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'QUESTION II',
          style: AppTypography.monoXs.copyWith(
            color: AppColors.textMute,
            letterSpacing: 2.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        RichText(
          text: TextSpan(
            style: AppTypography.h1.copyWith(
              fontSize: 30,
              fontWeight: FontWeight.w500,
              color: AppColors.textPrimary,
              letterSpacing: -0.5,
              height: 1.08,
            ),
            children: const [
              TextSpan(text: 'The '),
              TextSpan(
                text: 'baseline.',
                style: TextStyle(
                  fontStyle: FontStyle.italic,
                  color: AppColors.accent,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'We need the starting coordinates. Estimates are fine \u2014 we refine as you log.',
          style: AppTypography.bodySm.copyWith(
            color: AppColors.textDim,
            height: 1.4,
          ),
        ),
      ],
    );
  }

  // Sex + age inputs removed 2026-04-24. Sex now lives on the new
  // Identity screen (step 01·05). Age is derived from date_of_birth
  // (also collected on Identity) at plan-commit time, so it's not
  // captured directly here anymore.

  Widget _statGrid() {
    return LayoutBuilder(
      builder: (context, c) {
        final gap = 6.0;
        final tileWidth = (c.maxWidth - gap) / 2;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            SizedBox(
              width: tileWidth,
              child: _StatField(
                label: 'WEIGHT',
                unit: 'KG',
                controller: _weight,
                highlight: true,
                maxIntDigits: 3,
                maxDecimals: 1,
                hint: '\u2014',
                semanticsLabel: 'Weight in kilograms',
              ),
            ),
            // AI.1 — target weight lives next to current weight so the
            // pairing reads visually. Same gold border treatment.
            SizedBox(
              width: tileWidth,
              child: Builder(builder: (_) {
                final suggestion = _targetWeight.text.isEmpty
                    ? _suggestion()
                    : null;
                return _StatField(
                  label: suggestion == null
                      ? 'TARGET'
                      : 'TARGET \u00B7 SUGGESTED',
                  unit: 'KG',
                  controller: _targetWeight,
                  focusNode: _targetFocus,
                  highlight: true,
                  maxIntDigits: 3,
                  maxDecimals: 1,
                  hint: suggestion?.toStringAsFixed(1) ?? '\u2014',
                  semanticsLabel: 'Target weight in kilograms',
                );
              }),
            ),
            SizedBox(
              width: tileWidth,
              child: _StatField(
                label: 'HEIGHT',
                unit: 'CM',
                controller: _height,
                maxIntDigits: 3,
                maxDecimals: 0,
                hint: '\u2014',
                semanticsLabel: 'Height in centimetres',
              ),
            ),
            SizedBox(
              width: tileWidth,
              child: _StatField(
                label: 'BODY FAT',
                unit: '% \u00B7 OPT',
                controller: _bodyFat,
                maxIntDigits: 2,
                maxDecimals: 0,
                hint: '\u2014',
                semanticsLabel: 'Body fat percent, optional',
                last: true,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _activitySelector() {
    const options = [
      ('SEDENTARY', 'sedentary'),
      ('LIGHT', 'light'),
      ('MODERATE', 'moderate'),
      ('HEAVY', 'heavy'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'ACTIVITY \u00B7 OUTSIDE LIFTING',
          style: AppTypography.monoXs.copyWith(
            color: AppColors.textMute,
            letterSpacing: 2,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            for (final opt in options)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: GestureDetector(
                    onTap: () => setState(() => _activity = opt.$2),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: _activity == opt.$2
                            ? AppColors.accent
                            : AppColors.card,
                        border: Border.all(
                          color: _activity == opt.$2
                              ? AppColors.accent
                              : AppColors.line2,
                        ),
                        borderRadius:
                            BorderRadius.circular(AppRadius.sharp),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        opt.$1,
                        style: AppTypography.monoXs.copyWith(
                          fontSize: 8.5,
                          color: _activity == opt.$2
                              ? AppColors.bgDeep
                              : AppColors.textDim,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.5,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _cta(BuildContext context) {
    return Row(
      children: [
        GestureDetector(
          onTap: () => context.go(
            '/onboarding/goal',
            extra: {
              ...widget.initial ?? const <String, dynamic>{},
              'goal': widget.goal,
              'seeded_for_goal': widget.goal,
              // Explicit null when blank/unparseable (weight, height, body fat,
              // target): an absent key would let the `...widget.initial` spread
              // resurrect a stale earlier value.
              'weight_kg': _weight.text.isNotEmpty
                  ? double.tryParse(_weight.text)
                  : null,
              // Explicit null when blank/unparseable: an absent key would let the
              // `...widget.initial` spread resurrect a stale earlier target.
              'target_weight_kg': _targetWeight.text.isNotEmpty
                  ? double.tryParse(_targetWeight.text)
                  : null,
              'height_cm': _height.text.isNotEmpty
                  ? double.tryParse(_height.text)
                  : null,
              'body_fat_pct': _bodyFat.text.isNotEmpty
                  ? double.tryParse(_bodyFat.text)
                  : null,
              'activity_level': _activity,
            },
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            decoration: BoxDecoration(
              border: Border.all(color: AppColors.line2),
              borderRadius: BorderRadius.circular(AppRadius.sharp),
            ),
            child: Text(
              'BACK',
              style: AppTypography.mono.copyWith(
                fontSize: 12,
                color: AppColors.textDim,
                fontWeight: FontWeight.w600,
                letterSpacing: 2,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: GestureDetector(
            onTap: _onCalibrate,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: BoxDecoration(
                color: AppColors.accent,
                borderRadius: BorderRadius.circular(AppRadius.sharp),
              ),
              alignment: Alignment.center,
              child: Text(
                // Renamed from "CALIBRATE PLAN" — misleading because the
                // actual plan calibration happens on step 05 (Plan screen)
                // via "I COMMIT". This step just continues to
                // Details (step 04).
                'CONTINUE \u2192',
                style: AppTypography.mono.copyWith(
                  fontSize: 12,
                  color: AppColors.bgDeep,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 2.5,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Dismissable popup explaining why the target was rejected. Closing it (the
  /// ADJUST button or a tap outside) returns focus to the TARGET field. The popup
  /// itself is the shared `showTargetWeightDialog` (also used by Edit Profile).
  Future<void> _showTargetWeightDialog(String message) async {
    await showTargetWeightDialog(context, message);
    if (mounted) _targetFocus.requestFocus();
  }

  void _showStatsSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: AppTypography.bodySm.copyWith(
            color: AppColors.textPrimary,
          ),
        ),
        backgroundColor: AppColors.bad,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _onCalibrate() {
    final weight = parseNumberInput(_weight.text);
    final height = parseNumberInput(_height.text);
    final bodyFat = parseNumberInput(_bodyFat.text);
    // An empty target takes the shown suggestion (founder 2026-12-14: "leave
    // it empty and the suggestion is used"); no suggestion -> null -> the
    // missing-target popup below.
    final targetWeight = _targetWeight.text.isEmpty
        ? _suggestion()
        : parseNumberInput(_targetWeight.text);
    if (weight == null || height == null || weight <= 0) {
      _showStatsSnackBar('Check weight and height — those need numbers.');
      return;
    }
    // 3a-1: Edit Profile's own ranges (weight 30..300 kg, height 100..250 cm):
    // with no prefilled seed a half-typed "7" or "17" is likelier.
    if (weight < 30 || weight > 300) {
      _showStatsSnackBar('Enter a weight between 30 and 300 kg');
      return;
    }
    if (height < 100 || height > 250) {
      _showStatsSnackBar('Enter a height between 100 and 250 cm');
      return;
    }
    // A TYPED target is saved as typed or refused, never moved into
    // 40..250 by the clamp below (diagnose 3e7b1d: a typed 0 or 300 was
    // silently saved as 40 or 250 on every goal, and a lone "." as the
    // current weight on a goal without a rule).
    if (_targetWeight.text.isNotEmpty &&
        (targetWeight == null || targetWeight < 40 || targetWeight > 250)) {
      _showStatsSnackBar('Enter a target between 40 and 250 kg');
      return;
    }
    // Target weight must agree with the goal (Cut below, Build above, Maintain
    // within 3 kg). Uses the RAW parsed value, never the clamped one. Runs after
    // the weight/height guard and BEFORE the body-fat skip snackbar, so that
    // snackbar only shows on the path that actually continues.
    final check = validateTargetWeight(
      goal: widget.goal,
      current: weight,
      target: targetWeight,
    );
    if (check != TargetWeightCheck.ok) {
      _showTargetWeightDialog(targetWeightMessage(check, weight));
      return;
    }
    // Body fat is optional. When blank, BmrCalculator falls back to
    // Mifflin-St Jeor (weight + height + age + sex) which is accurate
    // enough for onboarding targets. No longer forces a "18% default"
    // since that misled users into thinking we were making up a number. The
    // line under the tiles says so ([bodyFatNote]).
    // AI.1 — target_weight_kg rides along in the route extras. AI.3
    // wires plan_screen to consume it instead of inferring from goal
    // + weight.
    final resolvedTarget = (targetWeight ?? weight).clamp(40.0, 250.0);
    // Carry forward everything that came in (full_name, date_of_birth,
    // sex from Identity) plus this screen's captures. Details screen
    // forwards the same into Plan.
    context.go(
      '/onboarding/details',
      extra: {
        ...widget.initial ?? const <String, dynamic>{},
        'goal': widget.goal,
        'seeded_for_goal': widget.goal,
        'weight_kg': weight,
        'target_weight_kg': resolvedTarget,
        'height_cm': height,
        // Unit 4 (d-bf): NO fabricated default — skip → null → Mifflin in the
        // calc (the old ?? 18.0 fed a made-up 18% into the profile-edit Katch
        // recompute). The real value flows through when the user enters it.
        'body_fat_pct': bodyFat,
        'activity_level': _activity,
      },
    );
  }
}

class _StatField extends StatelessWidget {
  const _StatField({
    required this.label,
    required this.unit,
    required this.controller,
    required this.maxIntDigits,
    required this.maxDecimals,
    required this.semanticsLabel,
    this.highlight = false,
    this.hint,
    this.focusNode,
    this.last = false,
  });

  final String label;
  final String unit;
  final TextEditingController controller;
  final FocusNode? focusNode;
  final bool highlight;
  final int maxIntDigits;
  final int maxDecimals;
  final String semanticsLabel;
  /// Done on the keyboard (the last tile); the others move on with Next.
  final bool last;
  /// Placeholder shown when the controller is empty: `—` on an empty field,
  /// the suggestion on an empty TARGET (ghost colour, never a value).
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final numberStyle = AppTypography.numeric.copyWith(
      fontSize: 26,
      color: AppColors.textPrimary,
      letterSpacing: -0.5,
      height: 1,
      fontWeight: FontWeight.w700,
    );
    final labelStyle = AppTypography.monoXs.copyWith(
      fontSize: 8,
      color: AppColors.textMute,
      letterSpacing: 2,
      fontWeight: FontWeight.w700,
    );
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.card,
        border: Border.all(
          color: highlight
              ? AppColors.accent.withValues(alpha: 0.53)
              : AppColors.line2,
        ),
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // One line always (`TARGET · SUGGESTED` is wider than a 320 dp
          // tile): scaled down to fit. The invisible one-letter line keeps
          // the label row at full line height, so a scaled label never makes
          // its tile shorter (or taller) than its row neighbour.
          Stack(
            alignment: Alignment.centerLeft,
            children: [
              Opacity(
                opacity: 0,
                child: Text('W', maxLines: 1, style: labelStyle),
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  label.toUpperCase(),
                  maxLines: 1,
                  style: labelStyle,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: WardNumberInput(
                  controller: controller,
                  focusNode: focusNode,
                  maxIntDigits: maxIntDigits,
                  maxDecimals: maxDecimals,
                  last: last,
                  semanticsLabel: semanticsLabel,
                  style: numberStyle,
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                    hintText: hint,
                    hintStyle: numberStyle.copyWith(
                      color: AppColors.textGhost,
                    ),
                  ).bare,
                ),
              ),
              const SizedBox(width: 4),
              Text(
                unit,
                style: AppTypography.monoXs.copyWith(
                  fontSize: 9,
                  color: AppColors.textMute,
                  letterSpacing: 1.2,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
