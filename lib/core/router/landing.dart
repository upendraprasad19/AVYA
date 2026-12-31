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
  static const subscription = 'subscription';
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
  BuildContext? _only;
  List<BuildContext> _not = const [];

  /// Null forgets an earlier request. [only] is the one profile form that may
  /// take it; a form in [not] may not (an older one, still open somewhere).
  void ask(String? spot,
      {BuildContext? only, List<BuildContext> not = const []}) {
    _spot = spot;
    _at = now();
    _only = only;
    _not = not;
    notifyListeners();
  }

  /// True once, for the anchor of the asked spot.
  bool take(String spot, [BuildContext? anchor]) {
    if (_spot != spot || now().difference(_at!) >= keepFor) return false;
    final form = anchor == null ? null : _formOf(anchor);
    if (_only != null && form != _only || _not.contains(form)) return false;
    _spot = null;
    return true;
  }

  static BuildContext? _formOf(BuildContext anchor) {
    BuildContext? found;
    anchor.visitAncestorElements((element) {
      if (openProfileForms.any((f) => f.context == element)) found = element;
      return found == null;
    });
    return found;
  }
}

/// The profile forms that are open, on any tab. A form adds itself, with the
/// answer to "is it worth coming back to": something on it is not saved and the
/// stored profile has not moved since it opened.
final List<({BuildContext context, bool Function() worthKeeping})> openProfileForms =
    [];

bool _opening = false;

/// The one way into the profile form. A form worth keeping is shown again as it
/// was left, and so is the one on screen. Any other form left elsewhere is not
/// brought back: it holds the values of when it opened, and its SAVE would write
/// them over newer ones.
Future<void> openEditProfile(GoRouter router, [String? spot]) {
  // Two taps in one frame make one form.
  if (_opening) return Future<void>.value();
  _opening = true;
  _afterFrame(() => _opening = false);

  for (final form in openProfileForms.reversed) {
    final context = form.context;
    final route = ModalRoute.of(context);
    // A form on its way out is no form to come back to.
    if (route == null || !route.isActive) continue;
    final navigator = Navigator.of(context);
    final tab =
        appTabNavigatorKeys.indexWhere((k) => k.currentState == navigator);
    final shell = StatefulNavigationShell.maybeOf(context);
    if (tab < 0 || shell == null) continue;
    final onScreen = shell.currentIndex == tab && route.isCurrent;
    if (!onScreen && !form.worthKeeping()) continue;
    // Nothing above it is closed: a sheet there may hold typed text.
    shell.goBranch(tab);
    _afterFrame(() {
      FocusManager.instance.primaryFocus?.unfocus();
      _afterFrame(() => LandingRequest.instance.ask(spot, only: context));
    });
    return Future<void>.value();
  }

  LandingRequest.instance
      .ask(spot, not: [for (final f in openProfileForms) f.context]);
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
