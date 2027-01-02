import 'package:flutter/widgets.dart';

/// One navigator per tab, in the order of the tab bar. A leaf file, so a
/// widget can ask which tab it is in without importing the router and every
/// screen with it.
final List<GlobalKey<NavigatorState>> appTabNavigatorKeys = [
  for (final name in const ['home', 'train', 'nutrition', 'coach', 'profile'])
    GlobalKey<NavigatorState>(debugLabel: 'tab-$name'),
];
