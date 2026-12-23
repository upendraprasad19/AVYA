import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/utils/nutrition_targets_resolver.dart';
import 'package:icanbefitter/core/constants/diet_strategies.dart';
import 'package:icanbefitter/core/constants/diet_supplement_doses.dart';
import 'package:icanbefitter/core/constants/food_types.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/diet_supplements_rule.dart';
import 'package:icanbefitter/core/utils/effective_macro_targets.dart';
import 'package:icanbefitter/shared/widgets/diet_strategy_notes.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/shared/repositories/food_repository.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';
import '../providers/nutrition_provider.dart';
import '../providers/diet_plan_provider.dart';
import '../providers/diet_serving_view_provider.dart';
import '../providers/diet_supplements_active_provider.dart';
import '../services/curated_diet_plan_generator.dart';
import '../services/diet_plan_flags.dart';
import '../services/diet_plan_food_search.dart';
import '../services/diet_plan_strategy_fit.dart';
import '../services/diet_plan_totals.dart';
import '../services/diet_strategy_actions.dart';
import '../services/diet_plan_generator.dart';
import '../services/diet_plan_pdf.dart';
import '../services/diet_plan_shake.dart';
import '../services/diet_plan_supplements_state.dart';
import '../services/diet_plan_swap.dart';
import '../services/diet_strategy_flags.dart';
import '../services/diet_supplements_flags.dart';
import '../services/diet_plan_strategy_state.dart';
import '../services/usual_foods_for_plan.dart';
import '../widgets/diet_plan_macro_cards.dart';
import '../widgets/diet_plan_food_search_sheet.dart';
import '../widgets/diet_plan_swap_sheet.dart';
import '../services/diet_plan_stale_targets.dart';
import '../widgets/diet_plan_stale_banner.dart';
import '../widgets/diet_plan_totals_row.dart';
import '../widgets/diet_plan_settings_row.dart';
import '../widgets/diet_supplements_section.dart';
import '../widgets/usual_foods_line.dart';

part 'diet_plan_screen_models.dart';
part 'diet_plan_screen_swap.dart';

// Diet plan Unit 2a: the "your saved plan was for X" notice shows once per
// (saved plan id, food type) per app session.
final Set<String> _mismatchNoticeShown = <String>{};

/// Test seam: clears the once-per-session mismatch notice record.
@visibleForTesting
void debugResetDietPlanMismatchNotices() => _mismatchNoticeShown.clear();

/// Test seam (Unit 3b §4): fresh generations since the last reset.
@visibleForTesting
int debugDietPlanGenerations = 0;

/// Test seam: a fixed plan seed instead of the day's (null in the app), so a
/// screen test does not depend on the day it runs (B-pass seat C finding 9).
@visibleForTesting
int? debugDietPlanSeedOverride;

/// Diet plan generator — FREE for everyone.
/// Generated from food database (zero API cost).
/// User can preview the plan, swap food items, save, and download as PDF (FREE).
class DietPlanScreen extends ConsumerStatefulWidget {
  const DietPlanScreen({super.key, this.fresh = false});
  final bool fresh; // AS4b-2: opens with a new plan, not the saved one

  @override
  ConsumerState<DietPlanScreen> createState() => _DietPlanScreenState();
}

class _DietPlanScreenState extends ConsumerState<DietPlanScreen> {
  late List<_MealPlan> _mealPlans;
  bool _saved = false;
  late bool _checkedSaved = widget.fresh;
  // Cached so _swapItem applies the SAME food-type rule as generation
  // (plan-review round 2, finding 5: a veg user could be offered chicken).
  // Read through the one normaliser (diet plan Unit 2a).
  FoodType _foodType = kDefaultFoodType;
  // True while a food-type change is being saved; chip taps are ignored.
  bool _changingFoodType = false;
  // Regenerate taps this session; folded into the generator seed.
  int _regenerations = 0;
  // Unit 3b §3.6: the strategy the last generation or load ASKED for
  // (planStrategyFor), what the shown plan was BUILT for, and a counter that
  // moves on every generation or load (an open swap sheet checks it).
  DietStrategy _requestedStrategy = DietStrategy.balanced;
  DietStrategy _planStrategy = DietStrategy.balanced;
  int _planEpoch = 0;
  // Unit 4a: whether the shown plan was built with Supplements active.
  bool _planSupplements = false;
  // goal-change-targets B4: the calorie / protein targets the shown plan was built for (null for a
  // plan saved before the stamp existed, and for a profile that cannot produce real targets).
  // Set by every generation and load; _savePlan writes exactly this, so a Save never launders a
  // stale plan with the new numbers.
  TargetStamp? _planStamp;
  // The (stamp, current) pair whose banner the user dismissed; the banner returns on a new pair.
  String? _dismissedStale;
  // Diet chart v3: the strategy a swap dropped the plan from (offers "Back
  // to"), and a guard so one pick, its PRO gate and its dialog run at a time.
  DietStrategy? _droppedFrom;
  bool _pickBusy = false;

  @override
  void initState() {
    super.initState();
    _mealPlans = [];
    if (DietStrategyFlags.enabled) {
      // Set now, so a change before the first generation is compared with
      // the strategy that generation will ask for (round 3 finding 4).
      _foodType = foodTypeOfProfile(UserRepository.instance.getProfile());
      _requestedStrategy = planStrategyFor(
          dietStrategyOfTargets(ref.read(macroTargetsProvider)), _foodType);
      ref.listenManual(macroTargetsProvider.select(dietStrategyOfTargets),
          (_, next) => _onEffectiveStrategy(next));
    }
    if (DietSupplementsFlags.enabled) {
      ref.listenManual(dietSupplementsActiveProvider,
          (_, next) => _onSupplementsActive(next));
    }
    // a2d9f4: the listeners above ignore the signed-out empty values, and a
    // select fires only on a CHANGE, so re-decide once the token is real again
    // (post-frame: the watched providers have rebuilt; no double generation).
    ref.listenManual(authUserIdTokenProvider, (prev, next) {
      if (prev != '<anon>' || next == '<anon>') return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (DietStrategyFlags.enabled) {
          _onEffectiveStrategy(
              dietStrategyOfTargets(ref.read(macroTargetsProvider)));
        }
        if (DietSupplementsFlags.enabled) {
          _onSupplementsActive(ref.read(dietSupplementsActiveProvider));
        }
      });
      WidgetsBinding.instance.scheduleFrame();
    });
    // Defer plan generation to after build so ref.read is available.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _generatePlan();
    });
  }

  /// A change of the EFFECTIVE strategy (a tap, Edit Profile, a PRO lapse
  /// or renewal): re-run the saved-plan check and generate, once.
  void _onEffectiveStrategy(DietStrategy effective) {
    // a2d9f4: the empty value served while signed out is not a user change.
    if (ref.read(authUserIdTokenProvider) == '<anon>') return;
    if (!dietPlanNeedsRegeneration(planEpoch: _planEpoch, effective: effective,
        foodType: _foodType, requested: _requestedStrategy)) return;
    _checkedSaved = false;
    _regenerations = 0;
    _generatePlan();
  }

  /// A change of the Supplements state (the switch, a PRO lapse or renewal,
  /// a date of birth edit): re-run the saved-plan check and generate, once.
  void _onSupplementsActive(bool active) {
    // a2d9f4: the signed-out empty value is not a change of the switch.
    if (ref.read(authUserIdTokenProvider) == '<anon>') return;
    if (!dietPlanNeedsRegenerationForSupplements(
        planEpoch: _planEpoch, planActive: _planSupplements, active: active)) {
      return;
    }
    _checkedSaved = false;
    _regenerations = 0;
    _generatePlan();
  }

  /// Set while a heal for this state is pending, so one stale build asks for
  /// one regeneration, never a loop.
  bool? _healedFor;

  /// The plan on screen must be the one built under the Supplements state the
  /// switch and the card show. The listener in initState normally
  /// regenerates on a change; this catches a change it did not deliver
  /// (founder, 2026-11-15: the card showed but the plan had no shake until
  /// Regenerate; the cause was not reproduced). The event says how often it
  /// happens. Idempotent: `dietPlanNeedsRegenerationForSupplements` decides.
  void _healSupplementsState() {
    if (!DietSupplementsFlags.enabled) return;
    final active = ref.watch(dietSupplementsActiveProvider);
    // a2d9f4: the signed-out value is not a state to heal (no event, no mark).
    if (ref.read(authUserIdTokenProvider) == '<anon>') return;
    if (_planEpoch == 0 || _planSupplements == active) {
      _healedFor = null;
      return;
    }
    if (_healedFor == active) return;
    _healedFor = active;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ErrorTelemetry.logEvent('diet_supplements_plan_healed',
          message: 'active=$active planBuiltActive=$_planSupplements'));
      _onSupplementsActive(ref.read(dietSupplementsActiveProvider));
    });
  }

  /// The Supplements state this build of the plan must follow (false with
  /// the kill switch off).
  bool _supplementsActive() =>
      DietSupplementsFlags.enabled && ref.read(dietSupplementsActiveProvider);

  void _generatePlan() {
    // Cache diet preference for the swap filter on BOTH paths (fresh +
    // saved-plan load) — B-pass finding 3: a vegan user loading a saved
    // plan otherwise got veg-filtered (dairy-allowed) swap alternatives.
    _foodType = foodTypeOfProfile(UserRepository.instance.getProfile());

    // Check for saved plan on first entry only. Obs 8 fix: load it
    // immediately instead of gating behind a dialog — the AppBar's
    // existing Regenerate (:498) and Save (:514) icons already give
    // the user both actions without a blocking modal.
    if (!_checkedSaved) {
      _checkedSaved = true;
      final savedPlan = UserRepository.instance.getSavedDietPlan();
      if (savedPlan != null) {
        if (savedPlanMatchesFoodType(savedPlan, _foodType) &&
            (!DietStrategyFlags.enabled ||
                savedPlanMatchesStrategy(savedPlan, _currentPlanStrategy())) &&
            savedPlanMatchesSupplements(savedPlan, _supplementsActive())) {
          _loadSavedPlan(savedPlan);
          return;
        }
        // Unit 2a: a plan saved for another food type is not shown.
        _generateFreshPlan();
        _noticeSavedPlanMismatch(savedPlan);
        return;
      }
    }

    _generateFreshPlan();
  }

  DietStrategy _currentPlanStrategy() => planStrategyFor(
      dietStrategyOfTargets(ref.read(macroTargetsProvider)), _foodType);

  void _noticeSavedPlanMismatch(Map<String, dynamic> savedPlan) {
    // Unit 3b §3.7: a plan of the same food type but another strategy gets
    // no notice (the PRO state may not be known yet at the first frame).
    if (savedPlanMatchesFoodType(savedPlan, _foodType)) return;
    final key = '${savedPlan['id']}|${_foodType.storageKey}';
    if (!_mismatchNoticeShown.add(key) || !mounted) return;
    final now = _foodType.label;
    // A plan saved before food types existed has no food_type to name.
    final first = savedPlan['food_type'] == null
        ? 'Your saved plan has foods outside $now.'
        : 'Your saved plan was for ${foodTypeOf(savedPlan['food_type']).label}.';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '$first Here is a $now plan; save to keep it.',
          style: AppTypography.body.copyWith(fontSize: 13),
        ),
        backgroundColor: AppColors.card,
      ),
    );
  }

  /// The Diet Plan screen's food-type selector: one write door
  /// (UserProfileNotifier.setFoodType), then a fresh, unsaved plan.
  Future<void> _changeFoodType(FoodType next) async {
    if (_changingFoodType || next == _foodType) return;
    setState(() => _changingFoodType = true);
    try {
      final applied =
          await ref.read(userProfileProvider.notifier).setFoodType(next);
      if (!mounted) return;
      // B-pass finding 2: a call dropped by an account change wrote nothing;
      // never announce a plan for a type that is not stored.
      if (!applied) {
        _showFoodTypeChangeFailed();
        return;
      }
      setState(() => _foodType = next);
      _generateFreshPlan();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Plan rebuilt for ${next.label}. Save to keep it.',
            style: AppTypography.body.copyWith(fontSize: 13),
          ),
          backgroundColor: AppColors.card,
        ),
      );
    } catch (e, st) {
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'diet_plan_food_type_change'));
      // The chips still show the old type (nothing changed); say so.
      if (mounted) _showFoodTypeChangeFailed();
    } finally {
      if (mounted) setState(() => _changingFoodType = false);
    }
  }

  void _showFoodTypeChangeFailed() {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          "Couldn't change the food type. Try again.",
          style: AppTypography.body.copyWith(fontSize: 13),
        ),
        backgroundColor: AppColors.card,
      ),
    );
  }

  void _generateFreshPlan() {
    final targets = ref.read(macroTargetsProvider);
    final calorieTarget = targets['calories']?.round() ?? 2400;
    final proteinTarget = targets['protein']?.round() ?? 184;

    // The food type from the Hive profile, through the one normaliser
    // (diet plan Unit 2a; default Non-veg).
    final profile = UserRepository.instance.getProfile() ?? const {};
    _foodType = foodTypeOfProfile(profile);

    // Same plan all day on open; each Regenerate tap moves to the next seed
    // (before Unit 1 the tap reused the day's seed and showed the same plan).
    final seed = debugDietPlanSeedOverride == null
        ? dietPlanSeed(DateTime.now(), _regenerations)
        : debugDietPlanSeedOverride! + 7919 * _regenerations;

    // Diet plan Unit 1: the curated, catalog-only generator, unless the
    // local kill switch routes back to the legacy one (DietPlanFlags).
    // Unit 3b §3.6: the strategy and carb target to build for (Balanced and
    // none with the flag off).
    final request = dietPlanRequestFor(targets: targets, foodType: _foodType,
        profile: profile, enabled: DietStrategyFlags.enabled);
    final inputs = DietPlanInputs(
      calorieTarget: calorieTarget,
      proteinTarget: proteinTarget,
      dietPreference: _foodType.storageKey,
      // Same source as DailyNutritionData.fiberTarget: no second default.
      fiberTarget: fiberTargetOf(profile).round(),
      seed: seed,
      strategy: request.strategy,
      carbTarget: request.carbTarget,
      usualFoods: usualFoodsForPlan(_foodType, request),
    );
    final built = DietPlanFlags.curatedEnabled
        ? CuratedDietPlanGenerator.instance.generatePlan(inputs)
        : (meals: DietPlanGenerator.instance.generate(inputs),
            builtFor: DietStrategy.balanced);

    // Unit 4a: one scoop of the shake in the evening slot when Supplements
    // are active and the day falls short (diet_plan_shake.dart).
    final withSupplements = _supplementsActive();
    final meals = withSupplements
        ? addProteinShake(
            meals: built.meals,
            proteinTarget: proteinTarget,
            calorieTarget: calorieTarget,
            row: FoodRepository.instance.getById(shakeFoodIdFor(_foodType)))
        : built.meals;

    debugDietPlanGenerations++;
    _mealPlans = meals.map(_servicePlanToScreenPlan).toList();
    _planSupplements = withSupplements;
    _planStamp = resolveBaseMacroPack(UserRepository.instance.getProfile()) == null
        ? null
        : (calories: calorieTarget, protein: proteinTarget);
    _requestedStrategy = request.strategy;
    _planStrategy = built.builtFor;
    _droppedFrom = null;
    _planEpoch++;
    if (mounted) setState(() => _saved = false);
  }

  /// Adapts the public DietMealPlan into the screen's private _MealPlan so
  /// the rest of the screen (swap UI, save UI, PDF export) keeps working.
  _MealPlan _servicePlanToScreenPlan(DietMealPlan svc) => _MealPlan(
        name: svc.name,
        slotKey: svc.slotKey,
        items: svc.items
            .map((i) => _PlanFoodItem(
                  foodId: i.foodId,
                  name: i.name,
                  servingDesc: i.servingDesc,
                  servingG: i.servingG,
                  calories: i.calories,
                  protein: i.protein,
                  carbs: i.carbs,
                  fat: i.fat,
                  category: i.category,
                  role: i.role,
                ))
            .toList(),
        targetCalories: svc.targetCalories,
        targetProtein: svc.targetProtein,
      );

  void _savePlan() {
    final now = DateTime.now();
    final planData = {
      'id': 'diet_plan_${now.millisecondsSinceEpoch}',
      'created_at': now.toIso8601String(),
      // Unit 2a: the food type the plan was built for (a plan of another
      // type is not loaded or used for hints, savedPlanMatchesFoodType).
      'food_type': _foodType.storageKey,
      // Unit 4a: stamped only when the plan was built with Supplements
      // active (savedPlanMatchesSupplements reads it).
      if (_planSupplements) 'diet_supplements': true,
      // goal-change-targets B4: the targets this plan was built for (omitted when unknown).
      if (_planStamp case final stamp?) ...{
        kDietTargetCaloriesKey: stamp.calories,
        kDietTargetProteinKey: stamp.protein,
      },
      // Stamped only with the flag on: the strategy the plan was BUILT for
      // (Unit 3b §3.6; savedPlanMatchesStrategy reads it).
      if (DietStrategyFlags.enabled) 'diet_strategy': _planStrategy.storageKey,
      if (DietStrategyFlags.enabled)
        'diet_strategy_requested': _requestedStrategy.storageKey,
      'meals': _mealPlans
          .map((m) => {
                'name': m.name,
                'items': m.items
                    .map((i) => {
                          'food_id': i.foodId,
                          'name': i.name,
                          'serving_desc': i.servingDesc,
                          'serving_g': i.servingG,
                          'calories': i.calories,
                          'protein': i.protein,
                          'carbs': i.carbs,
                          'fat': i.fat,
                          'category': i.category,
                        })
                    .toList(),
              })
          .toList(),
    };

    UserRepository.instance.saveDietPlan(planData);

    // Push plan to cloud so it survives reinstall (migration 048).
    unawaited(SyncService.instance.syncSavedDietPlan(planData));

    // AH.5 — refresh the nutrition screen's "From Your Diet Plan" hints
    // so a freshly-saved plan shows up on empty meal slots immediately.
    ref.invalidate(dietPlanProvider);

    setState(() => _saved = true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Diet plan saved to your device',
          style: AppTypography.body.copyWith(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
        ),
        backgroundColor: AppColors.card,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        duration: const Duration(seconds: 4),
        persist: false, // OI-676
        action: SnackBarAction(
          label: 'SHARE AS PDF',
          textColor: AppColors.accent,
          onPressed: _sharePlanAsPdf,
        ),
      ),
    );
  }

  void _loadSavedPlan(Map<String, dynamic> planData) {
    final meals = (planData['meals'] as List?) ?? [];
    _mealPlans = meals.map((m) {
      final mealMap = Map<String, dynamic>.from(m as Map);
      final items = ((mealMap['items'] as List?) ?? []).map((i) {
        final item = Map<String, dynamic>.from(i as Map);
        return _PlanFoodItem(
          foodId: item['food_id'] as String? ?? '',
          name: item['name'] as String? ?? '',
          servingDesc: item['serving_desc'] as String? ?? '',
          // 0 = unknown (a legacy row without it): the Grams label then falls
          // back to the Portions text instead of printing a made-up 100 g.
          servingG: (item['serving_g'] as num?)?.toDouble() ?? 0,
          calories: (item['calories'] as num?)?.toInt() ?? 0,
          protein: (item['protein'] as num?)?.toInt() ?? 0,
          carbs: (item['carbs'] as num?)?.toInt() ?? 0,
          fat: (item['fat'] as num?)?.toInt() ?? 0,
          category: item['category'] as String? ?? '',
        );
      }).toList();
      final name = mealMap['name'] as String? ?? '';
      return _MealPlan(
        name: name,
        // The saved JSON stores only the meal name; the swap sheet needs the
        // slot (diet plan Unit 1).
        slotKey: kDietMealNameToSlotKey[name],
        items: items,
        targetCalories: 0,
        targetProtein: 0,
      );
    }).toList();
    // Unit 3b §3.6: the stamp (absent = Balanced) is what this plan was
    // built for; only a matching plan is loaded with the flag on.
    // Flag off: Balanced, as before 3b (round 4 finding 1).
    _planStrategy = DietStrategyFlags.enabled
        ? dietStrategyOf(planData['diet_strategy'])
        : DietStrategy.balanced;
    _requestedStrategy = _currentPlanStrategy();
    _droppedFrom = null;
    _planSupplements =
        DietSupplementsFlags.enabled && planData['diet_supplements'] == true;
    _planStamp = dietTargetStampOfSaved(planData);
    _planEpoch++;
    if (mounted) setState(() => _saved = true);
  }

  /// The note under the header when the plan differs from the strategy in
  /// effect (Unit 3b §3.6); null with the flag off or when they agree.
  String? _planNote(Map<String, double> targets) => DietStrategyFlags.enabled
      ? dietPlanStrategyNote(
          planStrategy: _planStrategy,
          effective: dietStrategyOfTargets(targets),
          foodType: _foodType)
      : null;

  Future<void> _sharePlanAsPdf() async {
    if (_mealPlans.isEmpty) return;

    try {
    final targets = ref.read(macroTargetsProvider);
    final calorieTarget = targets['calories']?.round() ?? 2400;
    final proteinTarget = targets['protein']?.round() ?? 184;
    final carbTarget = targets['carbs']?.round() ?? 0;
    final fatTarget = targets['fat']?.round() ?? 0;
    final fiberTarget = fiberTargetOf(UserRepository.instance.getProfile()).round();

    final Uint8List bytes = await buildDietPlanPdf(
      meals: [
        for (final meal in _mealPlans)
          (
            name: meal.name,
            items: [
              for (final item in meal.items)
                (
                  name: item.name,
                  servingDesc: servingLabelFor(item.foodId, item.servingDesc,
                      item.servingG, ref.read(dietServingViewProvider)),
                  calories: item.calories,
                  protein: item.protein,
                  carbs: item.carbs,
                  fat: item.fat,
                ),
            ],
          ),
      ],
      foodTypeLabel: _foodType.label,
      // Round 3 finding 1: the strategy the PLAN was built for, plus the
      // note when it differs from the targets' strategy.
      strategyLabel: dietPlanPdfStrategyLabel(_planStrategy),
      planNote: _planNote(targets),
      calorieTarget: calorieTarget,
      proteinTarget: proteinTarget,
      carbTarget: carbTarget,
      fatTarget: fatTarget,
      fiberTarget: fiberTarget,
      now: DateTime.now(),
      supplements: _planSupplements ? supplementCardFor(_foodType) : null,
      planTotalLine: _planTotalLine(targets),
    );
    await Share.shareXFiles(
      [XFile.fromData(bytes, name: 'icanbefitter_diet_plan.pdf', mimeType: 'application/pdf')],
      subject: 'ICANBEFITTER Diet Plan',
    );
    } catch (e) {
      final errStr = e.toString();
      final clipped = errStr.length > 500 ? errStr.substring(0, 500) : errStr;
      unawaited(ErrorTelemetry.logEvent('nutrition_diet_plan_pdf_export_failed',
          message: clipped));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to generate PDF',
              style: AppTypography.bodySm),
            backgroundColor: AppColors.red,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final targets = ref.watch(macroTargetsProvider);
    _healSupplementsState();
    ref.watch(dietServingViewProvider); // rows below read it (OI-517)

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.header,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: AppColors.textPrimary),
          onPressed: () => context.go('/nutrition'),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Diet chart',
              style: AppTypography.body.copyWith(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
            ),
            Text(
              withDietStrategyTag(
                  _foodType.shortLabel, dietStrategyOfTargets(targets)),
              key: const ValueKey('diet_plan_food_type_tag'),
              style: AppTypography.body.copyWith(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                  color: AppColors.accent),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh,
                color: AppColors.textSecondary, size: 22),
            onPressed: () {
              _regenerations++;
              _generateFreshPlan();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    'Plan regenerated!',
                    style: AppTypography.body.copyWith(fontSize: 13),
                  ),
                  backgroundColor: AppColors.card,
                ),
              );
            },
          ),
          IconButton(
            icon: Icon(
              _saved ? Icons.check_circle : Icons.save_outlined,
              color: _saved ? AppColors.green : AppColors.accent,
              size: 22,
            ),
            onPressed: _savePlan,
          ),
        ],
      ),
      body: _mealPlans.isEmpty
          ? const Center(
              child: CircularProgressIndicator(
                  color: AppColors.accent, strokeWidth: 2))
          : SafeArea(
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.screenPadding),
                children: [
                  DietPlanSettingsRow(
                    foodType: _foodType,
                    foodTypeEnabled: !_changingFoodType,
                    onFoodType: _changeFoodType,
                  ),
                  const SizedBox(height: 12),
                  DietPlanTdeeCard(targets: targets),
                  const SizedBox(height: 8),
                  DietPlanMacroTargetsCard(targets: targets),
                  if (_planNote(targets) case final note?) ...[
                    const SizedBox(height: 8),
                    Text(note,
                        key: const ValueKey('diet_plan_strategy_note'),
                        style: AppTypography.body.copyWith(
                            fontSize: 13, color: AppColors.textDim)),
                  ],
                  if (_staleBanner(targets) case final banner?) ...[
                    const SizedBox(height: 8),
                    banner,
                  ],
                  const UsualFoodsLine(),
                  const SizedBox(height: 12),
                  ..._mealPlans.asMap().entries.map((entry) {
                    return Padding(
                      padding:
                          const EdgeInsets.only(bottom: AppSpacing.gridGap),
                      child: _buildMealCard(entry.key, entry.value),
                    );
                  }),
                  _buildTotalsRow(targets),
                  const SizedBox(height: AppSpacing.gridGap),
                  // The daily supplement card sits under the meals, collapsed
                  // to one line (the switch stays with the other settings).
                  if (DietSupplementsFlags.enabled) const DietSupplementCardSection(),
                  const SizedBox(height: 24),
                ],
              ),
            ),
    );
  }

  Widget _buildMealCard(int mealIndex, _MealPlan meal) {
    final totalCals =
        meal.items.fold<int>(0, (sum, i) => sum + i.calories);
    final totalProtein =
        meal.items.fold<int>(0, (sum, i) => sum + i.protein);

    return Container(
      padding: const EdgeInsets.all(AppSpacing.cardPadding),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppRadius.cardM),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(meal.name, style: AppTypography.titleS),
              Text(
                '$totalCals kcal \u00B7 P ${totalProtein}g',
                style: AppTypography.bodySm.copyWith(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.accent),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (meal.items.isEmpty)
            Text(
              'No suggestions available',
              style: AppTypography.bodyS
                  .copyWith(color: AppColors.textSecondary),
            )
          else
            ...meal.items.asMap().entries.map((entry) {
              final item = entry.value;
              return Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            style: AppTypography.body.copyWith(fontSize: 13, fontWeight: FontWeight.w400, color: AppColors.textPrimary),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            '${servingLabelFor(item.foodId, item.servingDesc, item.servingG, ref.read(dietServingViewProvider))} \u00B7 P${item.protein}g C${item.carbs}g F${item.fat}g',
                            style: AppTypography.monoXs.copyWith(color: AppColors.textDim),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '${item.calories} kcal',
                      style: AppTypography.bodySm.copyWith(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.warn),
                    ),
                    // Unit 4a: the protein shake has no alternatives (it is
                    // not a catalog food), so it has no swap icon.
                    if (!isSupplementShake(item.foodId)) ...[
                      const SizedBox(width: 6),
                      GestureDetector(
                        onTap: () => _swapItem(mealIndex, entry.key),
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            color: AppColors.input,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: const Icon(
                            Icons.swap_horiz,
                            size: 12,
                            color: AppColors.accent,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}

// ── Data Models ─────────────────────────────────────────────────
