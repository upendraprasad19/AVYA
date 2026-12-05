import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/services/custom_food_rules.dart'
    show
        customFoodEditWithdrawsReview,
        customFoodServingError,
        customFoodServingUnit,
        kCustomFoodCaloriesPer100Max,
        kCustomFoodCaloriesPer100Min,
        kCustomFoodFiberPer100Max,
        kCustomFoodMacroPer100Max,
        kCustomFoodServingMax,
        kCustomFoodServingMin,
        kCustomFoodTypedMax,
        kCustomFoodUnits,
        kCustomFoodValueFields,
        parseCustomFoodNumber,
        perHundredFromServing,
        servingTextFor;
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/subscription_service.dart';
import 'package:icanbefitter/core/utils/single_flight.dart';
import '../providers/nutrition_provider.dart';
import '../services/custom_food_estimate.dart';
import '../services/custom_food_estimator.dart';
import '../services/food_text_usage_gate.dart';
import 'custom_food_estimate_controls.dart';

/// Bottom sheet to add a custom food, or (with [existing]) to view and edit
/// one. [existing] is a row as `FoodRepository.getCustomFoods()` returns it.
/// Saves through `NutritionWriteService.upsertCustomFood` (customBox, then a
/// background sync to Supabase).
void showCustomFoodSheet(BuildContext context,
    {Map<String, dynamic>? existing}) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _CustomFoodSheet(existing: existing),
  );
}

/// The one validation of the sheet's numbers, shared by create and edit: the
/// message to show, or null when every value is in range. The values are the
/// PER-100 g ones (after the sheet converted what was typed for one serving);
/// an unknown (null) macro is not range checked. The serving weight is checked
/// FIRST by the caller, before any division (programme step 6a).
String? customFoodValidationError({
  required double calories,
  required double? protein,
  required double? carbs,
  required double? fat,
  required double? fiber,
  required double servingG,
  String unit = 'g',
}) {
  if (servingG < kCustomFoodServingMin || servingG > kCustomFoodServingMax) {
    return customFoodServingError(unit);
  }
  if (calories < kCustomFoodCaloriesPer100Min ||
      calories > kCustomFoodCaloriesPer100Max) {
    return 'Check the calories and the serving weight.';
  }
  if (protein != null && (protein < 0 || protein > kCustomFoodMacroPer100Max)) {
    return 'Check the protein and the serving weight.';
  }
  if (carbs != null && (carbs < 0 || carbs > kCustomFoodMacroPer100Max)) {
    return 'Check the carbs and the serving weight.';
  }
  if (fat != null && (fat < 0 || fat > kCustomFoodMacroPer100Max)) {
    return 'Check the fat and the serving weight.';
  }
  if (fiber != null && (fiber < 0 || fiber > kCustomFoodFiberPer100Max)) {
    return 'Check the fiber and the serving weight.';
  }
  return null;
}

class _CustomFoodSheet extends ConsumerStatefulWidget {
  const _CustomFoodSheet({this.existing});

  /// The food being edited, or null to create one.
  final Map<String, dynamic>? existing;

  @override
  ConsumerState<_CustomFoodSheet> createState() => _CustomFoodSheetState();
}

class _CustomFoodSheetState extends ConsumerState<_CustomFoodSheet> {
  final _nameController = TextEditingController();
  final _servingDescController = TextEditingController(text: '1 serving');
  final _servingGController = TextEditingController(text: '100');

  /// The five number fields, by the name in [kCustomFoodValueFields].
  final Map<String, TextEditingController> _ctl = {
    for (final f in kCustomFoodValueFields) f: TextEditingController(),
  };

  /// The text the CODE last wrote into each number field (the prefill, or a
  /// re-derive after a weight change). A field is CLEAN iff its text still
  /// equals this: typing and deleting, or retyping the seed, leaves it clean
  /// (programme step 6a, plan `docs/plans/custom-food-values.md`).
  final Map<String, String> _seed = {
    for (final f in kCustomFoodValueFields) f: '',
  };

  /// The STORED per-100 g value of each field (edit mode; all null on create).
  /// A clean field keeps it exactly: no round trip through the 1-decimal text.
  final Map<String, double?> _stored = {
    for (final f in kCustomFoodValueFields) f: null,
  };

  /// The serving's unit, 'g' or 'ml' (programme step 6b, plan
  /// `docs/plans/custom-food-unit.md`). Changing it changes labels and what is
  /// saved ONLY: no number, seed or field text moves (no g/ml conversion).
  String _unit = 'g';

  bool _shareWithCommunity = false;
  String? _error;
  bool _saving = false;

  /// "Estimate with AI" (programme step 6c, plan
  /// `docs/plans/custom-food-ai-estimate.md`): true from the tap (set
  /// SYNCHRONOUSLY, before the awaited usage gate) until the call is over, so a
  /// double tap during the gate or the call starts nothing; the note and the
  /// notice are the two inline lines under the button.
  bool _estimating = false;
  String? _estimateNote;
  String? _estimateNotice;

  /// True from the tap on DELETE FOOD until the result (and while its confirm
  /// dialog is open): a second tap must not start a second delete.
  bool _deleting = false;

  bool get _isEdit => widget.existing != null;

  /// Programme step 4c (OI-588): a community-approved food opens READ-ONLY
  /// (decided once, from the row the sheet was opened with: an open sheet
  /// holds a snapshot, so a food approved later is refused by the writer and
  /// answered with the `food_locked` copy). The sheet never reads the switch
  /// itself: the notifier does.
  bool _locked = false;

  static double? _storedNum(Object? v) =>
      v is num ? v.toDouble() : (v is String ? double.tryParse(v.trim()) : null);

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e == null) return;
    _locked = ref.read(customFoodProvider.notifier).isCustomFoodLocked(e);
    String shown(Object? v) {
      final d = v is num ? v.toDouble() : double.tryParse('$v');
      if (d == null) return '';
      return d == d.roundToDouble() ? d.toInt().toString() : d.toString();
    }

    _unit = customFoodServingUnit(e);
    _nameController.text = (e['name'] ?? '').toString();
    final desc = (e['standard_serving_desc'] ?? '').toString();
    _servingDescController.text = desc.isEmpty ? '1 serving' : desc;
    // A stored weight of null or 0 or less is shown (and saved) as 100.
    final storedWeight = _storedNum(e['standard_serving_g']);
    final sg = storedWeight == null || storedWeight <= 0 ? '' : shown(storedWeight);
    _servingGController.text = sg.isEmpty ? '100' : sg;
    final w = _servingAmount() ?? 100;
    for (final f in kCustomFoodValueFields) {
      final v = _storedNum(e['${f}_per_100g']);
      _stored[f] = v;
      final text = servingTextFor(v, w);
      _seed[f] = text;
      _ctl[f]!.text = text;
    }
    _shareWithCommunity = e['submitted_to_db'] == true;
  }

  /// The serving weight when it is a usable number (finite, 1 to 10,000), else
  /// null: nothing is converted or re-derived while it is null.
  double? _servingAmount() {
    final w = double.tryParse(_servingGController.text.trim());
    if (w == null ||
        !w.isFinite ||
        w < kCustomFoodServingMin ||
        w > kCustomFoodServingMax) {
      return null;
    }
    return w;
  }

  bool _clean(String f) => _ctl[f]!.text == _seed[f];

  /// Whether field [f] holds a value: a clean field holds its stored one, a
  /// typed one holds what was typed (a blank or lone `.` is unknown).
  bool _known(String f) => _clean(f)
      ? _stored[f] != null
      : parseCustomFoodNumber(_ctl[f]!.text) != null;

  /// The weight text changed: when it is a usable weight, every seed moves to
  /// the value for the new serving and the TEXT of the clean fields follows
  /// (derived from the stored per-100 g, never from the text). A programmatic
  /// `controller.text =` does not fire `onChanged`.
  void _onWeightChanged() {
    final w = _servingAmount();
    if (w == null) return;
    for (final f in kCustomFoodValueFields) {
      final next = servingTextFor(_stored[f], w);
      if (_clean(f)) _ctl[f]!.text = next;
      _seed[f] = next;
    }
  }

  bool get _isValid {
    if (_nameController.text.trim().isEmpty) return false;
    // Calories must be above 0: the stored value while clean (a tiny one
    // displays as 0), else what was typed.
    final c = _clean('calories')
        ? _stored['calories']
        : parseCustomFoodNumber(_ctl['calories']!.text);
    return (c ?? 0) > 0;
  }

  /// Protein, carbs and fat are all known (and calories): the share toggle is
  /// offered only then (`customFoodShareable`); fiber is optional.
  bool get _allShareValuesKnown => const ['calories', 'protein', 'carbs', 'fat']
      .every(_known);

  @override
  void dispose() {
    _nameController.dispose();
    for (final c in _ctl.values) {
      c.dispose();
    }
    _servingDescController.dispose();
    _servingGController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      height: MediaQuery.of(context).size.height * 0.8,
      decoration: const BoxDecoration(
        color: AppColors.bg,
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppRadius.cardL)),
      ),
      child: Column(
        children: [
          // Drag handle
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 8),
            child: Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.textDisabled,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),

          // Title
          Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.screenPadding),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _locked
                        ? 'Custom Food'
                        : _isEdit
                            ? 'Edit Custom Food'
                            : 'Add Custom Food',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.body.copyWith(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close,
                      color: AppColors.textSecondary, size: 22),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),

          // Form
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.screenPadding),
              children: [
                _buildField('Food Name *', _nameController,
                    hint: 'e.g. Homemade Dal Makhani',
                    fieldKey: const Key('custom_food_name')),
                const SizedBox(height: 12),

                Text(
                  'STANDARD SERVING',
                  style: AppTypography.monoXs.copyWith(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.textDim, letterSpacing: 1.2),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                        child: _buildField(
                            'Description', _servingDescController,
                            hint: '1 bowl',
                            fieldKey: const Key('custom_food_serving_desc'))),
                    const SizedBox(width: 8),
                    Expanded(
                        child: _buildNumberField(
                            _unit == 'ml' ? 'Volume' : 'Weight',
                            _servingGController,
                            _unit,
                            fieldKey: const Key('custom_food_serving_g'),
                            onChangedText: (_) => _onWeightChanged(),
                            hint: '100')),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        'Measured in',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.bodySm
                            .copyWith(fontSize: 12, color: AppColors.textDim),
                      ),
                    ),
                    const SizedBox(width: 12),
                    _UnitToggle(
                      key: const Key('custom_food_unit_toggle'),
                      unit: _unit,
                      onChanged: _locked
                          ? null
                          : (u) {
                              if (u != _unit) setState(() => _unit = u);
                            },
                    ),
                  ],
                ),

                const SizedBox(height: 16),

                Text(
                  _nutritionHeading(),
                  key: const Key('custom_food_nutrition_heading'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.monoXs.copyWith(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.textDim, letterSpacing: 1.2),
                ),
                const SizedBox(height: 8),

                Row(
                  children: [
                    Expanded(
                        child: _buildNumberField(
                            'Calories *', _ctl['calories']!, 'kcal',
                            fieldKey: const Key('custom_food_calories'),
                            hint: '0')),
                    const SizedBox(width: 8),
                    Expanded(
                        child: _buildNumberField(
                            'Protein', _ctl['protein']!, 'g',
                            fieldKey: const Key('custom_food_protein'),
                            hint: 'unknown')),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                        child: _buildNumberField(
                            'Carbs', _ctl['carbs']!, 'g',
                            fieldKey: const Key('custom_food_carbs'),
                            hint: 'unknown')),
                    const SizedBox(width: 8),
                    Expanded(
                        child: _buildNumberField('Fat', _ctl['fat']!, 'g',
                            fieldKey: const Key('custom_food_fat'),
                            hint: 'unknown')),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                        child: _buildNumberField(
                            'Fiber', _ctl['fiber']!, 'g',
                            fieldKey: const Key('custom_food_fiber'),
                            hint: 'optional')),
                    const SizedBox(width: 8),
                    const Expanded(child: SizedBox()),
                  ],
                ),
                if (!_locked) ...[
                const SizedBox(height: 8),
                Text(
                  'Leave a value blank if you do not know it. It shows as '
                  'unknown and counts as 0 in your day. Fiber is optional.',
                  key: const Key('custom_food_unknown_help'),
                  style: AppTypography.bodySm
                      .copyWith(fontSize: 12, color: AppColors.textDim),
                ),
                const SizedBox(height: 12),
                CustomFoodEstimateControls(
                  enabled: _canEstimate,
                  busy: _estimating,
                  onTap: _estimate,
                  note: _estimateNote,
                  notice: _estimateNotice,
                ),
                ],
              ],
            ),
          ),

          // Share with community toggle (hidden once the food is submitted:
          // an edit cannot withdraw it, only a content change does, below; and
          // hidden while calories, protein, carbs or fat is blank: a library
          // copy must not carry an unknown value, programme step 6a).
          // A food or drink measured in ml cannot be shared yet (step 6b): the
          // switch shows off and disabled with one hint, and the earlier choice
          // returns when g is chosen again.
          if (!_locked &&
              !(_isEdit && widget.existing!['submitted_to_db'] == true) &&
              _allShareValuesKnown)
            Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: AppSpacing.screenPadding),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Share with AVYA community',
                      style: AppTypography.body
                          .copyWith(fontSize: 13, color: AppColors.textDim),
                    ),
                  ),
                  Switch(
                    value: _unit == 'ml' ? false : _shareWithCommunity,
                    onChanged: _unit == 'ml'
                        ? null
                        : (v) => setState(() => _shareWithCommunity = v),
                    activeThumbColor: AppColors.accent,
                    activeTrackColor: AppColors.accent.withValues(alpha: 0.3),
                  ),
                ],
              ),
            ),
          if (!_locked &&
              !(_isEdit && widget.existing!['submitted_to_db'] == true) &&
              (!_allShareValuesKnown || _unit == 'ml'))
            Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.screenPadding),
              child: Text(
                !_allShareValuesKnown
                    ? 'Add protein, carbs and fat to share this food'
                    : "A food or drink measured in ml can't be shared yet",
                key: const Key('custom_food_share_hint'),
                style: AppTypography.bodySm
                    .copyWith(fontSize: 12, color: AppColors.textDim),
              ),
            ),
          if (!_locked &&
              _isEdit &&
              customFoodEditWithdrawsReview(widget.existing!))
            Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.screenPadding),
              child: Text(
                _unit == 'ml'
                    ? "A food or drink measured in ml can't be shared yet, so "
                        'saving takes it out of the community review. Votes '
                        'already cast stay.'
                    : 'Changing this food takes it out of the community review '
                        'until you share it again. Votes already cast stay.',
                key: const Key('custom_food_review_notice'),
                style: AppTypography.bodySm
                    .copyWith(fontSize: 12, color: AppColors.warn),
              ),
            ),
          if (_locked)
            const Padding(
              padding:
                  EdgeInsets.symmetric(horizontal: AppSpacing.screenPadding),
              child: _LockedNote(),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.screenPadding, vertical: 4),
              child: Text(
                _error!,
                key: const Key('custom_food_error'),
                style: AppTypography.bodySm
                    .copyWith(fontSize: 12, color: AppColors.red),
              ),
            ),
          const SizedBox(height: 4),

          // Delete (edit mode only; programme step 4b, OI-577).
          if (!_locked &&
              _isEdit &&
              ref.read(customFoodProvider.notifier).canDeleteCustomFood)
            Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.screenPadding),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  key: const Key('custom_food_delete'),
                  onPressed: _saving || _deleting ? null : _confirmAndDelete,
                  child: Text(
                    'DELETE FOOD',
                    style: AppTypography.mono.copyWith(
                      color: AppColors.bad,
                      letterSpacing: 2,
                    ),
                  ),
                ),
              ),
            ),

          // Save button
          Padding(
            padding: EdgeInsets.fromLTRB(
                AppSpacing.screenPadding,
                8,
                AppSpacing.screenPadding,
                16 + bottomInset),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                key: _locked ? const Key('custom_food_locked_close') : null,
                onPressed: _locked
                    ? () => Navigator.of(context).pop()
                    : _isValid && !_saving && !_deleting
                        ? _save
                        : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  disabledBackgroundColor: AppColors.input,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                  ),
                ),
                child: Text(
                  _locked
                      ? 'Close'
                      : _isEdit
                          ? 'Save changes'
                          : 'Save Custom Food',
                  style: AppTypography.body.copyWith(fontWeight: FontWeight.w900, color: _locked || _isValid ? Colors.black : AppColors.textDim),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The button can be tapped: a name, a usable weight, at least one value
  /// still blank (a typed 0 and a stored value are values), nothing running.
  bool get _canEstimate =>
      !_estimating &&
      !_saving &&
      !_deleting &&
      estimateNameUsable(_nameController.text) &&
      _servingAmount() != null &&
      kCustomFoodValueFields.any((f) => !_known(f));

  /// The user's calories for ONE serving of [amount], or null when none are
  /// known: a clean field holds its stored per-100 value, a typed one its text.
  double? _knownCaloriesPerServing(double amount) {
    if (!_known('calories')) return null;
    final v = _clean('calories')
        ? (_stored['calories'] == null ? null : _stored['calories']! * amount / 100)
        : parseCustomFoodNumber(_ctl['calories']!.text);
    return (v != null && v.isFinite && v > 0) ? v : null;
  }

  void _setEstimateNotice(String message) {
    if (!mounted) return;
    setState(() => _estimateNotice = message);
  }

  /// "Estimate with AI": the same `food_text_analysis` call as the Log Food AI
  /// tab (one AI text log), through [CustomFoodEstimator]. Everything the call
  /// needs is captured BEFORE the first await (the sheet can close during the
  /// call, and the server counted it either way), and the result lands only on
  /// fields that were blank at the tap and still are.
  Future<void> _estimate() async {
    if (!_canEstimate) return;
    final amount = _servingAmount()!;
    final snapName = _nameController.text.trim();
    final snapDesc = _servingDescController.text.trim();
    final snapUnit = _unit;
    final blanks = <String, String>{
      for (final f in kCustomFoodValueFields)
        if (!_known(f)) f: _ctl[f]!.text,
    };
    final knownPerServing = _knownCaloriesPerServing(amount);
    final knownPer100 = knownPerServing == null
        ? null
        : knownPerServing * 100 / amount;
    final text = estimateRequestText(
      name: snapName,
      servingDesc: snapDesc,
      amount: amount,
      unit: snapUnit,
      knownCalories: knownPerServing,
    );
    final estimator = ref.read(customFoodEstimatorProvider);
    final tick = ref.read(aiTextLogTickProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final isPro = SubscriptionService.instance.isPro();

    setState(() {
      _estimating = true;
      _estimateNote = null;
      _estimateNotice = null;
    });
    try {
      final allowed = await passesFoodTextUsageGate(context,
          isPro: isPro, onMessage: _setEstimateNotice);
      if (!allowed) return;
      final result = await SingleFlight.run<EstimateResult>(
        'estimate|$snapName|$amount|$snapUnit',
        () => estimator.estimate(text, amount: amount),
      );
      if (result == null) {
        _setEstimateNotice('Still estimating.');
        return;
      }
      if (result is EstimateFailed) {
        _setEstimateNotice(result.message);
        return;
      }
      // The call succeeded: the server counted one unit, so the client counter
      // ticks and the "remaining today" chip refreshes whether or not this sheet
      // is still open, and whether or not anything gets filled below.
      unawaited(tick(isPro).catchError((Object e, StackTrace s) {
        // The box can be closed by a sign-out mid-call: report, never throw.
        unawaited(ErrorTelemetry.recordNonFatal(e, s,
            reason: 'custom_food_estimate_tick'));
      }));
      container.invalidate(aiTextLogRemainingProvider);
      if (!mounted) return;
      _landEstimate((result as EstimateOk).estimate,
          snapName: snapName,
          snapDesc: snapDesc,
          snapUnit: snapUnit,
          blanks: blanks,
          knownPer100: knownPer100);
    } finally {
      if (mounted) setState(() => _estimating = false);
    }
  }

  /// Writes the estimate into the fields that were blank at the tap and still
  /// are, as ONE setState. A filled field is converted to per-100 with the
  /// REQUEST's amount and stored as such, so it is CLEAN with a known stored
  /// value: it follows later weight edits (6a), an untouched Save keeps the exact
  /// value, and typing makes it dirty as usual.
  void _landEstimate(
    CustomFoodEstimate est, {
    required String snapName,
    required String snapDesc,
    required String snapUnit,
    required Map<String, String> blanks,
    required double? knownPer100,
  }) {
    final current = _servingAmount();
    if (_nameController.text.trim() != snapName ||
        _servingDescController.text.trim() != snapDesc ||
        _unit != snapUnit ||
        current == null) {
      setState(() => _estimateNotice =
          'The food changed while estimating. Tap ESTIMATE again.');
      return;
    }
    if (!shouldFillMacros(
      knownCaloriesPer100: knownPer100,
      aiCaloriesPer100: est.calories * 100 / est.amount,
    )) {
      setState(() => _estimateNotice =
          "The AI's calories differ a lot from yours, so nothing was filled.");
      return;
    }
    var filled = 0;
    setState(() {
      for (final f in kCustomFoodValueFields) {
        if (!blanks.containsKey(f)) continue;
        if (_ctl[f]!.text != blanks[f] || _known(f)) continue;
        final v = est.valueOf(f);
        if (v == null) continue;
        final per100 = perHundredFromServing(v, est.amount);
        final shown = servingTextFor(per100, current);
        _stored[f] = per100;
        _seed[f] = shown;
        _ctl[f]!.text = shown;
        filled++;
      }
      if (filled > 0) {
        _estimateNote =
            'Filled by AI from the name and serving. Check the numbers, then save.';
      } else {
        _estimateNotice = 'The AI has no estimate for the blank values.';
      }
    });
  }

  /// The heading over the number fields: "NUTRITION FOR (description) (w) g"
  /// (ml for an ml food).
  String _nutritionHeading() {
    final d = _servingDescController.text.trim();
    final w = _servingAmount();
    final what = d.isEmpty ? '1 serving' : d;
    return 'NUTRITION FOR ${what.toUpperCase()}'
        '${w == null ? '' : ' · ${w == w.roundToDouble() ? w.toInt() : w} $_unit'}';
  }

  Future<void> _save() async {
    // The serving weight is validated FIRST: nothing is converted (divided)
    // with a blank, 0 or out-of-range weight (NaN would pass every range guard).
    final servingG = _servingAmount();
    if (servingG == null) {
      setState(() => _error = customFoodServingError(_unit));
      return;
    }
    // Per-100 g value of each field: a clean one keeps the STORED value exactly
    // (no round trip through the shown text), a typed one is converted from
    // "for one serving" to per 100 g; blank is unknown (null).
    final per100 = <String, double?>{};
    for (final f in kCustomFoodValueFields) {
      if (_clean(f)) {
        per100[f] = _stored[f];
        continue;
      }
      final typed = parseCustomFoodNumber(_ctl[f]!.text);
      if (typed != null && (!typed.isFinite || typed > kCustomFoodTypedMax)) {
        setState(() => _error = 'Check the $f and the serving weight.');
        return;
      }
      per100[f] = perHundredFromServing(typed, servingG);
    }
    final calories = per100['calories'];
    if (calories == null) {
      setState(() => _error = 'Check the calories and the serving weight.');
      return;
    }

    // Range validation — prevents nonsensical data from reaching Hive/Supabase.
    final problem = customFoodValidationError(
      calories: calories,
      protein: per100['protein'],
      carbs: per100['carbs'],
      fat: per100['fat'],
      fiber: per100['fiber'],
      servingG: servingG,
      unit: _unit,
    );
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }

    final name = _nameController.text.trim();
    final desc = _servingDescController.text.trim().isEmpty
        ? null
        : _servingDescController.text.trim();
    final notifier = ref.read(customFoodProvider.notifier);
    setState(() {
      _saving = true;
      _error = null;
    });
    final result = _isEdit
        ? await notifier.editCustomFood(
            id: widget.existing!['id'].toString(),
            name: name,
            caloriesPer100g: calories,
            proteinPer100g: per100['protein'],
            carbsPer100g: per100['carbs'],
            fatPer100g: per100['fat'],
            fiberPer100g: per100['fiber'],
            servingDesc: desc,
            servingG: servingG,
            submittedToDb: _shareWithCommunity,
            servingUnit: _unit,
          )
        : await notifier.addCustomFood(
            name: name,
            caloriesPer100g: calories,
            proteinPer100g: per100['protein'],
            carbsPer100g: per100['carbs'],
            fatPer100g: per100['fat'],
            fiberPer100g: per100['fiber'],
            servingDesc: desc,
            servingG: servingG,
            submittedToDb: _shareWithCommunity,
            servingUnit: _unit,
          );
    if (!mounted) return;
    if (!result.success) {
      setState(() {
        _saving = false;
        _error = result.code == 'duplicate_name'
            ? 'You already have a food named "$name". Open it in YOUR FOODS instead.'
            : result.code == 'food_locked'
                ? _lockedCopy
                : result.errorMessage == 'not_found'
                ? 'This food is no longer in your list. Close this sheet and open it again.'
                : 'Could not save this food. Try again.';
      });
      return;
    }

    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _isEdit ? 'Saved "$name"' : 'Added "$name" to your foods',
          style: AppTypography.body.copyWith(fontSize: 13),
        ),
        backgroundColor: AppColors.card,
      ),
    );
  }

  /// The answer to a refused save or delete (programme step 4c): the sheet was
  /// opened before the food was approved, so its snapshot is stale.
  static const String _lockedCopy =
      'This food was approved by the community and can no longer be changed. '
      'Close this sheet and open it again.';

  /// Confirm, then delete through the notifier (the sheet never calls the
  /// service). One neutral copy for every food that reaches it: an approved
  /// food never does (step 4c: it opens read-only with no DELETE FOOD, and the
  /// writer answers `food_locked`), so the copy stays neutral for a food that is
  /// shared or not.
  Future<void> _confirmAndDelete() async {
    if (_deleting || _saving) return;
    setState(() {
      _deleting = true;
      _error = null;
    });
    final name = (widget.existing!['name'] ?? '').toString();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.card,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.card)),
        title: Text('Delete this food?', style: AppTypography.h3),
        content: Text(
          'Delete "$name"? It is removed from your foods and, if you shared '
          'it, from the review queue. Votes already cast and any library copy '
          'stay. Meals you logged keep their numbers.',
          key: const Key('custom_food_delete_text'),
          style: AppTypography.body.copyWith(color: AppColors.textDim),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('CANCEL',
                style: AppTypography.mono.copyWith(
                  color: AppColors.textDim,
                  letterSpacing: 2,
                )),
          ),
          TextButton(
            key: const Key('custom_food_delete_confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text('DELETE',
                style: AppTypography.mono.copyWith(
                  color: AppColors.bad,
                  letterSpacing: 2,
                )),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (confirmed != true) {
      setState(() => _deleting = false);
      return;
    }
    final result = await ref
        .read(customFoodProvider.notifier)
        .deleteCustomFood(widget.existing!['id'].toString());
    if (!mounted) return;
    if (!result.success) {
      setState(() {
        _deleting = false;
        _error = result.code == 'food_locked'
            ? _lockedCopy
            : result.errorMessage == 'not_found'
                ? 'This food is no longer in your list. Close this sheet and open it again.'
                : 'Could not delete this food. Try again.';
      });
      return;
    }
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Deleted "$name"',
          style: AppTypography.body.copyWith(fontSize: 13),
        ),
        backgroundColor: AppColors.card,
      ),
    );
  }

  Widget _buildField(String label, TextEditingController controller,
      {String? hint, Key? fieldKey}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTypography.bodySm.copyWith(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textDim),
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: AppColors.input,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.border),
          ),
          child: TextField(
            key: fieldKey,
            controller: controller,
            enabled: !_locked,
            onChanged: (_) => setState(() {}),
            style: AppTypography.body.copyWith(color: AppColors.textPrimary),
            decoration: InputDecoration(
              hintText: hint,
              // A locked field shows its hint (the only sign that a value is
              // unknown) in the legible dim colour, not the disabled grey.
              hintStyle: AppTypography.body.copyWith(
                  color: _locked ? AppColors.textDim : AppColors.textDisabled),
              border: InputBorder.none,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildNumberField(
      String label, TextEditingController controller, String suffix,
      {Key? fieldKey,
      String hint = '0',
      void Function(String)? onChangedText}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTypography.bodySm.copyWith(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textDim),
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: AppColors.input,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: fieldKey,
                  controller: controller,
                  enabled: !_locked,
                  onChanged: (v) => setState(() => onChangedText?.call(v)),
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(
                        RegExp(r'^\d*\.?\d{0,1}')),
                  ],
                  style: AppTypography.body.copyWith(color: AppColors.textPrimary),
                  decoration: InputDecoration(
                    hintText: hint,
                    hintStyle: AppTypography.body.copyWith(
                        color: _locked
                            ? AppColors.textDim
                            : AppColors.textDisabled),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding:
                        const EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),
              Text(
                suffix,
                style: AppTypography.bodySm.copyWith(color: AppColors.textDim),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The one line a locked (community-approved) food shows (programme step 4c).
class _LockedNote extends StatelessWidget {
  const _LockedNote();

  @override
  Widget build(BuildContext context) => Text(
        'Approved by the community. This food is shared, so it cannot be '
        'changed or deleted.',
        key: const Key('custom_food_locked_note'),
        style: AppTypography.bodySm
            .copyWith(fontSize: 12, color: AppColors.textDim),
      );
}

/// The `G | ML` control under the serving fields (programme step 6b): two
/// options with a 44 dp hit area and a `Semantics` button each (the
/// `_UnitControl` precedent of `body_measurements_sheet.dart`; `WardUnitToggle`
/// is under the tap-target floor). Choosing the selected option does nothing.
class _UnitToggle extends StatelessWidget {
  const _UnitToggle({super.key, required this.unit, required this.onChanged});

  final String unit;

  /// Null: read-only (a locked food, step 4c); a tap changes nothing.
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: AppColors.bgRaise,
        border: Border.all(color: AppColors.line2),
        borderRadius: BorderRadius.circular(AppRadius.sharp),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final u in kCustomFoodUnits) _option(u),
        ],
      ),
    );
  }

  Widget _option(String u) {
    final selected = unit == u;
    return Semantics(
      button: true,
      enabled: onChanged != null,
      selected: selected,
      label: u == 'ml' ? 'Millilitres' : 'Grams',
      excludeSemantics: true,
      child: InkWell(
        key: Key('custom_food_unit_$u'),
        onTap: onChanged == null ? null : () => onChanged!(u),
        child: Container(
          constraints: const BoxConstraints(minWidth: 52, minHeight: 44),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? AppColors.accent : Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadius.sharp),
          ),
          child: Text(
            u.toUpperCase(),
            style: AppTypography.mono.copyWith(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.5,
              color: selected ? Colors.black : AppColors.textDim,
            ),
          ),
        ),
      ),
    );
  }
}
