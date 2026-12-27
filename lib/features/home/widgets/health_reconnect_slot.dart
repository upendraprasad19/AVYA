// OI-776: brings up the health sheet once by itself after a new install, for an
// account that had step sync on. Draws nothing.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show restoreCompletedTickProvider;
import 'package:icanbefitter/features/profile/services/health_sync_lapsed.dart';
import 'package:icanbefitter/features/profile/widgets/health_sync_sheet.dart';

/// `configBox`: the account this phone was already asked for.
const String kHealthReconnectAskedKey = 'health_reconnect_asked';

/// Its triggers: Home's first frame, the restore that brings the account's step
/// rows, and a return to the app. While something else lies over Home it waits
/// for the next one.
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

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _onResume);
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _onResume() {
    if (!mounted) return;
    readHealthAgain(ProviderScope.containerOf(context, listen: false));
    _check();
  }

  void _check() {
    if (!mounted || !widget.native) return;
    final owner = ref.read(authUserIdTokenProvider);
    if (owner == '<anon>') return;
    if (ModalRoute.of(context)?.isCurrent == false) return;
    final hive = HiveService.instance;
    if (hive.configBox.get(kHealthReconnectAskedKey) == owner) return;
    if (!healthSyncLapsed(
      stored: hive.configBox.get('health_sync_enabled'),
      healthRows: hive.healthBox.values,
      todayKey: istTodayStr(),
    )) {
      return;
    }
    // Before the sheet: it comes once, whatever becomes of it.
    hive.configBox.put(kHealthReconnectAskedKey, owner);
    showHealthSyncSheet(context, lapsed: true);
  }

  @override
  Widget build(BuildContext context) {
    // The restore ends inside a build of its own: ask after the frame.
    ref.listen(restoreCompletedTickProvider, (_, _) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _check());
    });
    return const SizedBox.shrink();
  }
}
