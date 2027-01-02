/// The app's ROOT navigator key, in a file of its own so code that needs
/// the root context (the photo crop page, `photo_crop.dart`) does not import
/// the router, which imports every screen. `AppRouter.navigatorKey` is this
/// same object.
library;

import 'package:flutter/widgets.dart';

final GlobalKey<NavigatorState> rootNavigatorKey =
    GlobalKey<NavigatorState>(debugLabel: 'root');
