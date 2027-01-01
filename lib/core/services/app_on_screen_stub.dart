import 'package:flutter/widgets.dart';

/// Only `resumed` counts: a background start has no state or another one, and
/// the resume event follows if the app is ever shown.
bool appIsOnScreen() =>
    WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

/// The app's lifecycle listener already reports a return to the screen.
void watchAppShown(void Function() onShown) {}
