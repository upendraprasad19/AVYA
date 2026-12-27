// OI-776: brings the step sync of an account back when this phone has it off: by
// itself where the phone still allows it, else with the health sheet, once.
// Draws nothing.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show restoreCompletedTickProvider, todayStepsProvider;
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/services/health_sync_lapsed.dart';
import 'package:icanbefitter/features/profile/widgets/health_sync_sheet.dart';

/// `migrationBox`, which a sign-out leaves alone: the account this phone was
/// already asked for.
const String kHealthReconnectAskedKey = 'health_reconnect_asked';

/// Its triggers: Home comes to the front, the restore that brings the account's
/// step rows, and a return to the app. After a dialog of the whole app it waits
/// for the next of them.
class HealthReconnectSlot extends ConsumerStatefulWidget {
  const HealthReconnectSlot({super.key, this.native = !kIsWeb});

  /// False in a browser, which has nothing to connect.
  final bool native;

  @override
  ConsumerState<HealthReconnectSlot> createState() =>
      _HealthReconnectSlotState();
}

class _HealthReconnectSlotState extends ConsumerState<HealthReconnectSlot> {
  late final AppLifecycleListener _lifecycle;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _onResume);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Whatever lay over Home went away, or its tab came to the front.
    if (_onTop) _checkAfterFrame();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _onResume() {
    if (!mounted) return;
    readHealthAgain(ProviderScope.containerOf(context, listen: false));
    _checkAfterFrame();
  }

  void _checkAfterFrame() => WidgetsBinding.instance
      .addPostFrameCallback((_) => unawaited(_check()));

  /// Home's tab is in front and no page, sheet or window lies over it, in its
  /// own navigator or in the app's.
  bool get _onTop {
    if (!TickerMode.valuesOf(context).enabled) return false;
    BuildContext? at = context;
    while (at != null) {
      final route = ModalRoute.of(at);
      if (route?.isCurrent == false) return false;
      at = route?.navigator?.context;
    }
    return true;
  }

  Future<void> _check() async {
    if (_checking || !mounted || !widget.native) return;
    final owner = ref.read(authUserIdTokenProvider);
    final hive = HiveService.instance;
    bool wanted() =>
        mounted &&
        _onTop &&
        owner != '<anon>' &&
        ref.read(authUserIdTokenProvider) == owner &&
        healthSyncLapsed(
          stored: hive.configBox.get('health_sync_enabled'),
          turnedOff:
              hive.migrationBox.get(BiometricNotifier.kTurnedOffByKey) == owner,
          healthRows: hive.healthBox.values,
          todayKey: istTodayStr(),
        );
    if (!wanted()) return;
    final container = ProviderScope.containerOf(context, listen: false);
    _checking = true;
    try {
      if (await ref.read(biometricProvider.notifier).resumeSync(
          stillOwner: () => container.read(authUserIdTokenProvider) == owner)) {
        container.invalidate(todayStepsProvider);
        return;
      }
    } finally {
      _checking = false;
    }
    if (!wanted() || hive.migrationBox.get(kHealthReconnectAskedKey) == owner) {
      return;
    }
    // Before the sheet: it comes once, whatever becomes of it.
    unawaited(hive.migrationBox.put(kHealthReconnectAskedKey, owner));
    if (mounted) showHealthSyncSheet(context, lapsed: true);
  }

  @override
  Widget build(BuildContext context) {
    // The restore ends inside a build of its own: ask after the frame.
    ref.listen(restoreCompletedTickProvider, (_, _) => _checkAfterFrame());
    return const SizedBox.shrink();
  }
}
