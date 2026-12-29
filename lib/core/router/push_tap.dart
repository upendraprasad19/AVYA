// A tap on a push opens the screen it names (first month 2b).

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// The server's name of a screen (`PushScreen` in `send_notification.ts`) and
/// where it is in the app. A name that is not here opens nothing.
const Map<String, String> kPushScreens = {
  '/home': '/home',
  '/train': '/train',
  '/ai_coach': '/ai-coach',
  '/profile': '/profile',
  '/profile/reports': '/profile/reports',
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

  String? _screen;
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
  String? take() {
    final to = _screen;
    _screen = null;
    return to != null && now().difference(_at!) < keepFor ? to : null;
  }
}

/// Wraps the five tabs and opens what was tapped.
class PushTapOpener extends StatefulWidget {
  const PushTapOpener({super.key, required this.shell, required this.child});

  final StatefulNavigationShell shell;
  final Widget child;

  /// The places of the Workout and the Profile tab in the shell.
  static const int trainBranch = 1;
  static const int profileBranch = 4;

  @override
  State<PushTapOpener> createState() => _PushTapOpenerState();
}

class _PushTapOpenerState extends State<PushTapOpener> {
  late final GoRouterDelegate _delegate = GoRouter.of(context).routerDelegate;

  /// Edit Profile is open, in front or behind another tab.
  bool _editing = false;

  void _look() {
    final path = _delegate.currentConfiguration.uri.path;
    if (path.startsWith('/profile')) _editing = path == '/profile/edit';
  }

  @override
  void initState() {
    super.initState();
    _delegate.addListener(_look);
    _look();
    PushTap.instance.addListener(_soon);
    _soon();
  }

  @override
  void dispose() {
    PushTap.instance.removeListener(_soon);
    _delegate.removeListener(_look);
    super.dispose();
  }

  void _soon() {
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _open())
      ..ensureVisualUpdate();
  }

  void _open() {
    if (!mounted) return;
    final to = PushTap.instance.take();
    if (to == null) return;
    // As the tab was left: opening it by its path would close a running
    // workout, or lose what was typed in Edit Profile.
    if (to == '/train') {
      widget.shell.goBranch(PushTapOpener.trainBranch);
    } else if (_editing && to.startsWith('/profile')) {
      widget.shell.goBranch(PushTapOpener.profileBranch);
    } else {
      GoRouter.of(context).go(to);
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
