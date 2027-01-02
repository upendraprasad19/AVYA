import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart'
    show authUserIdTokenProvider;
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';
import 'package:icanbefitter/shared/widgets/sheet_top_bar.dart';

import '../services/meal_slot_inference.dart';

/// Moves ONE food of a combined entry (programme step 5b, OI-558 item 6).
/// The screen supplies the writer calls (the sheet never touches a singleton).
typedef MoveMealItemFn =
    Future<WriteResult> Function({
      required int itemIndex,
      required String newMealType,
      required String expectedName,
      required double expectedQuantityG,
      required double expectedKcal,
    });

/// Moves the WHOLE entry (the `moveMealLog` path, no macro changes).
typedef MoveMealFn =
    Future<WriteResult> Function({required String newMealType});

/// Result codes that mean "the row is not what the sheet showed": the sheet
/// closes with a message instead of retrying.
const Set<String> kMoveMealStaleCodes = {
  'not_found',
  'item_changed',
  'bad_index',
  'move_in_progress',
  'owner_changed',
};

/// True when the signed-in Hive owner is no longer the one the sheet opened
/// for (L15). A null owner at open counts as changed: with no owner there is
/// no box to move rows in. Pure, so the screen's closures and a test share it.
bool moveMealOwnerChanged(String? atOpen, String? current) =>
    atOpen == null || current != atOpen;

/// Opens the move sheet for [meal] (a nutrition row map). [perFoodEnabled]
/// is `MoveMealFlags.perFoodEnabled` (read by the caller: a widget never reads
/// Hive).
Future<void> showMoveMealSheet(
  BuildContext context,
  Map<String, dynamic> meal, {
  required MoveMealItemFn moveItem,
  required MoveMealFn moveWhole,
  required bool perFoodEnabled,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    // A drag-dismiss would bypass the in-flight guard below (PopScope blocks a
    // back press and a barrier tap, not a drag).
    enableDrag: false,
    backgroundColor: Colors.transparent,
    useSafeArea: true,
    builder: (_) => MoveMealSheet(
      meal: meal,
      moveItem: moveItem,
      moveWhole: moveWhole,
      perFoodEnabled: perFoodEnabled,
    ),
  );
}

class MoveMealSheet extends ConsumerStatefulWidget {
  const MoveMealSheet({
    super.key,
    required this.meal,
    required this.moveItem,
    required this.moveWhole,
    required this.perFoodEnabled,
  });

  final Map<String, dynamic> meal;
  final MoveMealItemFn moveItem;
  final MoveMealFn moveWhole;
  final bool perFoodEnabled;

  @override
  ConsumerState<MoveMealSheet> createState() => _MoveMealSheetState();
}

class _MoveMealSheetState extends ConsumerState<MoveMealSheet> {
  /// -1 = all foods together, else the index of the one food to move.
  int _scope = -1;
  String? _slot;
  bool _busy = false;
  String? _error;

  List<Map<String, dynamic>> get _items => [
    for (final e in (widget.meal['items'] as List? ?? const []))
      if (e is Map) Map<String, dynamic>.from(e),
  ];

  bool get _showScope => widget.perFoodEnabled && _items.length > 1;

  String get _currentSlot => (widget.meal['meal_type'] as String?) ?? '';

  static double _num(dynamic v) => v is num ? v.toDouble() : 0.0;

  static double _kcalOf(Map<String, dynamic> it) {
    final cal = _num(it['calories']);
    if (cal > 0) return cal;
    return 4 * _num(it['protein']) +
        4 * _num(it['carbs']) +
        9 * _num(it['fat']);
  }

  bool _closing = false;
  bool _closeQueued = false;

  /// Pops the sheet ONCE and only while it is the current route: a route that
  /// is already animating out is not current, so a second close (a late write
  /// result after an account change, two token flips) can never pop the page
  /// underneath.
  void _close() {
    if (_closing || !mounted) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return;
    _closing = true;
    Navigator.of(context).pop();
  }

  Future<void> _move() async {
    final slot = _slot;
    if (slot == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    // Taken before the await: the sheet's context is gone after the pop.
    final messenger = ScaffoldMessenger.of(context);
    WriteResult result;
    try {
      if (_showScope && _scope >= 0) {
        final it = _items[_scope];
        result = await widget.moveItem(
          itemIndex: _scope,
          newMealType: slot,
          expectedName: (it['name'] as String?) ?? '',
          expectedQuantityG: _num(it['quantity_g']),
          expectedKcal: _kcalOf(it),
        );
      } else {
        result = await widget.moveWhole(newMealType: slot);
      }
    } catch (e, st) {
      // A throw (a malformed row in the whole-entry path, a closure that
      // failed) must not leave the latch set: MOVE would stay dead with no
      // message.
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'move_meal_sheet_move'));
      result = WriteResult.fail('move_threw');
    }
    if (!mounted) return;
    if (result.success) {
      _close();
      messenger.showSnackBar(
        wardMessage(
          'Moved to ${mealSlotLabel(slot)}',
          tone: WardMessageTone.ok,
          duration: const Duration(seconds: 3),
        ),
      );
      return;
    }
    if (kMoveMealStaleCodes.contains(result.code)) {
      _close();
      messenger.showSnackBar(
        wardMessage('That meal changed. Open it again.', tone: WardMessageTone.bad),
      );
      return;
    }
    setState(() {
      _busy = false;
      _error = 'Could not move. Try again.';
    });
  }

  @override
  Widget build(BuildContext context) {
    // L15: a sheet left open across an account change closes itself.
    final owner = ref.watch(authUserIdTokenProvider);
    final openedFor = _openedFor ??= owner;
    if (owner != openedFor && !_closeQueued) {
      _closeQueued = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _close());
    }

    final items = _items;
    return PopScope(
      // A write is in flight: a back press or barrier tap must not drop its
      // result (the success / "changed" message needs a live sheet).
      canPop: !_busy,
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadius.card),
          ),
        ),
        padding: EdgeInsets.fromLTRB(
          20,
          16,
          20,
          20 + MediaQuery.of(context).viewPadding.bottom,
        ),
        child: SheetFrame(
          busy: _busy,
          handle: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'MOVE',
                style: AppTypography.mono.copyWith(
                  fontSize: 11,
                  color: AppColors.accent,
                  letterSpacing: 2.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (_showScope) ...[
                const SizedBox(height: 14),
                Text(
                  'WHAT TO MOVE',
                  style: AppTypography.monoXs.copyWith(
                    color: AppColors.textMute,
                    letterSpacing: 2,
                  ),
                ),
                const SizedBox(height: 6),
                _scopeRow(
                  key: const ValueKey('move_scope_all'),
                  label: 'All ${items.length} foods together',
                  selected: _scope == -1,
                  onTap: () => setState(() => _scope = -1),
                ),
                for (var i = 0; i < items.length; i++)
                  _scopeRow(
                    key: ValueKey('move_scope_$i'),
                    label:
                        '${items[i]['name'] ?? 'Food'} · ${_kcalOf(items[i]).round()} kcal',
                    selected: _scope == i,
                    onTap: () => setState(() => _scope = i),
                  ),
              ],
              const SizedBox(height: 14),
              Text(
                'MOVE TO',
                style: AppTypography.monoXs.copyWith(
                  color: AppColors.textMute,
                  letterSpacing: 2,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [for (final s in mealSlotKeys) _slotChip(s)],
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  key: const ValueKey('move_error'),
                  style: AppTypography.bodySm.copyWith(color: AppColors.bad),
                ),
              ],
              const SizedBox(height: 16),
              WardButton(
                key: const ValueKey('move_confirm'),
                label: 'MOVE',
                onPressed: (_slot == null || _busy) ? null : _move,
              ),
            ],
          ),
        ),
      ),
    );
  }

  String? _openedFor;

  Widget _scopeRow({
    required Key key,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: key,
      onTap: _busy ? null : onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Icon(
              selected ? Icons.radio_button_checked : Icons.radio_button_off,
              size: 18,
              color: selected ? AppColors.accent : AppColors.textMute,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.body.copyWith(
                  fontSize: 13,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _slotChip(String s) {
    // The chip equal to the row's EXACT meal_type is disabled (a legacy
    // singular `snack` row keeps `snacks` enabled so it can be re-tagged).
    final disabled = s == _currentSlot;
    final selected = _slot == s;
    return Opacity(
      opacity: disabled ? 0.4 : 1,
      child: GestureDetector(
        key: ValueKey('move_slot_$s'),
        behavior: HitTestBehavior.opaque,
        onTap: (disabled || _busy) ? null : () => setState(() => _slot = s),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: selected ? AppColors.accentSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadius.sharp),
            border: Border.all(
              color: selected ? AppColors.accent : AppColors.line2,
            ),
          ),
          child: Text(
            '${mealSlotEmoji(s)}  ${mealSlotLabel(s)}',
            style: AppTypography.mono.copyWith(
              fontSize: 11,
              letterSpacing: 1.5,
              color: selected ? AppColors.accent : AppColors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}
