import 'dart:async';

import 'package:icanbefitter/core/copy/target_impact_copy.dart';
import 'package:icanbefitter/core/utils/weight_entries.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/copy/measurement_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/weight_photo_flags.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import '../providers/home_provider.dart';
import '../../profile/providers/measurement_flag_provider.dart';
import '../../profile/providers/measurement_prompt_provider.dart';
import '../../profile/providers/profile_provider.dart';
import '../../profile/repositories/progress_photo_repository.dart';
import '../../profile/services/measurement_prompt_rules.dart';
import '../../profile/widgets/body_measurements_sheet.dart';
import 'weight_photo_check_in_row.dart';

/// Bottom sheet for quickly logging today's weight from the home screen.
class WeightLogSheet extends ConsumerStatefulWidget {
  const WeightLogSheet({super.key});

  @override
  ConsumerState<WeightLogSheet> createState() => _WeightLogSheetState();
}

class _WeightLogSheetState extends ConsumerState<WeightLogSheet> {
  late TextEditingController _controller;
  double _weight = 70.0;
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

  /// The text the weight field opened with. A field still showing it holds a
  /// PREFILL (the last weigh-in, or the 70.0 placeholder), not a weight the
  /// user typed: see [_photoWeight].
  String _seedText = '';

  @override
  void initState() {
    super.initState();
    _loadLastWeightData();
    _controller = TextEditingController(text: _weight.toStringAsFixed(1));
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
  /// prefill) or it is a weigh-in logged today; otherwise null. Never the
  /// 70.0 placeholder and never an earlier day's weigh-in carried forward: the
  /// weight graph will plot this number at the photo's date.
  double? _photoWeight() {
    final parsed = double.tryParse(_controller.text);
    if (parsed == null || parsed < 20 || parsed > 300) return null;
    final typedNow = _controller.text != _seedText;
    final loggedToday = _lastDate != null && _lastDate == istTodayStr();
    return (typedNow || loggedToday) ? parsed : null;
  }

  /// Read last weight from Hive — sets _weight, _lastWeight, _lastDate
  /// but does NOT touch _controller (not yet initialized).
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
      _weight = latestWeight;
      _lastWeight = latestWeight;
      _lastDate = latestDate.isNotEmpty ? latestDate : null;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _increment(double delta) {
    setState(() {
      _weight = ((_weight + delta) * 10).roundToDouble() / 10;
      if (_weight < 20) _weight = 20;
      if (_weight > 300) _weight = 300;
      _controller.text = _weight.toStringAsFixed(1);
    });
  }

  Future<void> _save() async {
    final parsed = double.tryParse(_controller.text);
    if (parsed != null && parsed >= 20 && parsed <= 300) {
      _weight = parsed;
    }

    // Bug w7r4c3 (APK Test #16.2) — await the HealthWriteService put
    // before invalidating, otherwise the provider rebuilds reading
    // stale Hive and the entries-count footer stays at the prior value
    // while the chart picks up the new dot on a later rebuild.
    final result =
        await ref.read(weightLogNotifierProvider.notifier).logWeight(_weight);
    if (!mounted) return;
    ref.invalidate(weightHistoryProvider);
    ref.invalidate(todayWeightLoggedProvider);
    ref.invalidate(userProfileProvider);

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
        12,
        AppSpacing.gutter,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: _scrollIfLinked(Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag handle
          Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.line2,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 16),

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
                      child: TextField(
                        controller: _controller,
                        autofocus: true,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(
                              RegExp(r'^\d{0,3}\.?\d{0,1}')),
                        ],
                        style: AppTypography.display.copyWith(
                          color: AppColors.accent,
                          height: 1,
                        ),
                        textAlign: TextAlign.center,
                        decoration: const InputDecoration(
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding: EdgeInsets.zero,
                        ),
                        onChanged: (val) {
                          final parsed = double.tryParse(val);
                          if (parsed != null) {
                            _weight = parsed;
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'KG',
                      style: AppTypography.mono.copyWith(
                        color: AppColors.textMute,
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
              onPressed: _save,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.sharp),
                ),
                elevation: 0,
              ),
              child: Text(
                'SAVE',
                style: AppTypography.mono.copyWith(
                  color: Colors.black,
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
