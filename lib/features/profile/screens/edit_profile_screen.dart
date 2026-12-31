import 'package:icanbefitter/core/router/landing.dart';
import 'package:icanbefitter/shared/widgets/landing_anchor.dart';
import 'package:icanbefitter/core/constants/purchase_mode.dart';
import 'package:icanbefitter/core/copy/purchase_copy.dart';
import 'package:icanbefitter/core/router/tab_reset.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show setEquals, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/health_write_service.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/services/subscription_service.dart';
import 'package:icanbefitter/core/constants/diet_strategies.dart';
import 'package:icanbefitter/core/constants/food_types.dart';
import 'package:icanbefitter/core/constants/app_constants.dart';
import 'package:icanbefitter/core/constants/fitness_goals.dart';
import 'package:icanbefitter/core/services/legacy_goal_healer.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/features/onboarding/target_weight_check.dart';
import 'package:icanbefitter/features/onboarding/widgets/target_weight_dialog.dart';
import 'package:icanbefitter/features/profile/providers/profile_surface_invalidation.dart';
import 'package:icanbefitter/features/profile/services/lost_body_fat_result.dart';
import 'package:icanbefitter/features/profile/widgets/free_body_fat_dialog.dart';
import 'package:icanbefitter/features/profile/services/body_composition_stats.dart';
import 'package:icanbefitter/features/profile/services/body_fat_save.dart';
import 'package:icanbefitter/features/profile/providers/body_fat_prompt_provider.dart';
import 'package:icanbefitter/features/profile/providers/measurement_flag_provider.dart';
import 'package:icanbefitter/features/profile/widgets/body_measurements_sheet.dart';
import 'package:icanbefitter/core/copy/measurement_copy.dart';
import 'package:icanbefitter/core/utils/tape_body_fat.dart';
import 'package:icanbefitter/core/utils/measurement_units.dart';
import 'package:icanbefitter/features/profile/services/goal_change_patch.dart';
import 'package:icanbefitter/core/copy/target_impact_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/features/profile/services/target_impact.dart';
import 'package:icanbefitter/features/profile/widgets/target_impact_dialog.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/utils/age_floor.dart';
import 'package:icanbefitter/core/utils/bmr_calculator.dart';
import 'package:icanbefitter/core/utils/equipment_vocab.dart';
import 'package:icanbefitter/core/utils/injury_vocab.dart';
import 'package:icanbefitter/core/utils/name_format.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';
import 'package:icanbefitter/core/utils/clock_text.dart';
import 'package:icanbefitter/core/router/push_tap.dart';
import 'package:icanbefitter/shared/widgets/diet_strategy_chips.dart';
import 'package:icanbefitter/shared/widgets/wardroom/ward_number_input.dart';
import 'package:icanbefitter/shared/widgets/diet_strategy_notes.dart';
import 'package:icanbefitter/shared/widgets/food_type_chips.dart';
import 'package:icanbefitter/shared/widgets/paywall_sheet.dart';
import 'package:icanbefitter/shared/widgets/responsive_picker_builder.dart';
import 'package:icanbefitter/shared/widgets/workout_time_sheet.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/nutrition/services/diet_strategy_actions.dart';
import 'package:icanbefitter/features/nutrition/services/diet_strategy_flags.dart';
import 'package:icanbefitter/features/profile/services/profile_target_recompute.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/core/services/workout_schedule_service.dart';
import '../providers/profile_provider.dart';
import 'package:icanbefitter/core/constants/equipment_defaults.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/session_budget.dart';
import 'package:icanbefitter/features/train/services/chosen_training_days.dart';
import 'package:icanbefitter/features/ai_coach/services/free_ai_gate.dart';
import 'package:intl/intl.dart' show DateFormat;

/// Unit 3B (d4 / d69 / d71 / d72): Edit Profile's goal and physique-focus seed. The form opens on the HEALED values
/// (`legacyGoalPatch`: a stored strength opens on Build, with the Strength focus when the focus was Balanced or empty;
/// recompose on Cut), and a goal still not selectable (junk, null) on Maintain, so a save never writes a legacy or
/// junk goal back. The originals are the RAW stored values, so `computePlanChanged` sees the change and the
/// reschedule is offered.
@visibleForTesting
({String goal, String focus, String originalGoal, String originalFocus}) goalFormSeed(Map<dynamic, dynamic> profile) {
  final rawGoal = (profile['primary_goal'] as String?) ?? 'general_fitness';
  final rawFocus = (profile['physique_focus'] as String?) ?? 'balanced';
  final patch = legacyGoalPatch(profile);
  final healed = (patch?['primary_goal'] as String?) ?? rawGoal;
  return (
    goal: FitnessGoals.isSelectable(healed) ? healed : 'general_fitness',
    focus: (patch?['physique_focus'] as String?) ?? rawFocus,
    originalGoal: rawGoal,
    originalFocus: rawFocus,
  );
}

/// Unit 3B: a goal named in the reschedule prompt's change list: the FitnessGoals label (a legacy original keeps its
/// own, e.g. Strength), else the raw token (never `null`).
@visibleForTesting
String goalChangeLabel(String token) => FitnessGoals.isKnown(token) ? FitnessGoals.label(token) : token;

/// OI-488 (Unit 3B, founder d70): the session lengths Edit Profile offers for the in-form experience level: 30 / 45 /
/// 60, and 90 for `advanced` only (the PROFILE level, as `SessionBudget.minutesForLevel` reads it).
@visibleForTesting
List<int> sessionDurationOptions(String experience) =>
    SessionBudget.lengthsFor(experience);

/// OI-488 (Unit 3B): the selected session length after the experience chip changes to [experience]: above 60 below
/// advanced becomes [SessionBudget.maxMinutesBelowAdvanced] (the rule `SessionBudget.minutesForLevel` applies to the
/// stored value); anything else is kept.
@visibleForTesting
int? sessionDurationForExperience(int? selected, String experience) =>
    experience != 'advanced' && selected != null && selected > SessionBudget.maxMinutesBelowAdvanced
        ? SessionBudget.maxMinutesBelowAdvanced
        : selected;

class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _heightController;
  late final TextEditingController _weightController;
  late final TextEditingController _targetWeightController;
  late final TextEditingController _cityController;
  late final TextEditingController _phoneController;

  String _gender = 'male';
  String _goal = 'general_fitness';
  String _equipment = 'full_gym';
  List<String> _equipmentExclusions = <String>[]; // ⑥ C1 — items excluded from the tier
  List<String> _equipmentOwned = <String>[]; // ⑦ OI-89 — items owned BEYOND the tier
  List<String> _originalEquipmentOwned = <String>[];
  int _daysPerWeek = 4;
  String _lifestyleActivity = 'desk_job';
  // Diet plan Unit 2a: the food type, read through the one normaliser so a
  // stored legacy spelling (`vegetarian`, `keto`) highlights the right chip.
  FoodType _foodType = kDefaultFoodType;
  // Diet plan Unit 3a: seeded from the EFFECTIVE strategy (the one the shown
  // targets were made for), so an unrelated save by a lapsed user never
  // compares Balanced against a stored, paused choice (plan §3.4).
  DietStrategy _dietStrategy = kDefaultDietStrategy;
  DietStrategy _originalDietStrategy = kDefaultDietStrategy;
  String _pacePreference = 'balanced'; // Bug #24
  int? _sessionDuration; // 30, 45, 60, 90

  /// A length is stored, or was tapped here. Without it the plan's default is
  /// never written as if the user had chosen it (web check O14).
  bool _sessionChosen = false;
  String _physiqueFocus = 'balanced'; // balanced, glutes_legs, chest_shoulders_arms, strength
  String _fitnessExperience = 'intermediate'; // beginner, intermediate, advanced
  List<String> _injuries = ['none'];

  // Added 2026-04-18: date of birth + wake-up time were collected during
  // onboarding but had no edit surface, so users couldn't retroactively
  // fill them. Observed: profile completeness stuck at 94% because DOB
  // was still null on a post-onboarding account.
  DateTime? _dateOfBirth; // stored as ISO date string in Hive/Supabase
  TimeOfDay? _wakeUpTime; // stored as 'HH:MM:SS' string in Hive/Supabase
  TimeOfDay? _preferredWorkoutTime; // stored as 'HH:MM' string in Hive/Supabase
  late final TextEditingController _bodyFatController;
  String? _bodyFatAssessedAt;
  // What the form last took from the profile for the body-fat field and its
  // assessed date. Save writes either key only when the form's value differs, so
  // an untouched form never writes an older value over a result stored while it
  // was open.
  String _seededBfText = '';
  /// The midpoint of the photo estimate put in the field, if one was.
  double? _photoBodyFat;
  String? _seededBfAssessedAt;
  ProviderSubscription<Map<String, dynamic>>? _bodyFatSub;
  bool _isAssessingBf = false;
  bool _isSaving = false;
  Map<String, dynamic> _profileAtOpen = const <String, dynamic>{};
  late bool _isMetric; // true = KG/CM, false = LBS/IN

  // Track original plan-affecting values for rescheduling detection.
  // V4 pipeline plan-driving inputs (per lib/shared/repositories/plan_engine/CLAUDE.md + plan_engine/):
  //   daysPerWeek + goal + equipment + fitness_experience drive the split
  //   resolver + volume filter + exercise selector. injuries drive the
  //   exercise-selector exclusion masks. physique_focus drives +1 set on
  //   matching exercises via PeriodizationEngine (⑤ Batch 4, LIVE since
  //   2026-09-16 — OI-53 batch 2, kill-switch disable_physique_focus_bringup).
  //   session_duration_minutes is the session length the plan is sized to (B2,
  //   flipped ON 2026-11-02). ALL must trigger reschedule on change.
  late int _originalDaysPerWeek;
  late String _originalGoal;
  late String _originalEquipment;
  late List<String> _originalEquipmentExclusions; // ⑥ C1
  late String _originalFitnessExperience;
  late int? _originalSessionDuration;
  late String _originalPhysiqueFocus;
  late List<String> _originalInjuries;

  /// a2b-2 (single-owner batch, 2026-09-27): captured so a SAVE that
  /// actually changes diet_preference / lifestyle_activity locks that field
  /// against later AI-coach-extraction overwrite (migration 148). A field
  /// re-saved with its UNCHANGED value is deliberately NOT locked — locking
  /// is meant to fire on a real edit, not on every save of the screen.
  late FoodType _originalFoodType;
  late String _originalLifestyleActivity;

  /// b3c9d4 — what we last wrote into [_nameController] ourselves. Used to
  /// tell an untouched field from one the user has edited.
  String _seededName = '';

  /// b3c9d4 (round-2 review finding 2) — set the moment the user actually
  /// CHANGES the name text. Inferring "untouched" from `text == _seededName`
  /// could not see a user who retypes the identical string, and would then
  /// overwrite their deliberate re-entry. A controller listener also fires on
  /// cursor/selection moves, so the listener compares text before flagging.
  bool _userEditedName = false;

  /// True only while THIS class writes _nameController.text, so our own heal
  /// write is never mistaken for a user edit.
  bool _applyingNameHeal = false;
  ProviderSubscription<Map<String, dynamic>>? _nameHealSub;

  // OI-191: what the form itself put in the weight and target fields, and the
  // exact kg behind that text. `_save` reads a field whose text still equals its
  // initial text as the stored kg (imperial fields show whole pounds, so
  // re-converting them drifts). They are captured AFTER any prefill and updated
  // together with every later prefill, so an untouched prefilled target saves
  // exactly the seed.
  late String _initialWeightText;
  late String _initialTargetText;
  double? _storedWeightKg;
  double? _storedTargetKg;
  /// The target the profile held when the form opened (restored when a goal
  /// round trip comes back to a goal it fits).
  double? _originalStoredTargetKg;
  /// The target field still holds a value the form prefilled, not a typed one.
  bool _targetIsPriorPrefill = false;

  // Unit 3B (founder d69 / d73): the goals a user can choose, named from the one
  // FitnessGoals table (Build / Cut / Maintain). Strength and Recomposition are
  // stored legacy values only (LegacyGoalHealer moves them).
  static final Map<String, String> _goals = {
    for (final t in FitnessGoals.selectableTokens) t: FitnessGoals.label(t),
  };

  static const _equipmentOptions = {
    'bodyweight': 'Bodyweight Only',
    'home_dumbbells': 'Home Dumbbells',
    'basic_gym': 'Basic Gym',
    'full_gym': 'Full Gym',
  };

  @override
  void initState() {
    super.initState();
    _isMetric = UserRepository.instance.getUnitsMetric();
    final profile = ref.read(userProfileProvider);
    // goal-change-targets B3: the profile as the form OPENED, so Save's "Targets updated" dialog
    // also reports a body-fat assessment persisted while the form was open (that door recomputes
    // nothing and Save applies it).
    _profileAtOpen = Map<String, dynamic>.from(profile);

    final fullNameAtRead = profile['full_name'] as String?;
    // APK Test #12.8 — probe for "edit profile shows blank name even
    // though user definitely entered one". Surfaces same class as
    // founder's home greeting "USER" observation but at the edit
    // surface (a different code path / Hive read).
    if (fullNameAtRead == null ||
        fullNameAtRead.trim().isEmpty ||
        fullNameAtRead == 'User') {
      unawaited(ErrorTelemetry.logEvent(
        'profile_full_name_empty_at_read',
        message: 'reader=edit_profile rawName=${fullNameAtRead ?? "<null>"}',
      ));
    }
    _nameController =
        TextEditingController(text: fullNameAtRead ?? '');
    // b3c9d4 (round-1 review finding 5) — a TextEditingController seeded once
    // here does NOT react to userProfileProvider healing later. If the
    // background restore lands while this screen is already open, the field
    // stays blank for as long as it stays open — and _save() hard-refuses an
    // empty name, so the user cannot save ANY profile edit until they
    // navigate away and back. Re-seed when the name arrives, but ONLY while
    // the field still holds exactly what we seeded: an in-progress edit is
    // never clobbered.
    _seededName = fullNameAtRead ?? '';
    _nameController.addListener(() {
      if (_applyingNameHeal) return;
      if (_nameController.text == _seededName) return; // selection move only
      _userEditedName = true;
    });
    _nameHealSub = ref.listenManual<Map<String, dynamic>>(
      userProfileProvider,
      (prev, next) {
        if (!mounted) return;
        final healed = next['full_name'] as String?;
        if (healed == null || healed.trim().isEmpty) return;
        if (_userEditedName) return; // a real edit — never clobber it
        if (_nameController.text == healed) return;
        _applyingNameHeal = true;
        _seededName = healed;
        _nameController.text = healed;
        _applyingNameHeal = false;
      },
    );

    // Convert height/weight values to the user's preferred units for display.
    // Storage is always metric (cm, kg); we convert on the way in and out.
    final heightCmRaw = (profile['height_cm'] as num?)?.toDouble();
    final weightKgRaw = (profile['current_weight_kg'] as num?)?.toDouble();
    final targetKgRaw = (profile['target_weight_kg'] as num?)?.toDouble();

    _heightController = TextEditingController(
        text: heightCmRaw == null
            ? ''
            : _isMetric
                ? heightCmRaw.toStringAsFixed(0)
                : (heightCmRaw / 2.54).toStringAsFixed(1));
    _weightController = TextEditingController(
        text: weightKgRaw == null
            ? ''
            : _isMetric
                ? weightKgRaw.toStringAsFixed(1)
                : (weightKgRaw * 2.20462).toStringAsFixed(0));
    _targetWeightController = TextEditingController(
        text: targetKgRaw == null
            ? ''
            : _isMetric
                ? targetKgRaw.toStringAsFixed(1)
                : (targetKgRaw * 2.20462).toStringAsFixed(0));

    _cityController =
        TextEditingController(text: profile['city'] as String? ?? '');
    _phoneController =
        TextEditingController(text: profile['phone'] as String? ?? '');

    _gender = (profile['gender'] as String?) ?? 'male';
    // Unit 3B (d4 / d71 / d72): the form opens on the HEALED goal and focus (a
    // stored strength opens on Build, with the Strength focus when the focus was
    // Balanced or empty; recompose on Cut), and anything still not selectable on
    // Maintain, so a save never writes a legacy or junk goal back. The `_original*`
    // values below stay the RAW stored ones, so the change is seen and the
    // reschedule offered.
    final goalSeed = goalFormSeed(profile);
    _goal = goalSeed.goal;
    _equipment = equipmentAccessOf(profile);
    // ⑥ C1 — crash-safe seed (fromProfile handles List / bare-String / null →
    // canonical List; never `as List`). The tier-change onChanged prunes stale.
    _equipmentExclusions =
        EquipmentVocab.fromProfile(profile['equipment_exclusions']);
    // ⑦ OI-89 — the ADD half. sanitizedOwned drops `none`/`bodyweight`, which
    // every tier already grants, so "owning" them could never widen anything.
    _equipmentOwned = EquipmentVocab.sanitizedOwned(profile['equipment_owned']);
    _daysPerWeek = (profile['days_per_week'] as num?)?.toInt() ?? 4;
    _lifestyleActivity =
        (profile['lifestyle_activity'] as String?) ?? 'desk_job';
    // Theme C · Test #8 — Indian-first default; matches onboarding's
    // implicit default which already writes 'veg' for new users.
    _foodType = foodTypeOfProfile(profile);
    // B-pass seat A finding 2: no new provider read with the flag off.
    _dietStrategy = DietStrategyFlags.enabled
        ? dietStrategyOfTargets(ref.read(macroTargetsProvider))
        : kDefaultDietStrategy;
    _pacePreference = (profile['pace_preference'] as String?) ?? 'balanced'; // Bug #24
    // A legacy/restored profile missing the field lands on the engine's own
    // default (60, B2 Ruling 7; it was 90 under Theme C · Test #8). The saved
    // value is read through the same resolution the generator uses, so a JSON
    // double such as 90.0 is a number here and not a cast error. The nine live
    // rows already stamped 90 keep 90.
    _sessionDuration = SessionBudget.initialSessionDuration(profile);
    _sessionChosen = profile['session_duration_minutes'] != null;
    _physiqueFocus = goalSeed.focus;
    _fitnessExperience = (profile['fitness_experience'] as String?) ?? 'intermediate';
    final rawInjuries = profile['injuries'];
    if (rawInjuries is List && rawInjuries.isNotEmpty) {
      // U1 read-side alias: canonicalize legacy/stored values (e.g. `back` →
      // `lower_back`) so the renamed chips render SELECTED and a save re-writes
      // the canonical token. Unmappable/`none` normalize away → ['none'].
      final normalized =
          InjuryVocab.normalize(rawInjuries.map((e) => e.toString()));
      _injuries = normalized.isEmpty ? ['none'] : normalized;
    } else {
      _injuries = ['none'];
    }
    final bfPercent = profile['body_fat_percent'];
    _seededBfText = bfPercent != null ? bfPercent.toString() : '';
    _bodyFatController = TextEditingController(text: _seededBfText);
    _bodyFatAssessedAt = profile['body_fat_assessed_at'] as String?;
    _seededBfAssessedAt = _bodyFatAssessedAt;
    _bodyFatSub = ref.listenManual<Map<String, dynamic>>(
      userProfileProvider,
      (prev, next) {
        if (mounted) _followStoredBodyFat(next);
      },
    );

    // Date of birth: stored as "YYYY-MM-DD" string. Parse if present.
    final dobStr = (profile['date_of_birth'] as String?)?.trim() ?? '';
    if (dobStr.isNotEmpty) {
      _dateOfBirth = DateTime.tryParse(dobStr);
    }

    // Wake-up time: stored as "HH:MM" or "HH:MM:SS" string. Parse if present.
    final wakeStr = (profile['wake_up_time'] as String?)?.trim() ?? '';
    if (wakeStr.isNotEmpty) {
      final parts = wakeStr.split(':');
      if (parts.length >= 2) {
        final h = int.tryParse(parts[0]);
        final m = int.tryParse(parts[1]);
        if (h != null && m != null) {
          _wakeUpTime = TimeOfDay(hour: h, minute: m);
        }
      }
    }

    // Preferred workout time: stored as "HH:MM" or "HH:MM:SS" string. Parse if present.
    final pwtStr = (profile['preferred_workout_time'] as String?)?.trim() ?? '';
    if (pwtStr.isNotEmpty) {
      final parts = pwtStr.split(':');
      if (parts.length >= 2) {
        final h = int.tryParse(parts[0]);
        final m = int.tryParse(parts[1]);
        if (h != null && m != null) {
          _preferredWorkoutTime = TimeOfDay(hour: h, minute: m);
        }
      }
    }

    // Capture original values for rescheduling detection.
    // _injuries is captured as List.of(...) so later edits via the chip
    // row don't mutate the original snapshot (List references are aliased
    // in Dart; without List.of we'd compare a list to itself).
    _originalDaysPerWeek = _daysPerWeek;
    _originalGoal = goalSeed.originalGoal; // Unit 3B: RAW (see goalFormSeed)
    _originalEquipment = _equipment;
    _originalEquipmentExclusions = List<String>.of(_equipmentExclusions); // ⑥ C1
    _originalEquipmentOwned = List<String>.of(_equipmentOwned); // ⑦ OI-89
    _originalFitnessExperience = _fitnessExperience;
    // OI-488 (Unit 3B): the RAW resolved minutes, not the level-capped seed, so a
    // stored 90 shown as 60 below advanced is a change the first save writes.
    _originalSessionDuration =
        SessionBudget.resolveMinutes(profileValue: profile['session_duration_minutes']);
    _originalPhysiqueFocus = goalSeed.originalFocus; // Unit 3B: RAW
    _originalInjuries = List<String>.of(_injuries);
    _originalFoodType = _foodType;
    _originalDietStrategy = _dietStrategy;
    _originalLifestyleActivity = _lifestyleActivity;

    // OI-191: remember what the form shows, then prefill the target when the
    // stored one cannot stand beside the goal the form opened on (a legacy 0.0, a
    // legacy-healed goal, a pair an older coach switch left contradictory).
    // Visible in the field, never silent in what is saved.
    _storedWeightKg = weightKgRaw;
    _storedTargetKg = targetKgRaw;
    _originalStoredTargetKg = targetKgRaw;
    _initialWeightText = _weightController.text;
    _initialTargetText = _targetWeightController.text;
    final openSeed = targetPrefill(
      goal: _goal,
      currentKg: weightKgRaw,
      targetKg: targetKgRaw,
    );
    if (openSeed != null) _applyTargetPrefill(openSeed);
    _openedWith = _formContent;
    // Last: a throw above leaves no dispose to take it back.
    PushTap.typing++;
    openProfileForms
        .add((context: context, worthKeeping: () => _hasUnsavedChanges && !_profileMovedOn));
  }

  /// What the form opened with; a tap on the Profile tab asks when it differs.
  String _openedWith = '';

  /// Every value the user can change here. The name and the body fat are left
  /// out: a background write can move them, and both have their own "did the
  /// user change it" test.
  String get _formContent => [
        _gender, _goal, _equipment, _anyOrder(_equipmentExclusions),
        _anyOrder(_equipmentOwned), _daysPerWeek, _lifestyleActivity, _foodType,
        _dietStrategy, _pacePreference, _sessionDuration, _sessionChosen,
        _physiqueFocus,
        _fitnessExperience, _anyOrder(_injuries), _dateOfBirth, _wakeUpTime,
        _preferredWorkoutTime, _heightController.text, _weightController.text,
        _targetWeightController.text, _cityController.text,
        _phoneController.text,
      ].join('|');

  static String _anyOrder(List<String> picked) => ([...picked]..sort()).join(',');

  /// The stored profile is no longer the one this form opened with, so its
  /// untouched fields are out of date.
  bool get _profileMovedOn {
    final now = ref.read(userProfileProvider);
    return now.length != _profileAtOpen.length ||
        now.keys.any((k) => '${now[k]}' != '${_profileAtOpen[k]}');
  }

  bool get _hasUnsavedChanges =>
      _nameController.text != _seededName ||
      _bodyFatController.text != _seededBfText ||
      _formContent != _openedWith;

  /// Puts [kg] in the target field and records it as what the form put there.
  void _applyTargetPrefill(double kg) {
    _targetWeightController.text = weightFieldText(kg, metric: _isMetric);
    _initialTargetText = _targetWeightController.text;
    _storedTargetKg = kg;
    _targetIsPriorPrefill = true;
  }

  /// A goal change in the form: when the target on screen cannot stand beside
  /// the new goal, replace it (the seed, or the target the profile opened with
  /// when that fits). A target that fits is never touched.
  void _prefillTargetForGoal() {
    final currentKg = resolveFieldKg(
      text: _weightController.text,
      initialText: _initialWeightText,
      storedKg: _storedWeightKg,
      parsed: double.tryParse(_weightController.text),
      metric: _isMetric,
    );
    final targetKg = resolveFieldKg(
      text: _targetWeightController.text,
      initialText: _initialTargetText,
      storedKg: _storedTargetKg,
      parsed: double.tryParse(_targetWeightController.text),
      metric: _isMetric,
    );
    final seed = targetPrefill(
      goal: _goal,
      currentKg: currentKg,
      targetKg: targetKg,
      originalStoredTargetKg: _originalStoredTargetKg,
      priorPrefill: _targetIsPriorPrefill &&
          _targetWeightController.text.trim() == _initialTargetText.trim(),
    );
    if (seed != null) _applyTargetPrefill(seed);
  }

  @override
  void dispose() {
    PushTap.typing--;
    openProfileForms.removeWhere((f) => f.context == context);
    _nameHealSub?.close();
    _bodyFatSub?.close();
    _nameController.dispose();
    _heightController.dispose();
    _weightController.dispose();
    _targetWeightController.dispose();
    _cityController.dispose();
    _phoneController.dispose();
    _bodyFatController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      UnsavedChanges(
          isUnsaved: () => _hasUnsavedChanges,
          isSaving: () => _isSaving,
          child: _page(context));

  Widget _page(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      // Handoff header: double gold rule + mono "← BACK" left / Fraunces
      // h3 "Edit Profile" centre / mono gold "SAVE" right. Matches
      // `design_handoff_wardroom/src/screens/utility.jsx` EditProfileScreen
      // lines 386–406.
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(64),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.bg,
            border: Border(
              bottom: BorderSide(
                color: AppColors.accent.withValues(alpha: 0.6),
                width: 1,
              ),
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: Row(
              children: [
                GestureDetector(
                  onTap: _leave,
                  behavior: HitTestBehavior.opaque,
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
                    child: Text(
                      '\u2190 BACK',
                      style: AppTypography.mono.copyWith(
                        fontSize: 11,
                        color: AppColors.textDim,
                        letterSpacing: 2,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Center(
                    child: Text(
                      'Edit Profile',
                      style: AppTypography.h3.copyWith(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                ),
                GestureDetector(
                  onTap: _isSaving ? null : _save,
                  behavior: HitTestBehavior.opaque,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 18,
                    ),
                    child: Text(
                      'SAVE',
                      style: AppTypography.mono.copyWith(
                        fontSize: 11,
                        color: _isSaving
                            ? AppColors.textDisabled
                            : AppColors.accent,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 2,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          // Every field is built, so a tap can scroll to one far below.
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.screenPadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
              _sectionHeader('Personal Info'),
              const SizedBox(height: 10),
              _buildTextField(
                controller: _nameController,
                label: 'Full Name',
                icon: Icons.person,
              ),
              const SizedBox(height: AppSpacing.gridGap),
              _buildEmailField(),
              const SizedBox(height: AppSpacing.gridGap),
              _buildTextField(
                controller: _phoneController,
                label: 'Phone',
                icon: Icons.phone,
              ),
              const SizedBox(height: AppSpacing.gridGap),
              _buildGenderSelector(),
              const SizedBox(height: AppSpacing.gridGap),
              LandingAnchor(spot: Spot.dateOfBirth, child: _buildDateOfBirthField()),
              const SizedBox(height: AppSpacing.gridGap),
              _buildWakeUpTimeField(),
              const SizedBox(height: AppSpacing.gridGap),
              _buildPreferredWorkoutTimeField(),
              const SizedBox(height: AppSpacing.sectionGap),

              _sectionHeader('Body'),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    // Imperial height is TOTAL inches with one decimal
                    // (prefilled `(cm / 2.54).toStringAsFixed(1)`).
                    child: LandingAnchor(spot: Spot.height, child: _buildNumberField(
                      controller: _heightController,
                      label: _isMetric ? 'Height (cm)' : 'Height (in)',
                      icon: Icons.height,
                      maxIntDigits: 3,
                      maxDecimals: _isMetric ? 0 : 1,
                    )),
                  ),
                  const SizedBox(width: AppSpacing.gridGap),
                  Expanded(
                    child: LandingAnchor(spot: Spot.weight, child: _buildNumberField(
                      controller: _weightController,
                      label: _isMetric ? 'Weight (kg)' : 'Weight (lbs)',
                      icon: Icons.monitor_weight_outlined,
                      maxIntDigits: 3,
                      maxDecimals: 1,
                    )),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.gridGap),
              LandingAnchor(spot: Spot.targetWeight, child: _buildNumberField(
                controller: _targetWeightController,
                label: _isMetric ? 'Target Weight (kg)' : 'Target Weight (lbs)',
                icon: Icons.flag,
                maxIntDigits: 3,
                maxDecimals: 1,
              )),
              const SizedBox(height: AppSpacing.sectionGap),

              _sectionHeader('Fitness'),
              const SizedBox(height: 10),
              _buildDropdown(
                label: 'Goal',
                value: _goal,
                options: _goals,
                onChanged: (v) {
                  // Re-tapping the goal already chosen is not a goal change: it
                  // must not touch a target the user typed (OI-191).
                  if (v == null || v == _goal) return;
                  setState(() {
                    _goal = v;
                    _prefillTargetForGoal(); // OI-191
                  });
                },
              ),
              const SizedBox(height: AppSpacing.gridGap),
              _buildDropdown(
                label: 'Equipment',
                value: _equipment,
                options: _equipmentOptions,
                onChanged: (v) => setState(() {
                  _equipment = v!;
                  // ⑥ C1 — a tier downgrade must drop now-invalid exclusions.
                  _equipmentExclusions =
                      EquipmentVocab.pruneToTier(_equipmentExclusions, v);
                  // ⑦ OI-89: a tier change re-grants items, so anything the
                  // new tier already gives is no longer something you "also
                  // have". Dropping it keeps owned disjoint from the tier,
                  // which is what tierOwnableItems offers and what the chip
                  // state reads back.
                  _equipmentOwned = EquipmentVocab.tierOwnableItems(v)
                      .where(_equipmentOwned.contains)
                      .toList();
                }),
              ),
              _buildEquipmentCustomizeChips(),
              _buildEquipmentOwnedChips(),
              const SizedBox(height: AppSpacing.gridGap),
              _buildDaysSelector(),
              const SizedBox(height: AppSpacing.gridGap),
              _buildLifestyleSelector(),
              const SizedBox(height: AppSpacing.gridGap),
              LandingAnchor(spot: Spot.pace, child: _buildPaceSelector()),
              const SizedBox(height: AppSpacing.gridGap),
              LandingAnchor(spot: Spot.sessionLength, child: _buildSessionDurationSelector()),
              const SizedBox(height: AppSpacing.gridGap),
              LandingAnchor(spot: Spot.physiqueFocus, child: _buildPhysiqueFocusSelector()),
              const SizedBox(height: AppSpacing.gridGap),
              _buildExperienceSelector(),
              const SizedBox(height: AppSpacing.sectionGap),

              _sectionHeader('Diet & Health'),
              const SizedBox(height: 10),
              _buildDietPreferenceChips(),
              const SizedBox(height: AppSpacing.gridGap),
              LandingAnchor(spot: Spot.injuries, child: _buildInjuriesChips()),
              const SizedBox(height: AppSpacing.sectionGap),

              _sectionHeader('Body Composition'),
              const SizedBox(height: 10),
              LandingAnchor(spot: Spot.bodyFat, child: _buildBodyFatField()),
              const SizedBox(height: AppSpacing.sectionGap),

              _sectionHeader('Location'),
              const SizedBox(height: 10),
              _buildTextField(
                controller: _cityController,
                label: 'City',
                icon: Icons.location_city,
              ),
              const SizedBox(height: 40),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionHeader(String title) {
    return Text(
      title.toUpperCase(),
      style: AppTypography.mono.copyWith(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.textDim, letterSpacing: 1.2),
    );
  }

  Widget _buildEmailField() {
    final email = SupabaseService.instance.currentUser?.email ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            color: AppColors.input,
            borderRadius: BorderRadius.circular(AppRadius.row),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              const Icon(Icons.email_outlined,
                  color: AppColors.textSecondary, size: 18),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Email',
                      style: AppTypography.bodySm.copyWith(fontSize: 11, color: AppColors.textDim),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      email.isNotEmpty ? email : 'Not set',
                      style: AppTypography.body.copyWith(fontSize: 15, fontWeight: FontWeight.w400, color: AppColors.textDim),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Padding(
          padding: const EdgeInsets.only(left: 14),
          child: Text(
            'Used for sign-in',
            style: AppTypography.bodySm.copyWith(fontSize: 11, fontWeight: FontWeight.w500, color: AppColors.textDim),
          ),
        ),
      ],
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
  }) {
    // Text only (name, phone, city); number fields use [_buildNumberField].
    return TextField(
      controller: controller,
      keyboardType: TextInputType.text,
      inputFormatters: [LengthLimitingTextInputFormatter(50)],
      style: _fieldTextStyle,
      decoration: _fieldDecoration(label: label, icon: icon),
    );
  }

  static final TextStyle _fieldTextStyle = AppTypography.body.copyWith(
      fontSize: 15, fontWeight: FontWeight.w400, color: AppColors.textPrimary);

  /// The ONE decoration of this form's text fields (the text builder and the
  /// number fields), so they cannot drift apart (number-field 3a-2).
  InputDecoration _fieldDecoration({
    required String label,
    required IconData icon,
    String? suffixText,
  }) {
    return InputDecoration(
      labelText: label,
      labelStyle: AppTypography.body.copyWith(fontSize: 13, color: AppColors.textDim),
      suffixText: suffixText,
      prefixIcon: Icon(icon, color: AppColors.textSecondary, size: 18),
      filled: true,
      fillColor: AppColors.input,
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.row),
        borderSide: BorderSide(color: AppColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.row),
        borderSide: BorderSide(color: AppColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.row),
        borderSide: BorderSide(color: AppColors.accent, width: 1.5),
      ),
    );
  }

  /// A number field of this form: the shared [WardNumberInput] (digits and
  /// one separator, a comma read as a dot, the focusing tap selects all,
  /// never rewritten) with this form's decoration. A prefilled value outside
  /// the limits is never rewritten, and an edit of it is judged by its own
  /// digits (the shared rule), so the stored-kg rule still sees an untouched
  /// field as untouched.
  Widget _buildNumberField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    required int maxIntDigits,
    required int maxDecimals,
  }) {
    return WardNumberInput(
      controller: controller,
      maxIntDigits: maxIntDigits,
      maxDecimals: maxDecimals,
      style: _fieldTextStyle,
      decoration: _fieldDecoration(label: label, icon: icon),
    );
  }

  /// Date-of-birth picker row. Renders as a tappable field matching the
  /// _buildTextField visual style. Tap opens a standard Material
  /// showDatePicker with reasonable bounds (13 yrs ago as most-recent,
  /// 100 yrs ago as oldest).
  Widget _buildDateOfBirthField() {
    final displayText = _dateOfBirth == null
        ? 'Date of Birth'
        : DateFormat('d MMM yyyy').format(_dateOfBirth!);
    return InkWell(
      onTap: _pickDateOfBirth,
      borderRadius: BorderRadius.circular(AppRadius.row),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
        decoration: BoxDecoration(
          color: AppColors.input,
          borderRadius: BorderRadius.circular(AppRadius.row),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            Icon(Icons.cake, color: AppColors.textSecondary, size: 18),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                displayText,
                style: AppTypography.body.copyWith(fontSize: 15, fontWeight: FontWeight.w400, color: _dateOfBirth == null
                      ? AppColors.textDim
                      : AppColors.textPrimary),
              ),
            ),
            Icon(Icons.chevron_right,
                color: AppColors.textSecondary, size: 18),
          ],
        ),
      ),
    );
  }

  Future<void> _pickDateOfBirth() async {
    final now = DateTime.now();
    final min = DateTime(now.year - 100, now.month, now.day);
    final max = latestAllowedDob(now);
    final initial = _dateOfBirth ?? DateTime(now.year - 25, now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isAfter(max) ? max : initial,
      firstDate: min,
      lastDate: max,
      // e2b8a4 round-1 review finding: this call had no builder at all,
      // exposing it to the SAME DM-Sans-family day/year-cell wrap as
      // identity_screen.dart's DOB picker (fixed) — same builder, same fix.
      builder: responsivePickerBuilder,
      // calendarOnly: identity_screen.dart's sibling call gets this too —
      // the entry-mode toggle is reachable from the default calendar mode
      // regardless, and Material's input-mode dialog has its own fixed
      // width never verified safe at MobileFrame's narrowest content width.
      initialEntryMode: DatePickerEntryMode.calendarOnly,
    );
    if (picked != null && mounted) {
      setState(() => _dateOfBirth = picked);
    }
  }

  /// Wake-up time picker row — same visual pattern as DOB.
  Widget _buildWakeUpTimeField() {
    final displayText = _wakeUpTime == null
        ? 'Wake-up Time'
        : _wakeUpTime!.format(context);
    return InkWell(
      onTap: _pickWakeUpTime,
      borderRadius: BorderRadius.circular(AppRadius.row),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
        decoration: BoxDecoration(
          color: AppColors.input,
          borderRadius: BorderRadius.circular(AppRadius.row),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            Icon(Icons.wb_sunny_outlined,
                color: AppColors.textSecondary, size: 18),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                displayText,
                style: AppTypography.body.copyWith(fontSize: 15, fontWeight: FontWeight.w400, color: _wakeUpTime == null
                      ? AppColors.textDim
                      : AppColors.textPrimary),
              ),
            ),
            Icon(Icons.chevron_right,
                color: AppColors.textSecondary, size: 18),
          ],
        ),
      ),
    );
  }

  Future<void> _pickWakeUpTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _wakeUpTime ?? const TimeOfDay(hour: 7, minute: 0),
      // dialOnly: the entry-mode toggle icon (dial <-> keyboard) is reachable
      // from the default dial mode regardless of this parameter, and
      // Material's input-mode layout clips its AM/PM toggle + OK button at
      // MobileFrame's narrow web content width (diagnose e2b8a4) — removing
      // the toggle removes the only path into that broken state.
      initialEntryMode: TimePickerEntryMode.dialOnly,
    );
    if (picked != null && mounted) {
      setState(() => _wakeUpTime = picked);
    }
  }

  /// Preferred workout time picker row — same visual pattern as wake-up time.
  /// Feeds into the per-user proactive nudge slot used by the morning-alert
  /// + workout-window-closing Edge Functions.
  Widget _buildPreferredWorkoutTimeField() {
    final displayText = _preferredWorkoutTime == null
        ? 'Preferred Workout Time'
        : _preferredWorkoutTime!.format(context);
    return InkWell(
      onTap: _pickPreferredWorkoutTime,
      borderRadius: BorderRadius.circular(AppRadius.row),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
        decoration: BoxDecoration(
          color: AppColors.input,
          borderRadius: BorderRadius.circular(AppRadius.row),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            Icon(Icons.fitness_center,
                color: AppColors.textSecondary, size: 18),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                displayText,
                style: AppTypography.body.copyWith(fontSize: 15, fontWeight: FontWeight.w400, color: _preferredWorkoutTime == null
                      ? AppColors.textDim
                      : AppColors.textPrimary),
              ),
            ),
            Icon(Icons.chevron_right,
                color: AppColors.textSecondary, size: 18),
          ],
        ),
      ),
    );
  }

  Future<void> _pickPreferredWorkoutTime() async {
    final now = _preferredWorkoutTime;
    final picked = await pickWorkoutTime(context,
        stored: now == null
            ? null
            : clockOfMinute(now.hour * 60 + now.minute));
    if (picked != null && mounted) {
      final minute = minuteOfClock(picked);
      setState(() => _preferredWorkoutTime =
          TimeOfDay(hour: minute ~/ 60, minute: minute % 60));
    }
  }

  Widget _buildGenderSelector() {
    return Row(
      children: [
        Expanded(
          child: _selectableChip(
            label: 'Male',
            icon: Icons.male,
            isSelected: _gender == 'male',
            onTap: () => setState(() => _gender = 'male'),
          ),
        ),
        const SizedBox(width: AppSpacing.gridGap),
        Expanded(
          child: _selectableChip(
            label: 'Female',
            icon: Icons.female,
            isSelected: _gender == 'female',
            onTap: () => setState(() => _gender = 'female'),
          ),
        ),
      ],
    );
  }

  Widget _selectableChip({
    required String label,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.accentTint : AppColors.input,
          borderRadius: BorderRadius.circular(AppRadius.row),
          border: Border.all(
            color: isSelected
                ? AppColors.accent.withValues(alpha: 0.3)
                : AppColors.border,
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              color: isSelected ? AppColors.accent : AppColors.textSecondary,
              size: 18,
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: AppTypography.body.copyWith(fontSize: 13, fontWeight: isSelected ? FontWeight.w800 : FontWeight.w400, color: isSelected ? AppColors.accent : AppColors.textDim),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDropdown({
    required String label,
    required String value,
    required Map<String, String> options,
    required void Function(String?) onChanged,
  }) {
    if (options.isEmpty) return const SizedBox.shrink();
    return DropdownButtonFormField<String>(
      initialValue: options.containsKey(value) ? value : options.keys.first,
      // The chosen label gives way to the arrow instead of running over it.
      isExpanded: true,
      items: options.entries
          .map((e) => DropdownMenuItem(
                value: e.key,
                child: Text(
                  e.value,
                  style: AppTypography.body.copyWith(fontWeight: FontWeight.w400, color: AppColors.textPrimary),
                ),
              ))
          .toList(),
      onChanged: onChanged,
      dropdownColor: AppColors.card,
      decoration: InputDecoration(
        labelText: label,
        labelStyle: AppTypography.body.copyWith(fontSize: 13, color: AppColors.textDim),
        filled: true,
        fillColor: AppColors.input,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.row),
          borderSide: BorderSide(color: AppColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.row),
          borderSide: BorderSide(color: AppColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.row),
          borderSide: BorderSide(color: AppColors.accent, width: 1.5),
        ),
      ),
    );
  }

  Widget _buildDaysSelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Training Days per Week',
          style: AppTypography.body.copyWith(fontSize: 13, color: AppColors.textDim),
        ),
        const SizedBox(height: 8),
        Row(
          children: [3, 4, 5, 6].map((days) {
            final isSelected = _daysPerWeek == days;
            return Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _daysPerWeek = days),
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(
                    color: isSelected ? AppColors.accent : AppColors.input,
                    borderRadius: BorderRadius.circular(AppRadius.row),
                    border: Border.all(
                      color: isSelected ? AppColors.accent : AppColors.border,
                    ),
                  ),
                  child: Center(
                    child: Text(
                      '$days',
                      style: AppTypography.body.copyWith(fontSize: 15, fontWeight: FontWeight.w800, color: isSelected
                            ? Colors.black
                            : AppColors.textDim),
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  // ── Lifestyle Activity ───────────────────────────────────────────

  Widget _buildLifestyleSelector() {
    const options = {
      'desk_job': 'Desk Job',
      'lightly_active': 'Lightly Active',
      'very_active_job': 'Very Active Job',
    };
    const subtitles = {
      'desk_job': 'Office / WFH / Student',
      'lightly_active': 'Retail / Teacher / Housework',
      'very_active_job': 'Construction / Delivery / Sports',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Daily Lifestyle (outside gym)',
          style: AppTypography.body.copyWith(fontSize: 13, color: AppColors.textDim),
        ),
        const SizedBox(height: 8),
        ...options.entries.map((entry) {
          final isSelected = _lifestyleActivity == entry.key;
          return GestureDetector(
            onTap: () => setState(() => _lifestyleActivity = entry.key),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              margin: const EdgeInsets.only(bottom: 6),
              padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: isSelected ? AppColors.accentTint : AppColors.input,
                borderRadius: BorderRadius.circular(AppRadius.row),
                border: Border.all(
                  color: isSelected
                      ? AppColors.accent.withValues(alpha: 0.4)
                      : AppColors.border,
                  width: isSelected ? 1.5 : 1,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    isSelected
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    size: 18,
                    color: isSelected
                        ? AppColors.accent
                        : AppColors.textSecondary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          entry.value,
                          style: AppTypography.body.copyWith(fontWeight: isSelected
                                ? FontWeight.w700
                                : FontWeight.w400, color: isSelected
                                ? AppColors.textPrimary
                                : AppColors.textPrimary),
                        ),
                        Text(
                          subtitles[entry.key]!,
                          style: AppTypography.bodySm.copyWith(fontSize: 11, color: AppColors.textDim),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  // ── Goal Pace (Bug #24) ──────────────────────────────────────────

  Widget _buildPaceSelector() {
    const options = {
      'slow': 'Slow',
      'balanced': 'Balanced',
      'aggressive': 'Aggressive',
    };
    const subtitles = {
      'slow': '~0.25%/week — easiest to stick with',
      'balanced': '~0.5%/week — evidence-based standard',
      'aggressive': '~0.75%/week — near upper safe limit',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Goal pace',
          style: AppTypography.body.copyWith(fontSize: 13, color: AppColors.textDim),
        ),
        const SizedBox(height: 8),
        ...options.entries.map((entry) {
          final isSelected = _pacePreference == entry.key;
          return GestureDetector(
            onTap: () => setState(() => _pacePreference = entry.key),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              margin: const EdgeInsets.only(bottom: 6),
              padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: isSelected ? AppColors.accentTint : AppColors.input,
                borderRadius: BorderRadius.circular(AppRadius.row),
                border: Border.all(
                  color: isSelected
                      ? AppColors.accent.withValues(alpha: 0.4)
                      : AppColors.border,
                  width: isSelected ? 1.5 : 1,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    isSelected
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    size: 18,
                    color: isSelected
                        ? AppColors.accent
                        : AppColors.textSecondary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          entry.value,
                          style: AppTypography.body.copyWith(fontWeight: isSelected
                                ? FontWeight.w700
                                : FontWeight.w400, color: isSelected
                                ? AppColors.textPrimary
                                : AppColors.textPrimary),
                        ),
                        Text(
                          subtitles[entry.key]!,
                          style: AppTypography.bodySm.copyWith(fontSize: 11, color: AppColors.textDim),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  // ── Session Duration ─────────────────────────────────────────────

  /// Back to where the form was opened: Home and the Progress Review push it,
  /// and a `go` left it lying on their tab (web check O14).
  void _leave() =>
      context.canPop() ? context.pop() : context.go('/profile');

  Widget _buildSessionDurationSelector() {
    final options = sessionDurationOptions(_fitnessExperience);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Session Duration',
          style: AppTypography.body.copyWith(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textDim),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: options.map((min) {
            final selected = _sessionChosen && _sessionDuration == min;
            return GestureDetector(
              onTap: () => setState(() {
                _sessionDuration = min;
                _sessionChosen = true;
              }),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: selected
                      ? AppColors.accent.withValues(alpha: 0.15)
                      : AppColors.input,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                  border: Border.all(
                    color: selected
                        ? AppColors.accent.withValues(alpha: 0.5)
                        : AppColors.border,
                  ),
                ),
                // Unit 2C-b (S4, d42 / d47): a day under 60 may run up to about 5 minutes over, so the chip reads
                // "About", not "Up to".
                child: Text(
                  'About $min min',
                  style: AppTypography.body.copyWith(fontSize: 13, fontWeight: selected ? FontWeight.w700 : FontWeight.w500, color: selected
                        ? AppColors.accent
                        : AppColors.textDim),
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  // ── Physique Focus ───────────────────────────────────────────────

  Widget _buildPhysiqueFocusSelector() {
    const options = <(String, String)>[
      ('balanced', 'Balanced'),
      ('glutes_legs', 'Glutes & Legs'),
      ('chest_shoulders_arms', 'Chest & Shoulders'),
      ('strength', 'Strength'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Physique Focus',
          style: AppTypography.body.copyWith(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textDim),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: options.map((opt) {
            final selected = _physiqueFocus == opt.$1;
            return GestureDetector(
              onTap: () => setState(() => _physiqueFocus = opt.$1),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: selected
                      ? AppColors.accent.withValues(alpha: 0.15)
                      : AppColors.input,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                  border: Border.all(
                    color: selected
                        ? AppColors.accent.withValues(alpha: 0.5)
                        : AppColors.border,
                  ),
                ),
                child: Text(
                  opt.$2,
                  style: AppTypography.body.copyWith(fontSize: 13, fontWeight: selected ? FontWeight.w700 : FontWeight.w500, color: selected
                        ? AppColors.accent
                        : AppColors.textDim),
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  // ── Experience Level ─────────────────────────────────────────────

  Widget _buildExperienceSelector() {
    const options = <(String, String)>[
      ('beginner', 'Beginner'),
      ('intermediate', 'Intermediate'),
      ('advanced', 'Advanced'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Experience Level',
          style: AppTypography.body.copyWith(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textDim),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: options.map((opt) {
            final selected = _fitnessExperience == opt.$1;
            return GestureDetector(
              onTap: () => setState(() {
                _fitnessExperience = opt.$1;
                // OI-488 (d70): 90 minutes is offered to an advanced profile only.
                _sessionDuration = sessionDurationForExperience(_sessionDuration, opt.$1);
              }),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: selected
                      ? AppColors.accent.withValues(alpha: 0.15)
                      : AppColors.input,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                  border: Border.all(
                    color: selected
                        ? AppColors.accent.withValues(alpha: 0.5)
                        : AppColors.border,
                  ),
                ),
                child: Text(
                  opt.$2,
                  style: AppTypography.body.copyWith(fontSize: 13, fontWeight: selected ? FontWeight.w700 : FontWeight.w500, color: selected
                        ? AppColors.accent
                        : AppColors.textDim),
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  // ── Diet Preference ──────────────────────────────────────────────

  Widget _buildDietPreferenceChips() {
    // Diet plan Unit 2a: the shared selector (same five choices as the Diet
    // Plan screen). Keto is a diet STRATEGY, not a food type (Unit 3).
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Food type',
          style: AppTypography.body.copyWith(fontSize: 13, color: AppColors.textDim),
        ),
        const SizedBox(height: 8),
        FoodTypeChips(
          value: _foodType,
          onChanged: (t) => setState(() => _foodType = t),
        ),
        if (DietStrategyFlags.enabled) ...[
          const SizedBox(height: 16),
          Text(
            'Diet strategy',
            style: AppTypography.body.copyWith(fontSize: 13, color: AppColors.textDim),
          ),
          const SizedBox(height: 8),
          DietStrategyChips(
            value: _dietStrategy,
            isPro: ref.watch(subscriptionInfoProvider.select((s) => s.isPro)),
            // Unit 3b §3.5: Keto is not offered for the FORM's Vegan type;
            // a stored pair stays selected (legal data).
            disabled: dietStrategiesDisabledFor(_foodType),
            onChanged: _onDietStrategyChip,
          ),
          DietStrategyNotes(foodType: _foodType, selected: _dietStrategy),
        ],
      ],
    );
  }

  /// Diet plan Unit 3a: Balanced is always selectable; Low carb and Keto go
  /// through the PRO gate (a free user sees the paywall, nothing changes).
  Future<void> _onDietStrategyChip(DietStrategy next) async {
    if (next == _dietStrategy) return;
    if (next == DietStrategy.balanced) {
      setState(() => _dietStrategy = next);
      return;
    }
    await SubscriptionService.instance.gateAndVerify(
      AppConstants.featureDietStrategy,
      onPro: () {
        if (mounted) setState(() => _dietStrategy = next);
      },
      onFree: () {
        if (mounted) {
          showPaywallSheet(context, feature: kDietStrategyPaywallLabel);
        }
      },
    );
  }

  // ── Injuries / Areas to Avoid ────────────────────────────────────

  Widget _buildInjuriesChips() {
    // SHARED chip vocabulary (Ship 3 / U5): `InjuryVocab.chipTokens` + `chipLabel`
    // is the SINGLE source for the injury chips on BOTH this screen AND
    // onboarding's Details chip — pinned to canonicalTokens (the library vocab)
    // so the two UIs can never drift from each other or the engine (Ship 1's
    // anti-drift guarantee). Was a hardcoded copy here.
    final options = InjuryVocab.chipTokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Injuries / Areas to Avoid',
          style: AppTypography.body.copyWith(fontSize: 13, color: AppColors.textDim),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: options.map((option) {
            final isSelected = _injuries.contains(option);
            return GestureDetector(
              onTap: () {
                // Shared none-toggle (Ship 3 / U5) — same logic as onboarding's
                // Details chip, so the two can't diverge.
                setState(() {
                  _injuries = InjuryVocab.toggleChip(_injuries, option);
                });
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: isSelected
                      ? (option == 'none'
                          ? AppColors.accentTint
                          : AppColors.red.withValues(alpha: 0.12))
                      : AppColors.input,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                  border: Border.all(
                    color: isSelected
                        ? (option == 'none'
                            ? AppColors.accent.withValues(alpha: 0.4)
                            : AppColors.red.withValues(alpha: 0.4))
                        : AppColors.border,
                    width: isSelected ? 1.5 : 1,
                  ),
                ),
                child: Text(
                  InjuryVocab.chipLabel(option),
                  style: AppTypography.body.copyWith(fontSize: 13, fontWeight: isSelected ? FontWeight.w700 : FontWeight.w400, color: isSelected
                        ? (option == 'none'
                            ? AppColors.accent
                            : AppColors.bad)
                        : AppColors.textPrimary,
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  // ── Customize equipment (⑥ C1) ──────────────────────────────────

  /// Multi-select to SUBTRACT items the user lacks from their tier (mirrors
  /// [_buildInjuriesChips]; selected = excluded). Hidden when the tier has no
  /// excludable items (bodyweight → the floor is never excludable).
  ///
  /// LIVE since 2026-08-05 (`deps-board-equipment`). This comment previously read
  /// "Ship-dark: the exclusions only shape the plan once
  /// `enable_equipment_exclusions` flips" — and it was accurate, which is exactly
  /// what made it a problem: this screen collected the preference, wrote it
  /// (`:1686`) and synced it (sync_profile.dart:200) while the plan engine ignored
  /// it. The flag is now default ON (kill-switch `disable_equipment_exclusions`),
  /// so what the user selects here actually shapes their plan.
  Widget _buildEquipmentCustomizeChips() {
    final options = EquipmentVocab.tierExcludableItems(_equipment);
    if (options.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: AppSpacing.gridGap),
        Text(
          "Customize — tap the equipment you DON'T have",
          style: AppTypography.body.copyWith(fontSize: 13, color: AppColors.textDim),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: options.map((option) {
            final isExcluded = _equipmentExclusions.contains(option);
            return GestureDetector(
              onTap: () {
                setState(() {
                  _equipmentExclusions =
                      EquipmentVocab.toggleExclusion(_equipmentExclusions, option);
                });
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: isExcluded
                      ? AppColors.red.withValues(alpha: 0.12)
                      : AppColors.input,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                  border: Border.all(
                    color: isExcluded
                        ? AppColors.red.withValues(alpha: 0.4)
                        : AppColors.border,
                    width: isExcluded ? 1.5 : 1,
                  ),
                ),
                child: Text(
                  EquipmentVocab.chipLabel(option),
                  style: AppTypography.body.copyWith(
                    fontSize: 13,
                    fontWeight: isExcluded ? FontWeight.w700 : FontWeight.w400,
                    color:
                        isExcluded ? AppColors.bad : AppColors.textPrimary,
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  // ── I also have (⑦ OI-89) ────────────────────────────────

  /// Multi-select to ADD items the user owns beyond their tier (the mirror of
  /// [_buildEquipmentCustomizeChips], which subtracts).
  ///
  /// Why this exists: the bodyweight tier is a hard floor as of OI-89, so
  /// without an ADD half a user who owns exactly one pull-up bar has no way to
  /// say so and the floor keeps refusing them every pull-up variation. The tier
  /// answers "what can we assume?"; this answers "what else do you actually
  /// have?".
  ///
  /// The offered list is [EquipmentVocab.tierOwnableItems], NOT
  /// `canonicalTokens - tierItems[tier]` — see that method for why gym fixtures
  /// are excluded. Selected items are GREEN (additive) against the Customize
  /// section's RED (subtractive), so the two read as opposites at a glance.
  Widget _buildEquipmentOwnedChips() {
    final options = EquipmentVocab.tierOwnableItems(_equipment);
    if (options.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: AppSpacing.gridGap),
        Text(
          'I also have — tap anything you own',
          style: AppTypography.body
              .copyWith(fontSize: 13, color: AppColors.textDim),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: options.map((option) {
            final isOwned = _equipmentOwned.contains(option);
            return GestureDetector(
              onTap: () {
                setState(() {
                  final next = List<String>.of(_equipmentOwned);
                  if (isOwned) {
                    next.remove(option);
                  } else {
                    next.add(option);
                  }
                  // Sorted so a save is byte-stable regardless of tap order —
                  // otherwise the plan check sees a change that is not one and the
                  // reschedule prompt fires on a no-op edit.
                  next.sort();
                  _equipmentOwned = next;
                });
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: isOwned
                      ? AppColors.green.withValues(alpha: 0.12)
                      : AppColors.input,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                  border: Border.all(
                    color: isOwned
                        ? AppColors.green.withValues(alpha: 0.4)
                        : AppColors.border,
                    width: isOwned ? 1.5 : 1,
                  ),
                ),
                child: Text(
                  EquipmentVocab.chipLabel(option),
                  style: AppTypography.body.copyWith(
                    fontSize: 13,
                    fontWeight: isOwned ? FontWeight.w700 : FontWeight.w400,
                    color: isOwned ? AppColors.green : AppColors.textPrimary,
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  // ── Body Fat % ───────────────────────────────────────────────────

  /// The line under the body fat field. Nothing while the field holds an edit it
  /// would not describe. A figure stored before the source was recorded keeps
  /// its "Last assessed" date.
  String? _bodyFatSourceLabel() {
    if (_bodyFatController.text != _seededBfText) return null;
    final stored = UserRepository.instance.getProfile() ?? const {};
    final source = bodyFatSourceOf(stored);
    if (source != null) {
      return MeasurementCopy.bodyFatSource(source.kind.name,
          formatShortIstDate(source.date, todayIst: istTodayStr()));
    }
    final at = _bodyFatAssessedAt;
    if (stored[kBodyFatSourceKey] != null || at == null) return null;
    return 'Last assessed: ${_formatDate(at)}';
  }

  Widget _buildBodyFatField() {
    final hasValue = _bodyFatController.text.isNotEmpty;
    final sourceLabel = _bodyFatSourceLabel();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: WardNumberInput(
                controller: _bodyFatController,
                maxIntDigits: 2,
                maxDecimals: 1,
                onChanged: (_) => setState(() {}),
                style: AppTypography.body
                    .copyWith(fontSize: 15, color: AppColors.textPrimary),
                decoration: _fieldDecoration(
                  label: 'Body Fat % (optional)',
                  icon: Icons.monitor_heart_outlined,
                  suffixText: hasValue ? '%' : null,
                ),
              ),
            ),
            const SizedBox(width: 10),
            // AI assess button (PRO)
            GestureDetector(
              onTap: _isAssessingBf ? null : _assessBodyFat,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: AppColors.proGoldTint,
                  borderRadius: BorderRadius.circular(AppRadius.row),
                  border: Border.all(
                    color: AppColors.proGold.withValues(alpha: 0.4),
                  ),
                ),
                child: _isAssessingBf
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation(AppColors.proGold),
                        ),
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.camera_alt_outlined,
                            size: 16,
                            color: AppColors.proGold,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'AI Assess',
                            style: AppTypography.bodySm.copyWith(fontWeight: FontWeight.w700, color: AppColors.proGold),
                          ),
                        ],
                      ),
              ),
            ),
          ],
        ),
        if (sourceLabel != null) ...[
          const SizedBox(height: 6),
          Text(
            sourceLabel,
            style: AppTypography.bodySm.copyWith(fontSize: 11, color: AppColors.textDim),
          ),
        ],
        const SizedBox(height: 6),
        Text(
          'Used for lean-mass protein targets. AI photo estimate: one free. PRO: up to 3 a day.',
          style: AppTypography.bodySm.copyWith(fontSize: 11, color: AppColors.textDim),
        ),
        if (ref.watch(measurementsEnabledProvider))
          TextButton(
            onPressed: () => BodyMeasurementsSheet.show(context,
                onBodyFatApplied: () {
              if (mounted) {
                _showStoredBodyFat(
                    UserRepository.instance.getProfile() ?? const {});
              }
            }),
            style: TextButton.styleFrom(
              minimumSize: const Size(44, 44),
              padding: EdgeInsets.zero,
              foregroundColor: AppColors.accent,
            ),
            child: const Text(MeasurementCopy.tapeButton),
          ),
      ],
    );
  }

  String _formatDate(String iso) {
    final parsed = DateTime.tryParse(iso);
    if (parsed == null) return iso;
    // The server sends UTC instants; the day shown is the IST one.
    final dt = istDateOf(parsed);
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    return '${dt.day} ${months[dt.month - 1]} ${dt.year}';
  }

  void _assessBodyFat() {
    SubscriptionService.instance.gateAndVerify(
      'ai_body_composition',
      onPro: _runBfAssessment,
      onFree: _offerFreeBfAssessment,
    );
  }

  /// What SAVE writes of the body fat field: the figure, and where it came
  /// from. A photo figure the screen could not store yet keeps its date; a
  /// number the user typed is `typed` and takes no assessment date.
  Map<String, dynamic> _bodyFatUpdates() {
    final text = _bodyFatController.text;
    final parsed = double.tryParse(text);
    final changed = text.isNotEmpty && text != _seededBfText;
    final at = _bodyFatAssessedAt;
    final fromPhoto = at != null &&
        at != _seededBfAssessedAt &&
        parsed != null &&
        parsed == _photoBodyFat;
    return {
      if (changed) 'body_fat_percent': parsed,
      if (fromPhoto) 'body_fat_assessed_at': at,
      if (parsed != null && (fromPhoto || changed))
        kBodyFatSourceKey: bodyFatSourceLabel(
            fromPhoto ? BodyFatSourceKind.photo : BodyFatSourceKind.typed,
            parsed,
            fromPhoto ? DateTime.tryParse(at) ?? DateTime.now() : DateTime.now()),
    };
  }

  /// A free user's one photo estimate. The server holds the count.
  Future<void> _offerFreeBfAssessment() async {
    if (!mounted || !aiOpenOrOffer(context, ref)) return;
    // Known spent: say so before asking for a photo.
    if (UserRepository.instance.freeBodyFatEstimateUsed) return _tellFreeBfUsed();
    if (!await confirmFreeBodyFatEstimate(context)) return;
    if (mounted) await _runBfAssessment(useFree: true);
  }

  Future<void> _tellFreeBfUsed() async {
    final aboutPro = await showFreeBodyFatUsed(context,
        PurchaseCopy.freeBodyFatUsed(purchaseUi: showsUpgradeAffordance()));
    if (aboutPro && mounted) {
      showPaywallSheet(context, feature: 'AI Body Composition Assessment');
    }
  }

  /// A body-fat result can be stored while this form is open (an assessment
  /// started on an earlier copy of the screen). A field the user has not edited
  /// then shows the stored value and date.
  void _followStoredBodyFat(Map<String, dynamic> profile) {
    if (_bodyFatController.text != _seededBfText) return; // the user's own edit
    final text = profile['body_fat_percent']?.toString() ?? '';
    final assessedAt = profile['body_fat_assessed_at'] as String?;
    if (text == _seededBfText && assessedAt == _seededBfAssessedAt) return;
    _showStoredBodyFat(profile);
  }

  /// The body-fat field and its date take what [profile] stores.
  void _showStoredBodyFat(Map<String, dynamic> profile) {
    final text = profile['body_fat_percent']?.toString() ?? '';
    final assessedAt = profile['body_fat_assessed_at'] as String?;
    setState(() {
      _seededBfText = text;
      _seededBfAssessedAt = assessedAt;
      _bodyFatController.text = text;
      _bodyFatAssessedAt = assessedAt;
    });
  }

  Future<void> _runBfAssessment({bool useFree = false}) async {
    final picker = ImagePicker();
    final XFile? file = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1080,
      maxHeight: 1920,
      imageQuality: 80,
    );
    if (file == null || !mounted) return;

    setState(() => _isAssessingBf = true);
    // After the photo is read, every provider call goes through the app-wide
    // container: the result must be stored even if this screen closes while the
    // AI call runs.
    final container = ProviderScope.containerOf(context, listen: false);
    // Whose local profile is open: that is where the result will be written.
    final ownerAtStart = HiveUserSession.currentOwnerFullId;
    // A dialog to open once the spinner is gone (a return in the try still runs it).
    Future<void> Function()? after;

    try {
      final bytes = await file.readAsBytes();
      // Left before the photo was sent: nothing has been used yet.
      if (!mounted) return;
      final base64Image = base64Encode(bytes);

      final profile = container.read(userProfileProvider);
      // From the store the save compares against: a restore or a healer writes
      // it without telling the provider.
      final bodyFatAtStart =
          UserRepository.instance.getProfile()?['body_fat_percent'];
      // OI-614: only the stats the profile holds, the age by the app's one
      // age rule. Nothing is invented for a profile that lacks one.
      final stats = bodyCompositionStatsOf(profile, DateTime.now());

      late final Map<String, dynamic> data;
      try {
        data = await UserRepository.assessBodyComposition(
          imageBase64: base64Image,
          mimeType: 'image/jpeg',
          stats: stats,
          useFree: useFree,
        );
      } on BodyCompositionAssessmentException catch (ex) {
        final lost = lostBodyFatResult(ex.result,
            storedAssessedAt: UserRepository.instance
                .getProfile()?['body_fat_assessed_at'],
            now: DateTime.now());
        if (lost != null) {
          data = lost;
        } else {
          if (!mounted) return;
          if (ex.code == 'free_used') {
            await _rememberFreeBfUsed(container, ownerAtStart);
            after = _tellFreeBfUsed;
          } else if (ex.code == 'pro_required' && !useFree) {
            // The phone still said PRO; the server says free. Offer the free one.
            after = _offerFreeBfAssessment;
          } else if (ex.code == 'pro_required') {
            showPaywallSheet(context, feature: 'AI Body Composition Assessment');
          } else {
            _showError(ex.message);
          }
          return;
        }
      }

      if (data['free_spent'] == true) await _rememberFreeBfUsed(container, ownerAtStart);

      final bfLow = (data['bf_low'] as num).toDouble();
      final bfHigh = (data['bf_high'] as num).toDouble();
      final bfMid = ((bfLow + bfHigh) / 2).roundToDouble();
      final assessedAt = data['assessed_at'] as String;

      // Shown before the save: if the save throws, SAVE still carries it.
      if (mounted && HiveUserSession.currentOwnerFullId == ownerAtStart) {
        setState(() {
          _photoBodyFat = bfMid;
          _bodyFatController.text = bfMid.toStringAsFixed(1);
          _bodyFatAssessedAt = assessedAt;
        });
      }

      // Store it even when the screen has closed (see saveBodyFatAssessment).
      final saved = await saveBodyFatAssessment(
        container: container,
        ownerAtStart: ownerAtStart,
        ownerNow: () => HiveUserSession.currentOwnerFullId,
        bodyFatAtStart: bodyFatAtStart,
        updates: {
          'body_fat_percent': bfMid,
          'body_fat_assessed_at': assessedAt,
          kBodyFatSourceKey: bodyFatSourceLabel(BodyFatSourceKind.photo, bfMid,
              DateTime.tryParse(assessedAt) ?? DateTime.now()),
          'body_fat_range': '${bfLow.round()}-${bfHigh.round()}%',
        },
      );

      if (saved && mounted) {
        // Stored: the form now holds what the profile holds.
        _seededBfText = bfMid.toStringAsFixed(1);
        _seededBfAssessedAt = assessedAt;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Body fat estimated: ${bfLow.round()}–${bfHigh.round()}%  (using ${bfMid.toStringAsFixed(1)}%)',
              style: AppTypography.body.copyWith(color: Colors.white),
            ),
            backgroundColor: AppColors.green,
          ),
        );
      } else if (!saved &&
          mounted &&
          HiveUserSession.currentOwnerFullId == ownerAtStart) {
        // Not stored because a newer value is: the form goes back to it, or the
        // next SAVE would write the refused result over it.
        _showStoredBodyFat(UserRepository.instance.getProfile() ?? {});
        _showError('Your newer body fat value was kept.');
      }
    } catch (e, st) {
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'body_fat_assessment'));
      _showError('Assessment failed. Please try again.');
    } finally {
      if (mounted) setState(() => _isAssessingBf = false);
      if (mounted) await after?.call();
    }
  }

  /// The server holds the count; this only saves asking for a photo again.
  /// [container], never `ref`: the screen may have closed during the AI call.
  Future<void> _rememberFreeBfUsed(
      ProviderContainer container, String? ownerAtStart) async {
    if (HiveUserSession.currentOwnerFullId != ownerAtStart) return;
    await UserRepository.instance.rememberFreeBodyFatEstimateUsed();
    container.invalidate(freeBodyFatStateProvider);
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: AppTypography.bodySm.copyWith(color: Colors.white)),
        backgroundColor: AppColors.bad,
      ),
    );
  }

  Future<void> _save() async {
    // Validate required numeric fields before saving to prevent
    // downstream division-by-zero in BMR/TDEE calculations.
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      _showError('Please enter your name.');
      return;
    }

    // Parse height — stored in cm, displayed in user's preferred units.
    final heightRaw = double.tryParse(_heightController.text);
    if (_isMetric) {
      if (heightRaw == null || heightRaw < 100 || heightRaw > 250) {
        _showError('Height must be between 100 and 250 cm.');
        return;
      }
    } else {
      if (heightRaw == null || heightRaw < 39.4 || heightRaw > 98.4) {
        _showError('Height must be between 39 and 98 in.');
        return;
      }
    }
    // Always store in cm.
    final height = _isMetric ? heightRaw : heightRaw * 2.54;

    // Parse weight — stored in kg, displayed in user's preferred units.
    final weightRaw = double.tryParse(_weightController.text);
    if (_isMetric) {
      if (weightRaw == null || weightRaw < 30 || weightRaw > 300) {
        _showError('Weight must be between 30 and 300 kg.');
        return;
      }
    } else {
      if (weightRaw == null || weightRaw < 66 || weightRaw > 661) {
        _showError('Weight must be between 66 and 661 lbs.');
        return;
      }
    }
    // Always store in kg. A field the user did not touch keeps its stored kg
    // (OI-191: whole-pound text must not be re-converted).
    final weight = resolveFieldKg(
      text: _weightController.text,
      initialText: _initialWeightText,
      storedKg: _storedWeightKg,
      parsed: weightRaw,
      metric: _isMetric,
    )!;

    // OI-191: an EMPTY target is "missing" (the validator answers it below), no
    // longer a stored 0.0; a typed value must be a number inside the weight range.
    final targetWeightText = _targetWeightController.text.trim();
    final targetWeightRaw =
        targetWeightText.isEmpty ? null : double.tryParse(targetWeightText);
    // An UNTOUCHED field keeps its stored kg and is judged by the goal rule
    // alone (a stored value below the typing range must not block every Save).
    final targetEdited = targetWeightText != _initialTargetText.trim();
    if (targetEdited &&
        targetWeightText.isNotEmpty &&
        (targetWeightRaw == null ||
            (_isMetric
                ? (targetWeightRaw < 30 || targetWeightRaw > 300)
                : (targetWeightRaw < 66 || targetWeightRaw > 661)))) {
      _showError(_isMetric
          ? 'Target weight must be between 30 and 300 kg.'
          : 'Target weight must be between 66 and 661 lbs.');
      return;
    }
    final targetWeight = resolveFieldKg(
      text: _targetWeightController.text,
      initialText: _initialTargetText,
      storedKg: _storedTargetKg,
      parsed: targetWeightRaw,
      metric: _isMetric,
    );

    // OI-191: the goal and the target weight must agree (the onboarding rule and
    // the onboarding popup). Nothing is written when they do not.
    final targetCheck = validateTargetWeight(
      goal: _goal,
      current: weight,
      target: targetWeight,
    );
    if (targetCheck != TargetWeightCheck.ok) {
      await showTargetWeightDialog(
        context,
        targetWeightMessage(targetCheck, weight,
            editing: true, metric: _isMetric),
      );
      return;
    }

    setState(() => _isSaving = true);
    // The screen can be closed while this Save awaits (the profile write, the "Reschedule
    // Workouts?" dialog, the plan regeneration: 10+ s on a slow phone), and a closed screen's
    // `ref` throws. Every provider call below that follows an await goes through the app-wide
    // container instead, so a closed screen never half-finishes a Save (2026-11-25, A20).
    final container = ProviderScope.containerOf(context, listen: false);

    try {
      // Derive activity_level from lifestyle + training days (more accurate
      // than the old direct-selection approach).
      final derivedActivityLevel =
          BmrCalculator.resolveActivityLevel(_lifestyleActivity, _daysPerWeek);

      // DOB + wake-up-time: format for storage ("YYYY-MM-DD" + "HH:MM:SS").
      // Empty string for un-set values — UserRepository.sanitizeForCloud
      // will drop them before Postgres sees the empty column write.
      final dobIso = _dateOfBirth == null
          ? null
          : '${_dateOfBirth!.year}-${_dateOfBirth!.month.toString().padLeft(2, '0')}-${_dateOfBirth!.day.toString().padLeft(2, '0')}';
      final wakeIso = _wakeUpTime == null
          ? null
          : '${_wakeUpTime!.hour.toString().padLeft(2, '0')}:${_wakeUpTime!.minute.toString().padLeft(2, '0')}:00';
      final pwtIso = _preferredWorkoutTime == null
          ? null
          : '${_preferredWorkoutTime!.hour.toString().padLeft(2, '0')}:${_preferredWorkoutTime!.minute.toString().padLeft(2, '0')}';

      final updates = <String, dynamic>{
        // OBS-13 (2nd writer): title-case here too, not just at onboarding.
        // `textCapitalization.words` is a mobile keyboard hint only — on web a
        // lowercase-typed edit ("test three") would otherwise re-save raw and
        // re-greet "Recruit test". Mirrors onboarding_provider.completeOnboarding.
        'full_name': titleCaseName(name),
        'gender': _gender,
        'height_cm': height,
        // Untouched: the stored one stays, which an import may have moved while the form was open (OI-713).
        if (weight != _storedWeightKg) 'current_weight_kg': weight,
        'target_weight_kg': ?targetWeight,
        'primary_goal': _goal,
        'equipment_access': _equipment,
        'equipment_exclusions': _equipmentExclusions, // ⑥ C1
        'equipment_owned': _equipmentOwned, // ⑦ OI-89 (cloud col: migration 124)
        'lifestyle_activity': _lifestyleActivity,
        'pace_preference': _pacePreference, // Bug #24
        'activity_level': derivedActivityLevel,
        'days_per_week': _daysPerWeek,
        'diet_preference': _foodType.storageKey,
        'injuries': _injuries,
        'city': _cityController.text.trim(),
        'phone': _phoneController.text.trim(),
        'date_of_birth': ?dobIso,
        'wake_up_time': ?wakeIso,
        'preferred_workout_time': ?pwtIso,
        ..._bodyFatUpdates(),
        if (_sessionChosen && _sessionDuration != null)
          'session_duration_minutes': _sessionDuration,
        'physique_focus': _physiqueFocus,
        'fitness_experience': _fitnessExperience,
      };

      // Diet plan Unit 3a (plan §3.4/§3.6): `diet_strategy` is saved only
      // with the flag on and only when the user tapped a chip different from
      // the effective strategy; Save confirms the change first (Cancel saves
      // nothing), and a non-Balanced choice needs PRO still true at Save.
      DietStrategy? strategyNotSaved;
      if (DietStrategyFlags.enabled && _dietStrategy != _originalDietStrategy) {
        final stored = UserRepository.instance.getProfile() ?? const {};
        final edited = <String, dynamic>{...stored, ...updates};
        final writeIt = await confirmEditProfileDietStrategy(
          context,
          profile: stored,
          edited: edited,
          recomputeAfter: recomputeDerivedTargets(
            edited,
            now: DateTime.now(),
            bodyFatCalcDisabled:
                HiveService.instance.configBox.get('disable_bodyfat_calc') ==
                    true,
          ),
          next: _dietStrategy,
          pro: SubscriptionService.instance.proStateSnapshot(),
        );
        if (writeIt == null || !mounted) return;
        if (writeIt) {
          updates['diet_strategy'] = _dietStrategy.storageKey;
        } else {
          // B-pass seat B finding 2: PRO lapsed between the tap and Save; the
          // rest of the form saves and the user is told the strategy did not.
          strategyNotSaved = _dietStrategy;
        }
      }

      // OI-713: a changed weight is a weigh-in of today too; an untouched field is not. It comes first: an import of an
      // older weight that lands meanwhile sees a later weigh-in and leaves the profile alone.
      if (weight != _storedWeightKg) {
        await HealthWriteService.instance.logWeight(
          date: DateTime.now(),
          weightKg: weight,
          source: WriteSource.editSheet,
        );
        container.invalidate(weightHistoryProvider);
        container.invalidate(todayWeightLoggedProvider);
      }
      await container.read(userProfileProvider.notifier).updateProfile(updates);
      await container.read(userProfileProvider.notifier).recalculateTargets();
      // goal-change-targets B3: what this Save did to the targets (null = nothing to say).
      final targetImpact =
          targetImpactFor(_profileAtOpen, container.read(userProfileProvider));
      final savedPlanExists = UserRepository.instance.getSavedDietPlan() != null;
      var impactShown = false;

      // a2b-2 (single-owner batch, 2026-09-27): lock any of the three
      // coach-extraction-shared fields the user ACTUALLY changed this save,
      // so the next daily-snapshot extraction pass can't overwrite this
      // manual edit (migration 148). A field re-saved with its unchanged
      // value is deliberately not locked — see the trackers' doc comment.
      final fieldsToLock = computeCoachExtractionFieldsToLock(
        // Canonical keys: re-saving a stored `vegetarian` as Veg is no change.
        dietPreference: _foodType.storageKey,
        originalDietPreference: _originalFoodType.storageKey,
        lifestyleActivity: _lifestyleActivity,
        originalLifestyleActivity: _originalLifestyleActivity,
        injuries: _injuries,
        originalInjuries: _originalInjuries,
      );
      final Future<void> lockDone = fieldsToLock.isNotEmpty
          ? UserRepository.lockCoachExtractionFields(fieldsToLock)
          : Future<void>.value();

      // Bug B fix (APK Test #3, 2026-04-26): Edit Profile previously wrote
      // only to Hive. user_profile in Supabase stayed empty/stale forever,
      // which broke AI coach context (the snapshot reads from Hive but
      // server-side helpers like rolling-context need the cloud row).
      // Fire-and-forget so sync failures don't block the Save UX.
      final supaUserId = SupabaseService.instance.client.auth.currentUser?.id;
      if (supaUserId != null) {
        unawaited(SyncService.instance.syncProfileNow(supaUserId));
        // Diet plan Unit 2a B-pass finding 5: the snapshot push can run the
        // coach extraction, so it goes out after the lock call finishes
        // (best-effort, never throws); the save itself never waits on it.
        unawaited(lockDone.whenComplete(SyncService.instance.pushSnapshot));
      } else {
        unawaited(lockDone);
      }

      // Refresh downstream views that cache profile-derived targets/state.
      // OI-191: the one list the coach `switchGoal` also invalidates (user
      // profile, stats, nutrition summary / daily / macro targets, and the
      // profile completeness nudge, which caches its tier-1/tier-2 count until
      // invalidated: observed 2026-04-17, bar stuck at 61% until a relaunch).
      invalidateProfileDerivedSurfaces(container.invalidate, source: 'edit_profile');
      // Refresh home screen name/greeting — these are separate providers
      // in home_provider.dart that cache the name independently.
      container.invalidate(userFirstNameProvider);
      container.invalidate(userInitialProvider);
      container.invalidate(userGreetingProvider);

      // Detect plan-affecting field changes and offer rescheduling.
      // Experience sets the weekly set band and the per-session cap the session
      // set budget uses. Without this, bumping intermediate→advanced wouldn't
      // trigger reschedule and today's plan would keep the old set counts forever.
      //
      // physique_focus raises the focus muscles' weekly top in the session set
      // budget allocator (⑤ Batch 4, kill-switch disable_physique_focus_bringup);
      // injuries drive exclusion masks in the exercise selector.
      // session_duration_minutes is the session length the plan is sized to (B2,
      // flipped ON 2026-11-02): a day fits inside it and can run shorter. ALL must
      // trigger reschedule on change to keep today's schedule consistent with the
      // saved profile.
      final planChanged = computePlanChanged(
        daysPerWeek: _daysPerWeek,
        originalDaysPerWeek: _originalDaysPerWeek,
        goal: _goal,
        originalGoal: _originalGoal,
        equipment: _equipment,
        originalEquipment: _originalEquipment,
        fitnessExperience: _fitnessExperience,
        originalFitnessExperience: _originalFitnessExperience,
        sessionDuration: _sessionDuration,
        originalSessionDuration: _originalSessionDuration,
        physiqueFocus: _physiqueFocus,
        originalPhysiqueFocus: _originalPhysiqueFocus,
        injuries: _injuries,
        originalInjuries: _originalInjuries,
        equipmentExclusions: _equipmentExclusions,
        originalEquipmentExclusions: _originalEquipmentExclusions,
        equipmentOwned: _equipmentOwned,
        originalEquipmentOwned: _originalEquipmentOwned,
      );

      final rescheduleOwed =
          planChanged && WorkoutScheduleService.instance.hasPlan();
      if (rescheduleOwed && !mounted) {
        // The screen closed before the question could be asked, so the plan keeps
        // its old days, and the next Save sees no change to ask about. Recorded.
        unawaited(
            ErrorTelemetry.logEvent('profile_edit_reschedule_skipped_closed'));
      }
      if (rescheduleOwed && mounted) {
        final changes = <String>[];
        if (_daysPerWeek != _originalDaysPerWeek) {
          changes.add('$_originalDaysPerWeek → $_daysPerWeek days/week');
        }
        if (_goal != _originalGoal) {
          // Unit 3B: label both sides from FitnessGoals (a legacy original is not in
          // the selectable _goals map and would print `null`).
          changes.add('Goal: ${goalChangeLabel(_originalGoal)} → ${goalChangeLabel(_goal)}');
        }
        if (_equipment != _originalEquipment) {
          changes.add('Equipment: ${_equipmentOptions[_originalEquipment]} → ${_equipmentOptions[_equipment]}');
        }
        for (final line in [
          listChangeLine("Equipment you don't have",
              _originalEquipmentExclusions, _equipmentExclusions,
              EquipmentVocab.chipLabel),
          listChangeLine('Extra equipment you have', _originalEquipmentOwned,
              _equipmentOwned, EquipmentVocab.chipLabel),
        ]) {
          if (line != null) changes.add(line);
        }
        if (_fitnessExperience != _originalFitnessExperience) {
          String label(String e) => e[0].toUpperCase() + e.substring(1);
          changes.add('Experience: ${label(_originalFitnessExperience)} → ${label(_fitnessExperience)}');
        }
        if (_sessionDuration != _originalSessionDuration) {
          String fmt(int? d) => d == null ? '—' : '$d min';
          changes.add('Session: ${fmt(_originalSessionDuration)} → ${fmt(_sessionDuration)}');
        }
        if (_physiqueFocus != _originalPhysiqueFocus) {
          String label(String f) {
            switch (f) {
              case 'glutes_legs':
                return 'Glutes & Legs';
              case 'chest_shoulders_arms':
                return 'Chest, Shoulders & Arms';
              case 'strength':
                return 'Strength';
              case 'balanced':
              default:
                return 'Balanced';
            }
          }
          changes.add('Focus: ${label(_originalPhysiqueFocus)} → ${label(_physiqueFocus)}');
        }
        final injuryLine = listChangeLine(
            'Injuries', _originalInjuries, _injuries, InjuryVocab.chipLabel);
        if (injuryLine != null) changes.add(injuryLine);

        impactShown = targetImpact != null;
        final shouldReschedule = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            // The names of a long list outgrow a small screen.
            scrollable: true,
            backgroundColor: AppColors.card,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.cardM),
              side: const BorderSide(color: AppColors.border),
            ),
            title: Text(
              'Reschedule Workouts?',
              style: AppTypography.body.copyWith(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'You changed:',
                  style: AppTypography.body.copyWith(fontSize: 13, color: AppColors.textDim),
                ),
                const SizedBox(height: 6),
                ...changes.map((c) => Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Row(
                    children: [
                      const Icon(Icons.arrow_forward, size: 12, color: AppColors.accent),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(c,
                          style: AppTypography.bodySm.copyWith(fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                      ),
                    ],
                  ),
                )),
                const SizedBox(height: 10),
                Text(
                  'Regenerate future workouts from today? Past completed workouts will be kept.',
                  style: AppTypography.bodySm.copyWith(color: AppColors.textDim),
                ),
                if (targetImpact != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    TargetImpactCopy.alreadyUpdatedEyebrow,
                    style: AppTypography.monoXs.copyWith(
                        color: AppColors.textMute, letterSpacing: 2),
                  ),
                  const SizedBox(height: 4),
                  TargetImpactLines(
                      impact: targetImpact, savedPlanExists: savedPlanExists),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text('Keep Current Plan',
                    style: AppTypography.bodySm.copyWith(color: AppColors.textDim)),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                style: TextButton.styleFrom(
                  backgroundColor: AppColors.accent.withValues(alpha: 0.08),
                ),
                child: Text('Reschedule',
                    style: AppTypography.bodySm.copyWith(fontWeight: FontWeight.w700, color: AppColors.accent)),
              ),
            ],
          ),
        );

        if (shouldReschedule == true && !mounted) {
          // The screen went while the question was open: same skip, recorded.
          unawaited(
              ErrorTelemetry.logEvent('profile_edit_reschedule_skipped_closed'));
        }
        if (shouldReschedule == true && mounted) {
          final profile = ref.read(userProfileProvider);
          final experience = (profile['fitness_experience'] as String?) ?? 'intermediate';
          final currentPhase = (UserRepository.instance.getProgress()?['current_phase'] as num?)?.toInt() ?? 1;

          final preferredDays = chosenTrainingDays(_daysPerWeek);

          await WorkoutScheduleService.instance.generateAndScheduleFromDate(
            goal: _goal,
            equipment: _equipment,
            daysPerWeek: _daysPerWeek,
            fromDate: DateTime.now(),
            experienceLevel: experience,
            phase: currentPhase,
            preferredDays: preferredDays,
            injuries: _injuries, // U4: editing injuries now re-plans around them
          );
        }
      }

      // Refresh train plan providers after potential rescheduling.
      container.invalidate(currentPlanProvider);
      container.invalidate(todayWorkoutProvider);
      container.invalidate(calendarWeekProvider);
      container.invalidate(aiInsightProvider);  // F5 — refresh home insight after regen

      // Push updated profile to Supabase immediately (fire-and-forget).
      final userId = SupabaseService.instance.currentUser?.id;
      if (userId != null) {
        unawaited(SyncService.instance.syncProfileNow(userId));
      }
      unawaited(SyncService.instance.pushSnapshot());

      if (mounted && targetImpact != null && !impactShown) {
        await showTargetImpactDialog(context,
            impact: targetImpact, savedPlanExists: savedPlanExists);
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              editProfileSavedMessage(
                rescheduled:
                    planChanged && WorkoutScheduleService.instance.hasPlan(),
                strategyNotSaved: strategyNotSaved,
              ),
              style: AppTypography.bodySm.copyWith(color: Colors.white),
            ),
            backgroundColor: AppColors.ok,
          ),
        );
        _leave();
      }
    } catch (e) {
      final errStr = e.toString();
      final clipped = errStr.length > 500 ? errStr.substring(0, 500) : errStr;
      unawaited(ErrorTelemetry.logEvent('profile_edit_save_failed',
          message: clipped));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Failed to save: $e',
              style: AppTypography.bodySm.copyWith(color: Colors.white),
            ),
            backgroundColor: AppColors.bad,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }
}

Set<String> _choices(List<String> picked) => picked.toSet()..remove('none');

/// Whether two picked lists hold the same choices: the order does not count, and
/// `['none']` is the empty list (O17).
@visibleForTesting
bool sameChoices(List<String> a, List<String> b) =>
    setEquals(_choices(a), _choices(b));

/// `Injuries: none → Knee`: what changed in a picked list, by name; null when
/// nothing did. A count could not tell (`1 → 1`, O17).
@visibleForTesting
String? listChangeLine(String title, List<String> before, List<String> after,
    String Function(String token) label) {
  if (sameChoices(before, after)) return null;
  String names(List<String> picked) {
    final labels = _choices(picked).map(label).toList()..sort();
    return labels.isEmpty ? 'none' : labels.join(', ');
  }

  return '$title: ${names(before)} → ${names(after)}';
}

/// Pure helper extracted from `_EditProfileScreenState._save` (a2b-2,
/// single-owner batch, 2026-09-27) — mirrors `computePlanChanged` below.
/// Returns the subset of `diet_preference` / `lifestyle_activity` /
/// `injuries` that actually changed this save, which the caller passes to
/// `UserRepository.lockCoachExtractionFields` (migration 148). A field
/// re-saved with its unchanged value is deliberately excluded — locking is
/// meant to fire on a real edit, not on every save of the screen.
@visibleForTesting
List<String> computeCoachExtractionFieldsToLock({
  required String dietPreference,
  required String originalDietPreference,
  required String lifestyleActivity,
  required String originalLifestyleActivity,
  required List<String> injuries,
  required List<String> originalInjuries,
}) {
  return <String>[
    if (dietPreference != originalDietPreference) 'diet_preference',
    if (lifestyleActivity != originalLifestyleActivity) 'lifestyle_activity',
    if (!sameChoices(injuries, originalInjuries)) 'injuries',
  ];
}

/// Pure helper extracted from `_EditProfileScreenState._save` so the
/// reschedule trigger can be unit-tested without instantiating the
/// widget. Mirrors the boolean exactly — keep in sync with B-2.
@visibleForTesting
bool computePlanChanged({
  required int daysPerWeek,
  required int originalDaysPerWeek,
  required String goal,
  required String originalGoal,
  required String equipment,
  required String originalEquipment,
  required String fitnessExperience,
  required String originalFitnessExperience,
  required int? sessionDuration,
  required int? originalSessionDuration,
  required String physiqueFocus,
  required String originalPhysiqueFocus,
  required List<String> injuries,
  required List<String> originalInjuries,
  required List<String> equipmentExclusions,
  required List<String> originalEquipmentExclusions,
  required List<String> equipmentOwned,
  required List<String> originalEquipmentOwned,
}) {
  return daysPerWeek != originalDaysPerWeek ||
      goal != originalGoal ||
      equipment != originalEquipment ||
      fitnessExperience != originalFitnessExperience ||
      sessionDuration != originalSessionDuration ||
      physiqueFocus != originalPhysiqueFocus ||
      !sameChoices(injuries, originalInjuries) ||
      !sameChoices(equipmentExclusions, originalEquipmentExclusions) ||
      // ⑦ OI-89: owning a new item WIDENS the pool, so the plan can improve.
      // It joins the existing eight fields on the "Reschedule Workouts?" prompt
      // rather than regenerating silently — no new regeneration behaviour, and
      // the user stays in control of when their plan changes under them.
      !sameChoices(equipmentOwned, originalEquipmentOwned);
}
