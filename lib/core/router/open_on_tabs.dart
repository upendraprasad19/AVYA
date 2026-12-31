import 'package:flutter/widgets.dart';

import 'tab_navigator_keys.dart';

/// Whether a page or a sheet is open on ANY of the five tabs, shown or not. It
/// is asked, never counted: a count would stay wrong after a sign-out with a
/// sheet open.
bool anyOpenOnTabs() =>
    appTabNavigatorKeys.any((key) => key.currentState?.canPop() ?? false);

/// Tells its listeners, after the frame, that something opened or closed on a
/// tab. (A navigator calls its observers while it builds.)
class TabActivity extends ChangeNotifier {
  TabActivity._();
  static final TabActivity instance = TabActivity._();

  bool _due = false;

  void _soon() {
    if (_due) return;
    _due = true;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        _due = false;
        notifyListeners();
      })
      ..ensureVisualUpdate();
  }
}

/// One per tab: a navigator takes an observer for itself.
class TabActivityObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      TabActivity.instance._soon();

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      TabActivity.instance._soon();

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      TabActivity.instance._soon();

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      TabActivity.instance._soon();
}
