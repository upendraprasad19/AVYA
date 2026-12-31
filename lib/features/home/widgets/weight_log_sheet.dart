import 'dart:async';

import 'package:icanbefitter/core/copy/target_impact_copy.dart';
import 'package:icanbefitter/core/utils/weight_entries.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/copy/measurement_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/bare_input_decoration.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/weight_photo_flags.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/number_input.dart';
import 'package:icanbefitter/shared/widgets/wardroom/ward_number_input.dart';
import 'package:icanbefitter/shared/widgets/sheet_top_bar.dart';
import '../../profile/services/weigh_in_target_refresh.dart';
import '../providers/home_provider.dart';
import '../../profile/providers/measurement_flag_provider.dart';
import '../../profile/providers/measurement_prompt_provider.dart';
import '../../profile/repositories/progress_photo_repository.dart';
import '../../profile/services/measurement_prompt_rules.dart';
import '../../profile/widgets/body_measurements_sheet.dart';
import 'weight_photo_check_in_row.dart';

/// The one way the weight sheet is opened.
Future<void> showWeightLogSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const WeightLogSheet(),
    );

/// Bottom sheet for quickly logging today's weight from the home screen.
class WeightLogSheet extends ConsumerStatefulWidget {
  const WeightLogSheet({super.key});

  @override
  ConsumerState<WeightLogSheet> createState() => _WeightLogSheetState();
}

class _WeightLogSheetState extends ConsumerState<WeightLogSheet> {
  late TextEditingController _controller;
  String? _lastDate;
  double? _lastWeight;

  /// L2b Landing B (E2): whether to offer the body-measurements link. LATCHED
  /// once in [initState] (a prompt change while the sheet is open must not add
  /// or remove the link, which would re-create the autofocused field's subtree),
  /// and the flag is read first so an OFF build never creates the prompt
  /// provider. With the flag OFF this stays false and `build` returns today's
  /// tree verbatim.
  bool _showMeasurementsLink = false;

  /// Weight photo timeline, slice 1: whether the weekly photo check-in row is
  /// shown. LATCHED once in [initState] for the same reason as the link above
  /// (the kill switch flipping while the sheet is open must not add or remove
  /// the row or the scroll view around the autofocused field). Read without
  /// `ref`; with the switch set, `build` returns the tree without the row.
  bool _showPhotoCheckIn = false;

  /// A save is in flight.
  bool _saving = false;

  /// The text the weight field opened with. A field still showing it holds a
  /// PREFILL (the last weigh-in or the profile weight), not a weight the user
  /// typed: see [_photoWeight]. Empty when there is neither: the field starts
  /// empty, never with a made-up number (number-field 3a-1, founder
  /// 2026-12-14).
  String _seedText = '';

  @override
  void initState() {
    super.initState();
    _loadLastWeightData();
    _controller =
        TextEditingController(text: _lastWeight?.toStringAsFixed(1) ?? '');
    _seedText = _controller.text;
    _showMeasurementsLink = ref.read(measurementsEnabledProvider) &&
        ref.read(measurementPromptProvider) != MeasurementPrompt.none;
    _showPhotoCheckIn = !weightPhotoCheckInDisabled();
    if (_showPhotoCheckIn) {
      // Best effort and silent; returns at once with no signed-in user.
      unawaited(ProgressPhotoRepository.instance.refreshIndex());
    }
  }

  /// The weight stored with a photo added from this sheet: the field's value
  /// (20-300 kg) only when the user TYPED it now (the text differs from the
  /// prefill) or it is a weigh-in logged today; otherwise null. Never an
  /// earlier day's weigh-in carried forward: the weight graph will plot this
  /// number at the photo's date.
  double? _photoWeight() {
    final parsed = parseNumberInput(_controller.text);
    if (parsed == null || parsed < 20 || parsed > 300) return null;
    final typedNow = _controller.text != _seedText;
    final loggedToday = _lastDate != null && _lastDate == istTodayStr();
    return (typedNow || loggedToday) ? parsed : null;
  }

  /// Read last weight from Hive — sets _lastWeight, _lastDate but does NOT
  /// touch _controller (not yet initialized).
  void _loadLastWeightData() {
    // OI-538 Landing 3b: the latest entry of the ONE weigh-in list, so the
    // sheet, Home's chart and the coach name the same last weight.
    final entries = weightEntriesOf(HiveService.instance.healthBox.toMap());
    String latestDate = entries.isEmpty ? '' : entries.last.date;
    double? latestWeight = entries.isEmpty ? null : entries.last.weight;

    final userBox = HiveService.instance.userBox;
    final profile = userBox.get('profile');
    if (profile is Map) {
      final profileWeight =
          (profile['current_weight_kg'] as num?)?.toDouble();
      if (latestWeight == null && profileWeight != null) {
        latestWeight = profileWeight;
      }
    }

    if (latestWeight != null) {
      _lastWeight = latestWeight;
      _lastDate = latestDate.isNotEmpty ? latestDate : null;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// The weight the field holds, or null when it holds none: read from the
  /// TEXT every time (a stale copy once let "7" + SAVE log 7.0 kg and the
  /// steppers jump from a value that was cleared; diagnose 9a4e2b).
  double? _typed() => parseNumberInput(_controller.text);

  /// Whether SAVE may log: a weight in 20..300 kg.
  bool get _canSave {
    final w = _typed();
    return w != null && w >= 20 && w <= 300;
  }

  /// The steppers start from what is in the field, else the last weight,
  /// else 70.0 (a starting point only for a tap on an empty field).
  void _increment(double delta) {
    const fallback = 70.0;
    final base = _typed() ?? _lastWeight ?? fallback;
    var next = ((base + delta) * 10).roundToDouble() / 10;
    if (next < 20) next = 20;
    if (next > 300) next = 300;
    setState(() {
      _controller.text = next.toStringAsFixed(1);
    });
  }

  /// Test entry to [_save] past the disabled button: `_save` re-checks the
  /// range itself (diagnose 9a4e2b), and only a direct call can prove it.
  @visibleForTesting
  Future<void> saveForTest() => _save();

  Future<void> _save() async {
    final weight = _typed();
    if (weight == null || weight < 20 || weight > 300) return;
    if (_saving) return;
    // The close button and SAVE are off until the write has finished.
    setState(() => _saving = true);

    // Bug w7r4c3 (APK Test #16.2) — await the HealthWriteService put
    // before invalidating, otherwise the provider rebuilds reading
    // stale Hive and the entries-count footer stays at the prior value
    // while the chart picks up the new dot on a later rebuild.
    final WeightLogResult result;
    try {
      result =
          await ref.read(weightLogNotifierProvider.notifier).logWeight(weight);
    } catch (_) {
      if (mounted) setState(() => _saving = false);
      rethrow;
    }
    if (!mounted) return;
    ref.invalidate(weightHistoryProvider);
    ref.invalidate(todayWeightLoggedProvider);

    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.targetsMoved
              ? TargetImpactCopy.weighInSnackbar(
                  caloriesFrom: result.caloriesFrom,
                  caloriesTo: result.caloriesTo ?? 0,
                  proteinFrom: result.proteinFrom,
                  proteinTo: result.proteinTo ?? 0,
                )
              : 'Weight logged \u2713',
          style: AppTypography.body.copyWith(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
        backgroundColor: AppColors.card,
        behavior: SnackBarBehavior.floating,
        duration: Duration(seconds: result.targetsMoved ? 5 : 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.card,
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppRadius.card)),
      ),
      padding: EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        0,
        AppSpacing.gutter,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetTopBar(busy: _saving),
          Flexible(
            child: _scrollIfLinked(Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Title — mono caps eyebrow
                Text(
                  'LOG WEIGHT',
                  style: AppTypography.mono.copyWith(
                    color: AppColors.accent,
                    letterSpacing: 3,
                  ),
                ),
                const SizedBox(height: 6),

                // Last logged
                if (_lastWeight != null)
                  Text(
                    'LAST: ${_lastWeight!.toStringAsFixed(1)} KG${_lastDate != null ? ' \u00B7 ${_formatDate(_lastDate!).toUpperCase()}' : ''}',
                    style: AppTypography.monoXs.copyWith(
                      color: AppColors.textMute,
                      letterSpacing: 1.5,
                    ),
                  ),
                const SizedBox(height: 20),

                // Weight input row: [-] [weight] [+]
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _RoundButton(
                      icon: Icons.remove,
                      onTap: () => _increment(-0.1),
                    ),
                    const SizedBox(width: 16),

                    SizedBox(
                      width: 160,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          IntrinsicWidth(
                            child: WardNumberInput(
                              controller: _controller,
                              autofocus: true,
                              maxIntDigits: 3,
                              maxDecimals: 1,
                              last: true,
                              semanticsLabel: 'Weight in kilograms',
                              style: AppTypography.display.copyWith(
                                color: AppColors.accent,
                                height: 1,
                              ),
                              textAlign: TextAlign.center,
                              decoration: InputDecoration(
                                isDense: true,
                                contentPadding: EdgeInsets.zero,
                                hintText: '\u2014',
                                hintStyle: AppTypography.display.copyWith(
                                  color: AppColors.textGhost,
                                  height: 1,
                                ),
                              ).bare,
                              // Rebuild for SAVE's state and the KG warning.
                              onChanged: (_) => setState(() {}),
                            ),
                          ),
                          const SizedBox(width: 6),
                          // Turns the warn colour while the typed weight is outside
                          // 20..300 kg: the reason SAVE is disabled, with no added
                          // line (the sheet's height never changes).
                          Text(
                            'KG',
                            key: const Key('weight_sheet_unit'),
                            style: AppTypography.mono.copyWith(
                              color: _controller.text.isNotEmpty && !_canSave
                                  ? AppColors.warn
                                  : AppColors.textMute,
                              letterSpacing: 2,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),

                    _RoundButton(
                      icon: Icons.add,
                      onTap: () => _increment(0.1),
                    ),
                  ],
                ),
                const SizedBox(height: 24),

                // Weekly photo check-in (weight photo timeline, slice 1). The row
                // watches its own provider: this build stays free of `ref`.
                if (_showPhotoCheckIn) ...[
                  WeightPhotoCheckInRow(currentWeight: _photoWeight),
                  const SizedBox(height: 16),
                ],

                // Save button — sharp 2-px accent
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _canSave && !_saving ? _save : null,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.accent,
                      foregroundColor: Colors.black,
                      disabledBackgroundColor: AppColors.line2,
                      disabledForegroundColor: AppColors.textMute,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadius.sharp),
                      ),
                      elevation: 0,
                    ),
                    child: Text(
                      'SAVE',
                      style: AppTypography.mono.copyWith(
                        color: _canSave ? Colors.black : AppColors.textMute,
                        letterSpacing: 2,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
                // L2b Landing B (E2): offered only when the prompt provider is not
                // `none` at the moment the sheet opened (latched in initState). A
                // typed but unsaved weight is discarded by the pop (no weight log is
                // written); accepted and tested.
                if (_showMeasurementsLink)
                  TextButton(
                    onPressed: () {
                      // Synchronous, from this sheet's own context: `Navigator.of`
                      // resolves while the popped route's exit animation runs.
                      Navigator.pop(context);
                      BodyMeasurementsSheet.show(context);
                    },
                    style: TextButton.styleFrom(
                      minimumSize: const Size.fromHeight(44),
                      foregroundColor: AppColors.accent,
                    ),
                    child: Text(
                      MeasurementCopy.weightSheetLink,
                      style: AppTypography.bodyS.copyWith(
                        color: AppColors.accent,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
              ],
            )),
          ),
        ],
      ),
    );
  }

  /// With the measurements link or the photo check-in row the body is wrapped
  /// in a scroll view: the sheet is a bare Column with an autofocused field,
  /// and an extra row would otherwise overflow small or large-text screens.
  /// With neither (the link's flag OFF or its prompt `none`, AND the photo
  /// check-in kill switch set) the tree is the bare Column.
  Widget _scrollIfLinked(Widget column) =>
      (_showMeasurementsLink || _showPhotoCheckIn)
          ? SingleChildScrollView(child: column)
          : column;

  String _formatDate(String dateStr) {
    final parts = dateStr.split('-');
    if (parts.length != 3) return dateStr;
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final month = int.tryParse(parts[1]) ?? 1;
    final day = int.tryParse(parts[2]) ?? 1;
    return '${months[month - 1]} $day';
  }
}

class _RoundButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _RoundButton({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: AppColors.bgRaise,
          borderRadius: BorderRadius.circular(AppRadius.sharp),
          border: Border.all(color: AppColors.line2),
        ),
        alignment: Alignment.center,
        child: Icon(icon, size: 20, color: AppColors.textPrimary),
      ),
    );
  }
}
