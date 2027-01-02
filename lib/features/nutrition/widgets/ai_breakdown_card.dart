import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/logged_unknown_rules.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/bare_input_decoration.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/text_room.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';
import 'package:icanbefitter/shared/widgets/sheet_top_bar.dart';
import '../providers/nutrition_provider.dart';
import '../services/meal_slot_inference.dart';

/// Shows the AI-analysed food breakdown card with items, macros, and save/cancel.
class AiBreakdownCard extends ConsumerStatefulWidget {
  const AiBreakdownCard({super.key});

  @override
  ConsumerState<AiBreakdownCard> createState() => _AiBreakdownCardState();
}

class _AiBreakdownCardState extends ConsumerState<AiBreakdownCard> {
  /// Guards against double-tap while the first [saveMeal] await is in flight.
  /// On success the card vanishes (state cleared), so the second tap would
  /// fall through harmlessly — but on failure the card stays visible (correct:
  /// user can retry), and without this flag a second tap fires a second
  /// [NutritionWriteService.logMeal] call. Pattern mirrors scan_meal_section.dart.
  bool _saving = false;

  @override
  Widget build(BuildContext context) {
    final breakdown = ref.watch(aiBreakdownProvider);
    if (breakdown == null) return const SizedBox.shrink();

    // Show error state if AI analysis failed
    if (breakdown.error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
        child: WardCard(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(Icons.error_outline, color: AppColors.bad, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  breakdown.error!,
                  style: AppTypography.bodySm.copyWith(color: AppColors.bad),
                ),
              ),
            ],
          ),
        ),
      );
    }

    // Slot chip — time-inferred default, user can override via popup menu.
    // Writing through `mealTypeProvider` so the SCAN flow (or any other
    // consumer) can pick the same slot if they share the card.
    final slot = ref.watch(mealTypeProvider);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
      child: WardCard(
        variant: WardCardVariant.hero,
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      breakdown.mealName,
                      style: AppTypography.h3,
                    ),
                  ),
                  WardChip(
                    label: '${breakdown.totalKcal} KCAL',
                    tone: WardChipTone.gold,
                  ),
                ],
              ),
            ),

            // Slot chip row — Logging to: 🍱 LUNCH ▾
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: LoggingToLine(
                chip: MealSlotChip(
                  slot: slot,
                  onSelected: (s) =>
                      ref.read(mealTypeProvider.notifier).select(s),
                ),
              ),
            ),

            const WardRule(gold: true, margin: EdgeInsets.zero),

            // Food items
            ...breakdown.items.asMap().entries.map(
                  (e) => _buildItemRow(context, ref, e.value, e.key),
                ),

            const WardRule(margin: EdgeInsets.zero),
            // Footer buttons
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: _saving
                          ? null
                          : () async {
                              setState(() => _saving = true);
                              final messenger = ScaffoldMessenger.of(context);
                              final result = await ref
                                  .read(aiBreakdownProvider.notifier)
                                  .saveMeal(mealType: slot);
                              if (!context.mounted) return;
                              if (result.success) {
                                unawaited(HapticFeedback.lightImpact());
                                messenger.showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'Meal saved ✓',
                                      style: AppTypography.body,
                                    ),
                                    backgroundColor: AppColors.ok,
                                    duration: const Duration(seconds: 2),
                                  ),
                                );
                                // State cleared by notifier on success; widget
                                // will unmount — no need to reset _saving.
                              } else if (result.isInFlight) {
                                // OI-493 Landing B (B7): this card was remounted
                                // while its first save runs; that save decides.
                                // Neutral, not "Already saved." (it may still
                                // fail) and not an error.
                                setState(() => _saving = false);
                                messenger.showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'Saving meal…',
                                      style: AppTypography.body,
                                    ),
                                    backgroundColor: AppColors.card,
                                    duration: const Duration(seconds: 2),
                                  ),
                                );
                              } else {
                                setState(() => _saving = false);
                                messenger.showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      result.isNoState
                                          ? 'Already saved.'
                                          : 'Could not save — try again.',
                                      style: AppTypography.body,
                                    ),
                                    backgroundColor: AppColors.bad,
                                    duration: const Duration(seconds: 3),
                                  ),
                                );
                              }
                            },
                      child: AnimatedOpacity(
                        opacity: _saving ? 0.45 : 1.0,
                        duration: const Duration(milliseconds: 150),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          decoration: BoxDecoration(
                            color: AppColors.accent,
                            borderRadius:
                                BorderRadius.circular(AppRadius.sharp),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            'SAVE MEAL',
                            style: AppTypography.mono.copyWith(
                              color: AppColors.bgDeep,
                              letterSpacing: 2,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: () =>
                        ref.read(aiBreakdownProvider.notifier).clear(),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 18, vertical: 11),
                      decoration: BoxDecoration(
                        border: Border.all(color: AppColors.line2),
                        borderRadius: BorderRadius.circular(AppRadius.sharp),
                      ),
                      child: Text(
                        'CANCEL',
                        style: AppTypography.mono.copyWith(
                          color: AppColors.textDim,
                          letterSpacing: 2,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildItemRow(
      BuildContext context, WidgetRef ref, AiFoodItem item, int index) {
    final tight = textRoomIsTight(context);
    final macros = <Widget>[
      // Macros — PRO / CARB / FAT / FIBER / KCAL. Colors:
      // protein=gold, carb=parchment, fat=ghee-amber, fiber=teal, kcal=parchment.
      _macroCol(item.unknown.contains('protein') ? '?' : item.protein,
          'PRO', AppColors.accent),
      _macroCol(item.unknown.contains('carbs') ? '?' : item.carbs,
          'CARB', AppColors.textPrimary),
      _macroCol(item.unknown.contains('fat') ? '?' : item.fat,
          'FAT', AppColors.warn),
      _macroCol('${item.fiber}g', 'FIBER', AppColors.ok),
      _macroCol('${item.calories}', 'KCAL', AppColors.textPrimary),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.line2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Name & quantity
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      // Obs#7: the 5 fixed-width macro cols + edit button can
                      // squeeze this Expanded to ~0 width on a narrow frame; without
                      // maxLines the name then wrapped ONE CHARACTER PER LINE
                      // (vertical). Single-line + ellipsis renders it horizontally.
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.body.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.quantity,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodySm.copyWith(
                        color: AppColors.textDim,
                      ),
                    ),
                  ],
                ),
              ),
              if (!tight) ...[
                for (var i = 0; i < macros.length; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  macros[i],
                ],
              ],
              const SizedBox(width: 8),

              // Edit button — tappable
              GestureDetector(
                onTap: () => _showEditItemSheet(context, ref, item, index),
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: AppColors.input,
                    borderRadius: BorderRadius.circular(AppRadius.sharp),
                    border: Border.all(
                        color: AppColors.accent.withValues(alpha: 0.3)),
                  ),
                  child: const Icon(
                    Icons.edit,
                    size: 12,
                    color: AppColors.accent,
                  ),
                ),
              ),
            ],
          ),
          // With large text on a narrow phone the five numbers go under the name
          // (OI-715): beside it they left it no width.
          if (tight)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Wrap(spacing: 14, runSpacing: 4, children: macros),
            ),
          // OI-655 / step 7: a saved food with a blank value says so. The
          // caption sits on its OWN full-width line under the row, wrapping
          // with no clamp: the row's name column is squeezed by the macro
          // columns and by text scale, and a caption in it was cut to "Protein,
          // carbs and fat u...". The name and quantity lines keep their single
          // line (Obs#7: a squeezed column wraps one character per line).
          if (item.unknown.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                loggedUnknownItemCaption(item.unknown),
                key: const Key('ai_item_unknown_caption'),
                style: AppTypography.bodySm.copyWith(
                  color: AppColors.warn,
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _showEditItemSheet(
      BuildContext context, WidgetRef ref, AiFoodItem item, int index) {
    final calCtrl = TextEditingController(text: '${item.calories}');
    // Step 7: a macro the saved food has no value for starts BLANK (hint "?",
    // the same mark the row shows; a longer word does not fit a fifth of the
    // sheet), so an untouched Save keeps the marker and a typed number clears it.
    // Every other field is prefilled as before.
    String prefill(String field, String shown) =>
        item.unknown.contains(field) ? '' : shown.replaceAll('g', '');
    final proteinCtrl =
        TextEditingController(text: prefill('protein', item.protein));
    final carbsCtrl =
        TextEditingController(text: prefill('carbs', item.carbs));
    final fatCtrl = TextEditingController(text: prefill('fat', item.fat));
    final initialTexts = {
      'protein': proteinCtrl.text,
      'carbs': carbsCtrl.text,
      'fat': fatCtrl.text,
    };
    final fiberCtrl = TextEditingController(text: '${item.fiber}');

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      // The sheet's own context: a page inside the tabs reads the keyboard
      // height as 0.
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.only(
            bottom: MediaQuery.of(sheetContext).viewInsets.bottom),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.vertical(
                top: Radius.circular(AppRadius.card)),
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
                      'EDIT — ${item.name}'.toUpperCase(),
                      style: AppTypography.mono.copyWith(
                        color: AppColors.textMute,
                        letterSpacing: 2,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                            child: _editField(
                                'Calories', calCtrl, AppColors.accent,
                                maxIntDigits: 5)),
                        const SizedBox(width: 6),
                        Expanded(
                            child: _editField('Protein (g)', proteinCtrl,
                                AppColors.accent,
                                hint: item.unknown.contains('protein')
                                    ? '?'
                                    : null)),
                        const SizedBox(width: 6),
                        Expanded(
                            child: _editField('Carbs (g)', carbsCtrl,
                                AppColors.warn,
                                hint: item.unknown.contains('carbs')
                                    ? '?'
                                    : null)),
                        const SizedBox(width: 6),
                        Expanded(
                            child: _editField('Fat (g)', fatCtrl, AppColors.bad,
                                hint: item.unknown.contains('fat')
                                    ? '?'
                                    : null)),
                        const SizedBox(width: 6),
                        Expanded(
                            child:
                                _editField('Fiber (g)', fiberCtrl, AppColors.ok,
                                    maxIntDigits: 3, last: true)),
                      ],
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: GestureDetector(
                        onTap: () {
                          ref.read(aiBreakdownProvider.notifier).updateItem(
                                index,
                                calories: wholeNumberOf(calCtrl.text) ?? item.calories,
                                protein: wholeNumberOf(proteinCtrl.text) ?? 0,
                                carbs: wholeNumberOf(carbsCtrl.text) ?? 0,
                                fat: wholeNumberOf(fatCtrl.text) ?? 0,
                                fiber: wholeNumberOf(fiberCtrl.text) ?? item.fiber,
                                stated: statedByWholeNumber(
                                  initial: initialTexts,
                                  current: {
                                    'protein': proteinCtrl.text,
                                    'carbs': carbsCtrl.text,
                                    'fat': fatCtrl.text,
                                  },
                                ),
                              );
                          Navigator.of(context).pop();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          decoration: BoxDecoration(
                            color: AppColors.accent,
                            borderRadius:
                                BorderRadius.circular(AppRadius.sharp),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            'SAVE',
                            style: AppTypography.mono.copyWith(
                              color: AppColors.bgDeep,
                              letterSpacing: 2,
                            ),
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
      ),
    );
  }

  /// A field's whole number, or null (number-field 3b: the shared parse, so
  /// a sign, an exponent or `Infinity` can never reach the save).

  Widget _editField(String label, TextEditingController ctrl, Color color,
      {String? hint, int maxIntDigits = 4, bool last = false}) {
    return Column(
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
        Container(
          decoration: BoxDecoration(
            color: AppColors.input,
            borderRadius: BorderRadius.circular(AppRadius.sharp),
            border: Border.all(color: color.withValues(alpha: 0.3)),
          ),
          // Whole numbers only (the shared field with no decimals): a space, a
          // sign or a point is refused, so it can never save 0 or read as a
          // statement under the typed-field marker rule. Calories 5 digits,
          // macros 4, fiber 3 (number-field 3b).
          child: WardNumberInput(
            controller: ctrl,
            maxIntDigits: maxIntDigits,
            maxDecimals: 0,
            last: last,
            style: AppTypography.body.copyWith(
              fontWeight: FontWeight.w600,
              color: color,
            ),
            decoration: InputDecoration(
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              isDense: true,
              hintText: hint,
              hintStyle: AppTypography.bodySm.copyWith(
                color: AppColors.textDim,
              ),
            ).bare,
          ),
        ),
      ],
    );
  }

  Widget _macroCol(String value, String label, Color color) {
    return Column(
      children: [
        Text(
          value,
          style: AppTypography.body.copyWith(
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
        Text(
          label,
          style: AppTypography.monoXs.copyWith(
            color: AppColors.textMute,
            letterSpacing: 1.2,
          ),
        ),
      ],
    );
  }
}

/// "LOGGING TO [chip]": the one line above every list that logs a meal (the
/// AI card, the photo scan, the search). The chip goes under the words when the
/// two do not fit side by side, as BREAKFAST does with large text (OI-687).
class LoggingToLine extends StatelessWidget {
  const LoggingToLine({super.key, required this.chip});

  final MealSlotChip chip;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'LOGGING TO',
            style: AppTypography.monoXs.copyWith(
              color: AppColors.textMute,
              letterSpacing: 1.5,
            ),
          ),
          chip,
        ],
      ),
    );
  }
}

/// Inline chip that shows the inferred meal slot with a dropdown caret.
/// Tap opens a 4-option `PopupMenuButton` so the user can override the
/// inference (e.g. logging yesterday's dinner at noon).
///
/// Reused across the AI-breakdown card and the scan-meal editor to keep
/// the affordance consistent.
class MealSlotChip extends StatelessWidget {
  const MealSlotChip({
    super.key,
    required this.slot,
    required this.onSelected,
  });

  final String slot;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final emoji = mealSlotEmoji(slot);
    final label = mealSlotLabel(slot);

    return PopupMenuButton<String>(
      onSelected: onSelected,
      tooltip: 'Change meal slot',
      color: AppColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.sharp),
        side: const BorderSide(color: AppColors.line2),
      ),
      itemBuilder: (ctx) => [
        for (final s in mealSlotKeys)
          PopupMenuItem<String>(
            value: s,
            child: Row(
              children: [
                Text(mealSlotEmoji(s)),
                const SizedBox(width: 8),
                Text(
                  mealSlotLabel(s),
                  style: AppTypography.mono.copyWith(
                    color: s == slot
                        ? AppColors.accent
                        : AppColors.textPrimary,
                    letterSpacing: 2,
                  ),
                ),
              ],
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: AppColors.accentSoft,
          borderRadius: BorderRadius.circular(AppRadius.sharp),
          border: Border.all(
            color: AppColors.accent.withValues(alpha: 0.30),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(emoji, style: const TextStyle(fontSize: 13)),
            const SizedBox(width: 6),
            Text(
              label,
              style: AppTypography.mono.copyWith(
                color: AppColors.accent,
                letterSpacing: 2,
              ),
            ),
            const SizedBox(width: 4),
            const Icon(
              Icons.arrow_drop_down,
              color: AppColors.accent,
              size: 14,
            ),
          ],
        ),
      ),
    );
  }
}
