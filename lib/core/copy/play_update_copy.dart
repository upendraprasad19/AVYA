import 'package:flutter/material.dart' show Icons;

import '../services/update_source.dart';

/// The bar that says a newer version is on Google Play, and the one that says it
/// is on the phone and waits for a restart.
class PlayUpdateCopy {
  PlayUpdateCopy._();

  static const available = UpdateWords(
    icon: Icons.download,
    ready: 'An update is ready.',
    action: 'Update',
  );

  static const downloaded = UpdateWords(
    icon: Icons.refresh,
    ready: 'Update downloaded.',
    action: 'Restart',
    askTitle: 'Restart now?',
    askBody: 'Anything you have not saved will be lost.',
  );

  static const noAnswer = 'Google Play did not answer. Try again in a moment.';
}
