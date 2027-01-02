import 'package:flutter/material.dart' show Icons;

import '../services/update_source.dart';

/// The bar that says a newer web version is live, and the question before a
/// refresh that would lose something.
class WebUpdateCopy {
  WebUpdateCopy._();

  static const words = UpdateWords(
    icon: Icons.refresh,
    ready: 'A new version is ready.',
    action: 'Refresh',
    askTitle: 'Refresh now?',
    askBody: 'Anything you have not saved will be lost.',
  );
}
