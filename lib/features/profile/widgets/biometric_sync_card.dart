import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:icanbefitter/core/copy/captains_log_copy.dart';
import 'package:icanbefitter/core/services/health_sync_service.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/clock_text.dart';
import 'package:icanbefitter/core/utils/number_input.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart'
    show HealthToggle;
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';
import 'package:icanbefitter/shared/widgets/sheet_top_bar.dart';

/// What the card says under its first line.
enum _Face { usual, asksOff, refused, missing }

/// The health sync of this phone: what is read and why, what came, and the one
/// button for it (OI-776, drawing agreed with the founder on 2026-12-27). SYNCED
/// is the way out: a tap asks once, so a stray one does not stop the steps.
///
/// FREE for all users. Display-only for now — adaptive workouts = Phase 2.
class BiometricSyncCard extends StatefulWidget {
  final int? stepsToday;
  final double? sleepHours;
  final double? phoneWeightKg;

  /// The day of [phoneWeightKg] when that is not today.
  final String? phoneWeightOn;
  final DateTime? readAt;
  final bool isSyncEnabled;

  /// The account had the sync on before this install (`healthSyncLapsed`).
  final bool lapsed;

  final Future<HealthToggle> Function(bool on) onToggleSync;
  final void Function(double hours, String quality)? onLogSleep;

  const BiometricSyncCard({
    super.key,
    this.stepsToday,
    this.sleepHours,
    this.phoneWeightKg,
    this.phoneWeightOn,
    this.readAt,
    required this.isSyncEnabled,
    this.lapsed = false,
    required this.onToggleSync,
    this.onLogSleep,
  });

  @override
  State<BiometricSyncCard> createState() => _BiometricSyncCardState();
}

class _BiometricSyncCardState extends State<BiometricSyncCard> {
  _Face _face = _Face.usual;
  bool _busy = false;

  /// Over once it is on: a new off is the user's own.
  late bool _lapsed = widget.lapsed;

  Future<void> _toggle(bool on) async {
    if (_busy) return;
    setState(() => _busy = true);
    HealthToggle? result;
    try {
      result = await widget.onToggleSync(on);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          if (result == HealthToggle.on) _lapsed = false;
          _face = switch (result) {
            HealthToggle.refused => _Face.refused,
            HealthToggle.missing => _Face.missing,
            _ => _Face.usual,
          };
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.isSyncEnabled && !kIsWeb;
    return WardCard(
      variant: WardCardVariant.inset,
      margin: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WardTwoEnds(
            start: Text(
              'HEALTH CONNECT',
              style: AppTypography.mono.copyWith(
                color: AppColors.textMute,
                letterSpacing: 2,
              ),
            ),
            end: on && _face == _Face.usual
                ? WardButton(
                    label: 'Synced',
                    variant: WardButtonVariant.outline,
                    size: WardButtonSize.small,
                    fullWidth: false,
                    onPressed: () => setState(() => _face = _Face.asksOff),
                  )
                : const SizedBox.shrink(),
          ),
          const SizedBox(height: 6),
          ...switch (_face) {
            _ when kIsWeb => _web(),
            _Face.asksOff when on => _asksOff(),
            _Face.refused when !on => _refused(),
            _Face.missing when !on => _missing(),
            _ => on ? _connected() : _notConnected(),
          },
        ],
      ),
    );
  }

  List<Widget> _web() => [
        _title('Steps and sleep come from the phone app'),
        _line('A browser cannot read them. What your phone sends shows here too.'),
      ];

  List<Widget> _notConnected() => [
        _title(_lapsed
            ? 'Get your steps back'
            : 'Let your phone fill in the log'),
        if (_lapsed) ...[
          _line('You had this on before. Your phone needs your yes again.'),
          const SizedBox(height: 8),
        ],
        _row('Steps', "your day's count on Home"),
        _row('Sleep', 'answers the sleep question before a workout'),
        _row('Weight', 'weigh-ins from your other apps'),
        const SizedBox(height: 14),
        _button(_lapsed ? 'Connect again' : 'Connect', () => _toggle(true)),
        const SizedBox(height: 10),
        _small('AVYA only reads. You can stop it at any time.'),
      ];

  List<Widget> _connected() {
    final at = widget.readAt?.toLocal();
    final kg = widget.phoneWeightKg;
    return [
      _title(at == null
          ? 'Connected'
          : 'Read today at ${clockWords(clockOfMinute(at.hour * 60 + at.minute))}'),
      _row('Steps', 'today', value: _count(widget.stepsToday)),
      _row(
        'Sleep',
        widget.sleepHours == null ? 'tap to add last night' : 'last night',
        value: widget.sleepHours == null
            ? '--'
            : '${widget.sleepHours!.toStringAsFixed(1)} h',
        onTap: () => _showSleepSheet(context),
      ),
      _row(
          'Weight',
          kg == null
              ? 'none from another app'
              : widget.phoneWeightOn == null
                  ? 'from another app'
                  : 'from another app, ${CaptainsLogCopy.dayMonth(widget.phoneWeightOn!)}',
          value: kg == null ? '--' : '${kg.toStringAsFixed(1)} kg'),
    ];
  }

  List<Widget> _asksOff() => [
        _title('Stop reading steps, sleep and weight?'),
        _line('What is saved stays.'),
        const SizedBox(height: 14),
        _button('Keep it on', () => setState(() => _face = _Face.usual)),
        const SizedBox(height: 8),
        _button('Turn off', () => _toggle(false), quiet: true),
      ];

  List<Widget> _refused() => [
        _title('Your phone did not allow it'),
        _line('Try again and tap Allow. If no window opens: go to the phone\'s '
            'settings, search for Health Connect, open App permissions, then '
            'AVYA Fit, and allow steps, sleep and weight.'),
        const SizedBox(height: 14),
        _button('Try again', () => _toggle(true)),
      ];

  List<Widget> _missing() => [
        _title('This phone needs Health Connect'),
        _line('It is a free app by Google that keeps steps, sleep and weight '
            'on your phone. Install or update it, then come back.'),
        const SizedBox(height: 14),
        _button('Get Health Connect',
            () => unawaited(HealthSyncService.instance.install())),
        const SizedBox(height: 8),
        _button('Try again', () => _toggle(true), quiet: true),
      ];

  Widget _title(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text, style: AppTypography.titleM),
      );

  Widget _line(String text) => Text(text,
      style: AppTypography.bodyM.copyWith(color: AppColors.textDim));

  Widget _small(String text) => Text(text,
      style: AppTypography.bodySm.copyWith(color: AppColors.textMute));

  Widget _button(String label, VoidCallback onPressed, {bool quiet = false}) =>
      WardButton(
        label: label,
        variant:
            quiet ? WardButtonVariant.outline : WardButtonVariant.primary,
        onPressed: _busy ? null : onPressed,
      );

  Widget _row(String name, String words, {String? value, VoidCallback? onTap}) {
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: WardTwoEnds(
        start: Text.rich(TextSpan(
          text: '$name  ',
          style: AppTypography.titleS,
          children: [
            TextSpan(
              text: words,
              style: AppTypography.bodyM.copyWith(
                color: onTap == null ? AppColors.textDim : AppColors.accent,
              ),
            ),
          ],
        )),
        end: value == null
            ? const SizedBox.shrink()
            : Text(value, style: AppTypography.titleM),
      ),
    );
    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.line2)),
      ),
      child: onTap == null
          ? row
          : InkWell(onTap: onTap, child: row),
    );
  }

  static String _count(int? n) =>
      n == null ? '--' : CaptainsLogCopy.grouped(n);

  void _showSleepSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.card)),
      ),
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => ManualSleepSheet(
        initialHours: widget.sleepHours,
        onSave: widget.onLogSleep,
      ),
    );
  }
}

/// The hours a sleep text states, or null when Save must stay disabled: no
/// number, or outside 0 < h <= 24 (number-field 3b, diagnose 8b2e6d; a comma
/// reads as a dot).
double? manualSleepHoursOf(String text) {
  final h = parseNumberInput(text);
  if (h == null || h <= 0 || h > 24) return null;
  return h;
}

/// Bottom sheet for manual sleep entry. Public for its tests only.
@visibleForTesting
class ManualSleepSheet extends StatefulWidget {
  final double? initialHours;
  final void Function(double hours, String quality)? onSave;

  const ManualSleepSheet({super.key, this.initialHours, this.onSave});

  @override
  State<ManualSleepSheet> createState() => _ManualSleepSheetState();
}

class _ManualSleepSheetState extends State<ManualSleepSheet> {
  late TextEditingController _hoursController;
  String _quality = 'Good';
  static const _qualities = ['Poor', 'Fair', 'Good', 'Excellent'];

  @override
  void initState() {
    super.initState();
    _hoursController = TextEditingController(
      text: widget.initialHours?.toStringAsFixed(1) ?? '',
    );
  }

  @override
  void dispose() {
    _hoursController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hours = manualSleepHoursOf(_hoursController.text);
    // The range line warns only for a typed value that is not a valid number
    // of hours; an empty field disables Save without a warning.
    final warn = hours == null && _hoursController.text.trim().isNotEmpty;
    return Padding(
      padding:
          EdgeInsets.fromLTRB(18, 0, 18, MediaQuery.of(context).viewInsets.bottom + 24),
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
                  'LOG SLEEP',
                  style: AppTypography.mono.copyWith(
                    color: AppColors.textMute,
                    letterSpacing: 2,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Log Sleep',
                  style: AppTypography.h2,
                ),
                const SizedBox(height: 14),

                // Duration
                Text(
                  'Duration (hours)',
                  style: AppTypography.bodySm.copyWith(
                    color: AppColors.textDim,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                // number-field 3b: the shared field (2 whole digits, 1 decimal; a
                // comma reads as a dot). The range line is a helper (the hint shows
                // only while the field is empty, so it cannot carry the warning).
                WardNumberInput(
                  fieldKey: const ValueKey('manual_sleep_hours'),
                  controller: _hoursController,
                  maxIntDigits: 2,
                  maxDecimals: 1,
                  last: true,
                  onChanged: (_) => setState(() {}),
                  style: AppTypography.body
                      .copyWith(fontSize: 16, color: AppColors.textPrimary),
                  decoration: InputDecoration(
                    hintText: 'e.g. 7.5',
                    hintStyle: AppTypography.body.copyWith(color: AppColors.textDim),
                    helperText: '0 to 24 hours',
                    helperStyle: AppTypography.bodySm.copyWith(
                        color: warn ? AppColors.warn : AppColors.textDim),
                    filled: true,
                    fillColor: AppColors.bgRaise,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppRadius.card),
                      borderSide: const BorderSide(color: AppColors.line2),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppRadius.card),
                      borderSide: const BorderSide(color: AppColors.line2),
                    ),
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  ),
                ),
                const SizedBox(height: 14),

                // Quality
                Text(
                  'Quality',
                  style: AppTypography.bodySm.copyWith(
                    color: AppColors.textDim,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: _qualities.map((q) {
                    final isActive = _quality == q;
                    return Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(right: q != _qualities.last ? 6 : 0),
                        child: GestureDetector(
                          onTap: () => setState(() => _quality = q),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            decoration: BoxDecoration(
                              color: isActive ? AppColors.info : AppColors.bgRaise,
                              borderRadius: BorderRadius.circular(AppRadius.pill),
                              border: Border.all(
                                color: isActive ? AppColors.info : AppColors.line2,
                              ),
                            ),
                            child: Center(
                              child: Text(
                                q,
                                style: AppTypography.bodySm.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: isActive
                                      ? AppColors.bgDeep
                                      : AppColors.textDim,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 18),

                // Save button — sharp 2-px gold slab
                // Disabled (not a silent no-op) while the hours are missing or out
                // of range.
                WardButton(
                  key: const ValueKey('manual_sleep_save'),
                  label: 'Save',
                  onPressed: hours == null
                      ? null
                      : () {
                          widget.onSave?.call(hours, _quality.toLowerCase());
                          Navigator.of(context).pop();
                        },
                ),
              ],
            ),
            ),
          ),
        ],
      ),
    );
  }
}
