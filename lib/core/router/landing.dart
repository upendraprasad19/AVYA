// A tap lands on the thing it asks for (founder, 2026-12-31).

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import 'tab_navigator_keys.dart';

/// The places a tap can ask for. A profile spot is the profile field's key.
abstract final class Spot {
  static const dateOfBirth = 'date_of_birth';
  static const height = 'height_cm';
  static const weight = 'current_weight_kg';
  static const targetWeight = 'target_weight_kg';
  static const pace = 'pace_preference';
  static const sessionLength = 'session_duration_minutes';
  static const physiqueFocus = 'physique_focus';
  static const injuries = 'injuries';
  static const bodyFat = 'body_fat_percent';
  static const aiReport = 'ai_report';
  static const weightTrend = 'weight_trend';
}

/// The spot the last tap asked for, until the screen that has it takes it.
class LandingRequest extends ChangeNotifier {
  LandingRequest._();
  static final LandingRequest instance = LandingRequest._();

  /// A screen that opens later than this was opened by something else.
  static const Duration keepFor = Duration(seconds: 10);

  @visibleForTesting
  static DateTime Function() now = DateTime.now;

  String? _spot;
  DateTime? _at;

  /// Null forgets an earlier request.
  void ask(String? spot) {
    _spot = spot;
    _at = now();
    notifyListeners();
  }

  /// True once, for the anchor of the asked spot.
  bool take(String spot) {
    if (_spot != spot || now().difference(_at!) >= keepFor) return false;
    _spot = null;
    return true;
  }
}

/// The profile forms that are open, on any tab. The form adds itself.
final List<BuildContext> openProfileForms = [];

/// The one way into the profile form. An open form is shown again as it was
/// left: going to its path would drop what was typed, and pushing would make a
/// second one.
Future<void> openEditProfile(GoRouter router, [String? spot]) {
  // Forgotten first: a form that opens below must not take an older one.
  LandingRequest.instance.ask(null);
  if (openProfileForms.isNotEmpty) {
    final form = openProfileForms.last;
    final navigator = Navigator.of(form);
    final tab =
        appTabNavigatorKeys.indexWhere((k) => k.currentState == navigator);
    final shell = StatefulNavigationShell.maybeOf(form);
    final route = ModalRoute.of(form);
    if (tab >= 0 && shell != null && route != null) {
      // Switch first: popping a page of a tab that is not shown leaves it in
      // go_router's saved list (as `TabTapHandler` does).
      shell.goBranch(tab);
      _afterFrame(() {
        if (!form.mounted) return;
        Router.neglect(
            form, () => navigator.popUntil((r) => r == route || r.isFirst));
        // Asked after the pop: a page that closes gives the typed field its
        // focus back, and that scrolls the form back to the field.
        _afterFrame(() {
          FocusManager.instance.primaryFocus?.unfocus();
          _afterFrame(() => LandingRequest.instance.ask(spot));
        });
      });
      return Future<void>.value();
    }
  }
  LandingRequest.instance.ask(spot);
  // From the Profile tab's own page the form has an address: the browser's
  // Back closes it. From anywhere else it is pushed, so Back returns there.
  if (router.routerDelegate.currentConfiguration.uri.path == '/profile') {
    router.go('/profile/edit');
    return Future<void>.value();
  }
  return router.push<void>('/profile/edit');
}

void _afterFrame(VoidCallback run) => WidgetsBinding.instance
  ..addPostFrameCallback((_) => run())
  ..ensureVisualUpdate();

/// Reports, at [spot].
void openReports(GoRouter router, [String? spot]) {
  LandingRequest.instance.ask(spot);
  router.go('/profile/reports');
}
