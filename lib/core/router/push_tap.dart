// A tap on a push opens the screen it names (first month 2b).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/services/free_ai_window.dart';
import 'package:icanbefitter/features/ai_coach/providers/free_ai_provider.dart';

/// The server's name of a screen (`PushScreen` in `send_notification.ts`), its
/// tab in the shell and where it is in the app. A name that is not here opens
/// nothing.
const Map<String, ({int tab, String path})> kPushScreens = {
  '/home': (tab: 0, path: '/home'),
  '/train': (tab: 1, path: '/train'),
  '/ai_coach': (tab: 3, path: '/ai-coach'),
  '/profile': (tab: 4, path: '/profile'),
  '/profile/reports': (tab: 4, path: '/profile/reports'),
  '/profile/recap': (tab: 4, path: '/profile/recap'),
};

/// The screen of the last tapped push, until the tabs take it. They exist only
/// after sign-in, the restore screen and onboarding, so a tap that starts the
/// app waits for them here.
class PushTap extends ChangeNotifier {
  PushTap._();
  static final PushTap instance = PushTap._();

  /// Somebody who signs in much later has forgotten the tap.
  static const Duration keepFor = Duration(minutes: 10);

  @visibleForTesting
  static DateTime Function() now = DateTime.now;

  /// How many screens with typed text that would be lost are open, in front or
  /// behind another tab (Edit Profile counts itself).
  static int typing = 0;

  ({int tab, String path})? _screen;
  DateTime? _at;

  /// [screen] as it came from the server.
  void tapped(Object? screen) {
    final to = kPushScreens[screen];
    if (to == null) return;
    _screen = to;
    _at = now();
    notifyListeners();
  }

  /// Where to go, once.
  ({int tab, String path})? take() {
    final to = _screen;
    _screen = null;
    return to != null && now().difference(_at!) < keepFor ? to : null;
  }
}

/// Wraps the five tabs and opens what was tapped.
class PushTapOpener extends ConsumerStatefulWidget {
  const PushTapOpener({super.key, required this.shell, required this.child});

  final StatefulNavigationShell shell;
  final Widget child;

  @override
  ConsumerState<PushTapOpener> createState() => _PushTapOpenerState();
}

class _PushTapOpenerState extends ConsumerState<PushTapOpener> {
  @override
  void initState() {
    super.initState();
    PushTap.instance.addListener(_soon);
    _soon();
  }

  @override
  void dispose() {
    PushTap.instance.removeListener(_soon);
    super.dispose();
  }

  void _soon() {
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _open())
      ..ensureVisualUpdate();
  }

  void _open() {
    if (!mounted) return;
    var to = PushTap.instance.take();
    if (to == null) return;
    // Nobody is sent to a coach that no longer answers them.
    if (to.path == '/ai-coach' &&
        ref.read(freeAiStateProvider) == FreeAiState.ended) {
      to = kPushScreens['/home']!;
    }
    // As the tab was left, like a touch on it: opening it by its path would
    // close a running workout, or lose what was typed.
    if (to.path == '/train' || PushTap.typing > 0) {
      widget.shell.goBranch(to.tab);
    } else {
      GoRouter.of(context).go(to.path);
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
