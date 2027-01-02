// The Edit Macros bottom sheet of a logged meal entry, extracted from
// `screens/nutrition_screen.dart` by programme step 6d-i (OI-587, plan
// `docs/plans/custom-food-logged-unknown.md`) so it can be pumped in a test.
//
// What is new is the "unknown" handling. A logged own food whose protein, carbs
// or fat was blank counts as 0 in the entry's stored totals (the day total is by
// design) but the entry REMEMBERS which values were unknown (`unknown_fields`):
//   * a field the entry remembers as unknown shows its stored total (the KNOWN
//     part of a mixed meal) with a caption, or BLANK with the hint "unknown" when
//     that total is 0 (a fully unknown value must not read 0);
//   * Save writes such a field only when the user CHANGED its text to another
//     number (`typedFields`): an untouched field is left out of the update (its
//     stored total is never rewritten from a rounded prefill) and stays unknown;
//     a typed value, 0 included, is a statement and the entry stops remembering it.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/logged_unknown_rules.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/number_input.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';
import 'package:icanbefitter/shared/widgets/sheet_top_bar.dart';
import '../providers/nutrition_provider.dart';
import '../services/meal_slot_inference.dart';
import 'move_meal_sheet.dart' show moveMealOwnerChanged;

/// The five numeric fields of the sheet, in display order.
const List<String> kEditMacrosFields = [
  'calories',
  'protein',
  'carbs',
  'fat',
  'fiber',
];

/// The text each field is PREFILLED with, from the entry's stored totals: the
/// whole-number total (as before), except a field the entry remembers as unknown
/// whose total is 0, which starts BLANK (it must not read as a known 0).
Map<String, String> editMacrosInitialText(Map<String, dynamic> meal) {
  final unknown = normalizeUnknownFields(meal[kEntryUnknownKey]);
  final out = <String, String>{};
  for (final f in kEditMacrosFields) {
    final total = (meal['total_$f'] as num?)?.toInt() ?? 0;
    out[f] = (unknown.contains(f) && total <= 0) ? '' : '$total';
  }
  return out;
}

/// What Save sends, pure. A known field is `parseNumberInput(text) ?? 0`, except
/// a field whose text still equals its prefill, which sends the prefill's own
/// value as before (`double.tryParse`), so a legacy stored negative total is
/// never zeroed by a save that did not touch it (number-field 3b B-pass P2-1);
/// an UNKNOWN field is sent only when typed (null = leave the stored total
/// alone); [stated] are the typed unknown fields.
typedef EditMacrosSavePlan = ({
  double calories,
  double? protein,
  double? carbs,
  double? fat,
  double fiber,
  Set<String> stated,
});

EditMacrosSavePlan editMacrosSavePlan({
  required Map<String, String> initial,
  required Map<String, String> current,
  required List<String> unknown,
}) {
  final typed = typedFields(initial: initial, current: current);
  double valueOf(String f) {
    final text = current[f] ?? '';
    if (text == (initial[f] ?? '')) return double.tryParse(text) ?? 0;
    return parseNumberInput(text) ?? 0;
  }

  double? macro(String f) {
    final v = valueOf(f);
    if (!unknown.contains(f)) return v;
    return typed.contains(f) ? v : null;
  }

  return (
    calories: valueOf('calories'),
    protein: macro('protein'),
    carbs: macro('carbs'),
    fat: macro('fat'),
    fiber: valueOf('fiber'),
    stated: {for (final f in unknown) if (typed.contains(f)) f},
  );
}

/// APK Test #12.6 / Obs 7 — derive a meal display title from the canonical
/// nutrition contract. Mirrors `TodaysMealsCard._deriveMealDisplayName` so the
/// edit sheet header reads the same way as the inline meal row.
String deriveMealTitle(Map<String, dynamic> meal) {
  final itemsArr = meal['items'];
  if (itemsArr is List && itemsArr.isNotEmpty) {
    final names = itemsArr
        .whereType<Map>()
        .map((m) => (m['name'] as String?)?.trim())
        .whereType<String>()
        .where((n) => n.isNotEmpty)
        .toList();
    if (names.isNotEmpty) return names.join(' · ');
  }
  final mealType = (meal['meal_type'] as String?)?.trim();
  if (mealType != null && mealType.isNotEmpty) {
    return '${mealType[0].toUpperCase()}${mealType.substring(1)}';
  }
  return 'Logged meal';
}

/// The caption under the fields: "Protein and fat: partly unknown in this meal;
/// the number shown leaves them out."
String editMacrosUnknownCaption(List<String> unknown) {
  String cap(String s) => s[0].toUpperCase() + s.substring(1);
  final list = unknown.length <= 1
      ? unknown.join()
      : '${unknown.sublist(0, unknown.length - 1).join(', ')} and ${unknown.last}';
  return '${cap(list)}: partly unknown in this meal; the number shown leaves '
      '${unknown.length == 1 ? 'it' : 'them'} out.';
}

/// Opens the sheet for [meal] (a whole `nlog_*` row map).
void showEditMacrosSheet(BuildContext context, Map<String, dynamic> meal) {
  // APK Test #12.6 / Obs 7 — accept either `id` or `log_key`.
  final logId = (meal['id'] as String?) ?? (meal['log_key'] as String?);
  if (logId == null) {
    // ignore: discarded_futures
    ErrorTelemetry.logEvent(
      'edit_meal_missing_id',
      message: 'meal_type=${meal['meal_type'] ?? 'null'} '
          'date=${meal['date'] ?? 'null'}',
    );
    return;
  }
  showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => EditMacrosSheet(meal: meal, logId: logId),
  );
}

class EditMacrosSheet extends ConsumerStatefulWidget {
  const EditMacrosSheet({super.key, required this.meal, required this.logId});

  final Map<String, dynamic> meal;
  final String logId;

  @override
  ConsumerState<EditMacrosSheet> createState() => _EditMacrosSheetState();
}

class _EditMacrosSheetState extends ConsumerState<EditMacrosSheet> {
  late final Map<String, String> _initial;
  late final Map<String, TextEditingController> _ctl;
  late final List<String> _unknown;
  late final String _initialSlot;
  late final ValueNotifier<String> _slot;
  late final String? _ownerAtOpen;

  @override
  void initState() {
    super.initState();
    _initial = editMacrosInitialText(widget.meal);
    _unknown = normalizeUnknownFields(widget.meal[kEntryUnknownKey]);
    _ctl = {
      for (final f in kEditMacrosFields)
        f: TextEditingController(text: _initial[f]),
    };
    // Task 5 (Obs 1 — retag): the SAVE predicate compares against the
    // selector's own initial value (round-2 plan review, 2026-09-20).
    _initialSlot = resolveInitialMealSlot(widget.meal);
    _slot = ValueNotifier<String>(_initialSlot);
    // Same rule as the Move sheet: a Save after an account change refuses.
    _ownerAtOpen = HiveUserSession.currentOwnerHash;
  }

  @override
  void dispose() {
    for (final c in _ctl.values) {
      c.dispose();
    }
    _slot.dispose();
    super.dispose();
  }

  void _save() {
    if (moveMealOwnerChanged(_ownerAtOpen, HiveUserSession.currentOwnerHash)) {
      // The Move sheet's rule and copy: a refusal is said, never silent (B-pass
      // 6d-i). The messenger is captured BEFORE the pop that unmounts this sheet.
      final messenger = ScaffoldMessenger.maybeOf(context);
      // ignore: discarded_futures
      ErrorTelemetry.logEvent(
        'edit_macros_owner_changed',
        message: 'the signed-in account changed while the sheet was open',
      );
      Navigator.of(context).pop();
      messenger?.showSnackBar(
        wardMessage('That meal changed. Open it again.', tone: WardMessageTone.bad),
      );
      return;
    }
    final plan = editMacrosSavePlan(
      initial: _initial,
      current: {for (final f in kEditMacrosFields) f: _ctl[f]!.text},
      unknown: _unknown,
    );
    final newSlot = _slot.value;
    if (newSlot != _initialSlot) {
      NutritionWriteService.instance.moveMealLog(
        logKey: widget.logId,
        newMealType: newSlot,
        macroUpdates: {
          'total_calories': plan.calories,
          if (plan.protein != null) 'total_protein': plan.protein!,
          if (plan.carbs != null) 'total_carbs': plan.carbs!,
          if (plan.fat != null) 'total_fat': plan.fat!,
          'total_fiber': plan.fiber,
        },
        statedFields: plan.stated,
      );
    } else {
      ref.read(foodLogProvider.notifier).updateFoodLog(
            logId: widget.logId,
            calories: plan.calories,
            protein: plan.protein,
            carbs: plan.carbs,
            fat: plan.fat,
            fiber: plan.fiber,
            statedFields: plan.stated,
          );
    }
    Navigator.of(context).pop();
  }

  // number-field 3b (diagnose 4f7a3c): the shared field, whole numbers only
  // (the prefill is an int): a sign, an exponent, a letter or a decimal is
  // refused; the save parses with `parseNumberInput`, so `-5`, `1e9` and
  // `Infinity` can never reach `updateFoodLog`'s `.round()`.
  static const Map<String, int> _maxIntDigits = {
    'calories': 5,
    'protein': 4,
    'carbs': 4,
    'fat': 4,
    'fiber': 3,
  };

  Widget _macroField(String label, String field, Color accentColor) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: AppTypography.monoXs.copyWith(
              color: AppColors.textMute,
              letterSpacing: 1.5,
            ),
          ),
          const SizedBox(height: 4),
          WardNumberInput(
            fieldKey: Key('edit_macros_field_$field'),
            controller: _ctl[field]!,
            maxIntDigits: _maxIntDigits[field]!,
            maxDecimals: 0,
            last: field == 'fiber',
            style: AppTypography.h3.copyWith(color: accentColor),
            decoration: InputDecoration(
              filled: true,
              fillColor: AppColors.input,
              hintText: _unknown.contains(field) ? 'unknown' : null,
              hintStyle: AppTypography.bodySm
                  .copyWith(fontSize: 12, color: AppColors.textDim),
              // 6 px a side (was 10): at 320 px and text scale 1.3 the hint
              // "unknown" needs 65.5 px and the box was 62.7 (B-pass 6d-i).
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
              border: const UnderlineInputBorder(
                borderSide: BorderSide(color: AppColors.line2),
              ),
              enabledBorder: const UnderlineInputBorder(
                borderSide: BorderSide(color: AppColors.line2),
              ),
              focusedBorder: UnderlineInputBorder(
                borderSide: BorderSide(color: accentColor, width: 1.5),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppRadius.card)),
      ),
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetTopBar(),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'EDIT MACROS',
                    style: AppTypography.mono.copyWith(
                      color: AppColors.textMute,
                      letterSpacing: 2,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(deriveMealTitle(widget.meal), style: AppTypography.h2),
                  const SizedBox(height: 16),
                  // Two rows (3 + 2), not five columns: in five columns a field is about
                  // 40 px of text width at 360 px and the hint "unknown" (DM Sans, 12 px:
                  // 50.4 px, measured from the font's advances) was cut to "unkn..." on
                  // every common phone, and it is the ONLY sign in a blank unknown field.
                  Row(
                    children: [
                      _macroField('Calories', 'calories', AppColors.accent),
                      const SizedBox(width: 6),
                      _macroField('Protein (g)', 'protein', AppColors.accent),
                      const SizedBox(width: 6),
                      _macroField('Carbs (g)', 'carbs', AppColors.warn),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      _macroField('Fat (g)', 'fat', AppColors.bad),
                      const SizedBox(width: 6),
                      _macroField('Fiber (g)', 'fiber', AppColors.ok),
                      const SizedBox(width: 6),
                      const Expanded(child: SizedBox.shrink()),
                    ],
                  ),
                  if (_unknown.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      editMacrosUnknownCaption(_unknown),
                      key: const Key('edit_macros_unknown_caption'),
                      style: AppTypography.bodySm
                          .copyWith(fontSize: 12, color: AppColors.textDim),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Text(
                    'MEAL SLOT',
                    style: AppTypography.mono.copyWith(
                      color: AppColors.textMute,
                      letterSpacing: 2,
                      fontSize: 10,
                    ),
                  ),
                  const SizedBox(height: 6),
                  MealSlotSelector(selectedMealType: _slot),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      key: const Key('edit_macros_save'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.accent,
                        foregroundColor: AppColors.bgDeep,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppRadius.sharp),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      onPressed: _save,
                      child: Text(
                        'SAVE',
                        style: AppTypography.mono.copyWith(
                          color: AppColors.bgDeep,
                          letterSpacing: 2,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
    );
  }
}

/// Meal-slot selector row for the Edit Macros sheet (Task 5,
/// food-logging-observations batch, Obs 1 — retag). Highlights whichever slot
/// [selectedMealType] currently holds; tapping another slot's chip updates the
/// notifier so the sheet's SAVE handler can read the final choice.
///
/// Deliberately a top-level widget so it can be pumped directly in a widget test
/// — see `test/widgets/edit_macros_sheet_retag_test.dart`. Moved here from
/// `nutrition_screen.dart` (which re-exports it) by step 6d-i.
class MealSlotSelector extends StatelessWidget {
  const MealSlotSelector({super.key, required this.selectedMealType});

  final ValueNotifier<String> selectedMealType;

  static const slots = mealSlotKeys;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: selectedMealType,
      // A Wrap, not a Row: four chips in one line overflowed at 320 and 360 px
      // (found by the first widget test that pumped this sheet, step 6d-i).
      builder: (context, value, _) => Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final slot in slots)
            GestureDetector(
              onTap: () => selectedMealType.value = slot,
              child: WardChip(
                label: mealSlotLabel(slot),
                tone: value == slot
                    ? WardChipTone.gold
                    : WardChipTone.neutral,
              ),
            ),
        ],
      ),
    );
  }
}
