import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/copy/update_bar_copy.dart';
import 'package:icanbefitter/core/router/open_on_tabs.dart';
import 'package:icanbefitter/core/router/unsaved_work.dart';
import 'package:icanbefitter/core/services/subscription_service.dart';
import 'package:icanbefitter/core/services/play_update.dart';
import 'package:icanbefitter/core/services/update_source.dart';
import 'package:icanbefitter/core/services/web_update.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/ai_coach/providers/ai_coach_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

/// One line above the bottom tabs when a newer version is there
/// (docs/plans/web-update-bar.md). It does nothing by itself, stands back while
/// something is under way, and asks before a restart that would lose something.
class UpdateBar extends ConsumerStatefulWidget {
  const UpdateBar({super.key, this.update});

  /// Tests pass their own.
  final UpdateSource? update;

  @override
  ConsumerState<UpdateBar> createState() => _UpdateBarState();
}

class _UpdateBarState extends ConsumerState<UpdateBar> {
  late final UpdateSource _update = widget.update ?? (kIsWeb ? WebUpdate.instance : PlayUpdate.instance);
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _update.addListener(_look);
    TabActivity.instance.addListener(_lookAndCheck);
    _lifecycle = AppLifecycleListener(onResume: _lookAndCheck);
    unawaited(_update.check());
  }

  @override
  void dispose() {
    _update.removeListener(_look);
    TabActivity.instance.removeListener(_lookAndCheck);
    _lifecycle.dispose();
    super.dispose();
  }

  void _look() {
    if (mounted) setState(() {});
  }

  void _lookAndCheck() {
    _look();
    unawaited(_update.check());
  }

  /// Nothing is open or under way that the app's end would cut off.
  bool _mayShow() =>
      _update.showable &&
      !anyOpenOnTabs() &&
      !ref.read(sendMessageProvider) &&
      !ref.read(aiAnalysingProvider) &&
      !ref.read(scanMealProvider).isScanning &&
      !ref.read(cartAuditorProvider).isAnalysing &&
      // The page itself is the backup of a payment whose webhook is late.
      !SubscriptionService.instance.isPaymentInFlight;

  bool _wouldLose() =>
      ref.read(aiBreakdownProvider) != null ||
      ref.read(scanMealProvider).result != null ||
      ref.read(cartAuditorProvider).result != null ||
      ref.read(workoutDraftProvider) != null ||
      anyUnsavedWork() ||
      _anyTypedText();

  /// In any tab, shown or not; read-only counts (a field is while the mic is on).
  static bool _anyTypedText() {
    var found = false;
    void visit(Element element) {
      if (found) return;
      final widget = element.widget;
      if (widget is EditableText && widget.controller.text.trim().isNotEmpty) {
        found = true;
        return;
      }
      element.visitChildren(visit);
    }

    WidgetsBinding.instance.rootElement?.visitChildren(visit);
    return found;
  }

  Future<void> _act() async {
    if (!_mayShow()) return _look();
    final words = _update.words;
    if (_update.restarts && _wouldLose()) {
      final go = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(words.askTitle),
          content: Text(words.askBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(false),
              child: const Text(UpdateBarCopy.notNow),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(true),
              child: Text(words.action),
            ),
          ],
        ),
      );
      if (go != true || !mounted) return;
      if (!_mayShow()) return _look();
    }
    final line = await _update.act();
    if (line == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(wardMessage(line));
  }

  @override
  Widget build(BuildContext context) {
    // First: without news nothing below is woken up.
    if (!_update.showable) return const SizedBox.shrink();
    ref
      ..watch(sendMessageProvider)
      ..watch(aiAnalysingProvider)
      ..watch(scanMealProvider)
      ..watch(cartAuditorProvider)
      // A payment changes it; the payment record itself tells nobody.
      ..watch(subscriptionInfoProvider);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    if (keyboard || !_mayShow()) return const SizedBox.shrink();
    final words = _update.words;
    return Material(
      color: AppColors.card,
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.only(left: 16),
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: Row(
          children: [
            Icon(words.icon, size: 18, color: AppColors.accent),
            const SizedBox(width: 10),
            Expanded(
              // A screen reader says it when it appears.
              child: Semantics(
                liveRegion: true,
                child: Text(
                  words.ready,
                  style: AppTypography.bodyM.copyWith(color: AppColors.textDim),
                ),
              ),
            ),
            TextButton(
              onPressed: _update.busy ? null : _act,
              style: TextButton.styleFrom(
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                foregroundColor: AppColors.accent,
              ),
              child: Text(
                words.action,
                style: AppTypography.bodyM.copyWith(
                  color: _update.busy ? AppColors.textDim : AppColors.accent,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            IconButton(
              onPressed: _update.dismiss,
              tooltip: UpdateBarCopy.close,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              icon: const Icon(Icons.close, size: 18),
              color: AppColors.textDim,
            ),
          ],
        ),
      ),
    );
  }
}
