// A tap on a push opens the screen it names (first month 2b), at the place it
// names, and a push for the coach is shown in its chat (push-lands).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/free_ai_window.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/features/ai_coach/providers/ai_coach_provider.dart';
import 'package:icanbefitter/features/ai_coach/providers/free_ai_provider.dart';
import 'package:icanbefitter/features/ai_coach/repositories/coach_interaction_repository.dart';
import 'package:icanbefitter/features/home/widgets/pending_promotion_gate.dart';
import 'package:icanbefitter/features/home/widgets/weight_log_sheet.dart';

import 'landing.dart';
import 'tab_navigator_keys.dart';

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

/// The server's name of a place (`PushSpot` in `send_notification.ts`) and the
/// screen it is on. With any other screen, or unknown here, it is left out and
/// the screen opens.
const Map<String, String> kPushSpots = {
  _logWeight: '/home',
  Spot.aiReport: '/profile/reports',
  Spot.subscription: '/profile',
};

const _logWeight = 'log_weight';

/// What a tapped push asks for. [note]: its words, for the chat of [chatFor].
/// [rank]: of a promotion; it is celebrated with or without words.
typedef PushTarget = ({
  int tab,
  String path,
  String? spot,
  String? chatFor,
  String? rank,
  ({String id, String text})? note,
});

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

  PushTarget? _screen;
  DateTime? _at;

  /// [data], as the server sent it, of the push [id] that said [text].
  void tapped(Map<String, dynamic>? data, {String? id, String? text}) {
    final to = kPushScreens[data?['screen']];
    if (to == null) return;
    final spot = data!['spot'];
    final chatFor = data['chat_for'];
    final rank = data['rank'];
    _screen = (
      tab: to.tab,
      path: to.path,
      spot: spot is String && kPushSpots[spot] == data['screen'] ? spot : null,
      chatFor: chatFor is String ? chatFor : null,
      rank: rank is String ? rank : null,
      note: id != null && id.isNotEmpty && (text ?? '').trim().isNotEmpty
          ? (id: id, text: text!)
          : null,
    );
    _at = now();
    notifyListeners();
  }

  /// Where to go, once.
  PushTarget? take() {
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

  void _soon() => _afterFrame(_open);

  void _open() {
    if (!mounted) return;
    final to = PushTap.instance.take();
    if (to == null) return;
    // Nobody is sent to a coach that no longer answers them.
    if (to.path == '/ai-coach' &&
        ref.read(freeAiStateProvider) == FreeAiState.ended) {
      final home = kPushScreens['/home']!;
      _go(home.tab, home.path);
      _celebrate(to);
      return;
    }
    if (to.path == '/ai-coach') _note(to);
    final formOpen = PushTap.typing > 0;
    _go(to.tab, to.path);
    _celebrate(to);
    // With a form open the tab is as it was left, not at the screen.
    final spot = to.spot;
    if (spot == null || formOpen) return;
    if (spot == _logWeight) {
      _openWeightSheet(5);
    } else {
      _afterFrame(() => LandingRequest.instance.ask(spot));
    }
  }

  void _go(int tab, String path) {
    // As the tab was left, like a touch on it: opening it by its path would
    // close a running workout, or lose what was typed.
    if (path == '/train' || PushTap.typing > 0) {
      widget.shell.goBranch(tab);
    } else {
      GoRouter.of(context).go(path);
    }
  }

  /// The push, as the coach's own message in the chat of whom it was for. The
  /// owner is asked and the row put in one step: nobody can sign in between.
  void _note(PushTarget to) {
    final note = to.note;
    if (note == null || !_isMine(to.chatFor)) return;
    try {
      CoachInteractionRepository.instance
          .addPushNote(id: note.id, text: note.text, rank: to.rank)
          .catchError(_noteFailed);
      ref.read(chatHistoryProvider.notifier).refreshFromHive();
    } catch (e, s) {
      _noteFailed(e, s);
    }
  }

  static bool _isMine(String? user) =>
      user != null && HiveUserSession.currentOwnerFullId == user;

  /// A promotion is celebrated first: over the coach, who stands there when it
  /// is closed. One frame after the navigation: a page over the tabs that it
  /// takes away would take the celebration along.
  void _celebrate(PushTarget to) {
    final rank = to.rank;
    if (rank == null) return;
    _afterFrame(() {
      if (!mounted || !_isMine(to.chatFor)) return;
      PendingPromotionGate.celebrate(
          Navigator.of(context, rootNavigator: true), rank);
    });
  }

  static void _noteFailed(Object e, StackTrace s) => unawaited(
      ErrorTelemetry.recordNonFatal(e, s, reason: 'push_note_in_chat'));

  /// The weight sheet over Home, and only there: not behind another tab, not
  /// over anything that is open. A tab that was never shown needs a frame or
  /// two to be there.
  void _openWeightSheet(int tries) => _afterFrame(() {
        if (!mounted) return;
        final home = appTabNavigatorKeys[0].currentState;
        if (home == null || widget.shell.currentIndex != 0) {
          if (tries > 0) _openWeightSheet(tries - 1);
          return;
        }
        if (home.canPop() || ModalRoute.of(context)?.isCurrent == false) return;
        unawaited(showWeightLogSheet(home.context));
      });

  void _afterFrame(VoidCallback run) => WidgetsBinding.instance
    ..addPostFrameCallback((_) => run())
    ..ensureVisualUpdate();

  @override
  Widget build(BuildContext context) => widget.child;
}
