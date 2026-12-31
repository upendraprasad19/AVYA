import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/copy/web_update_copy.dart';
import 'package:icanbefitter/core/router/open_on_tabs.dart';
import 'package:icanbefitter/core/router/push_tap.dart';
import 'package:icanbefitter/core/router/unsaved_work.dart';
import 'package:icanbefitter/core/services/cross_tab_sign_out.dart';
import 'package:icanbefitter/core/services/subscription_service.dart';
import 'package:icanbefitter/core/services/web_update.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/ai_coach/providers/ai_coach_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';

/// One line above the bottom tabs when a newer web version is live
/// (docs/plans/web-update-bar.md). It never reloads by itself, stands back while
/// something is under way, and asks before a refresh that would lose something.
class WebUpdateBar extends ConsumerStatefulWidget {
  const WebUpdateBar({super.key, this.update, this.reload = reloadCurrentPage});

  /// Tests pass their own.
  final WebUpdate? update;
  final VoidCallback reload;

  @override
  ConsumerState<WebUpdateBar> createState() => _WebUpdateBarState();
}

class _WebUpdateBarState extends ConsumerState<WebUpdateBar> {
  late final WebUpdate _update = widget.update ?? WebUpdate.instance;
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

  /// Nothing is open or under way that a reload would cut off.
  bool _mayShow() =>
      _update.showable &&
      !anyOpenOnTabs() &&
      PushTap.typing == 0 &&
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

  Future<void> _refresh() async {
    if (!_mayShow()) return _look();
    if (_wouldLose()) {
      final go = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text(WebUpdateCopy.askTitle),
          content: const Text(WebUpdateCopy.askBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(false),
              child: const Text(WebUpdateCopy.notNow),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(true),
              child: const Text(WebUpdateCopy.refresh),
            ),
          ],
        ),
      );
      if (go != true || !mounted) return;
      if (!_mayShow()) return _look();
    }
    widget.reload();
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
            const Icon(Icons.refresh, size: 18, color: AppColors.accent),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                WebUpdateCopy.ready,
                style: AppTypography.bodyM.copyWith(color: AppColors.textDim),
              ),
            ),
            TextButton(
              onPressed: _refresh,
              style: TextButton.styleFrom(
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                foregroundColor: AppColors.accent,
              ),
              child: Text(
                WebUpdateCopy.refresh,
                style: AppTypography.bodyM.copyWith(
                  color: AppColors.accent,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            IconButton(
              onPressed: _update.dismiss,
              tooltip: WebUpdateCopy.close,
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
