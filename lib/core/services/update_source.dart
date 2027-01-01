import 'package:flutter/widgets.dart';

/// What the update bar says for one kind of news.
class UpdateWords {
  const UpdateWords({
    required this.icon,
    required this.ready,
    required this.action,
    this.askTitle = '',
    this.askBody = '',
  });

  final IconData icon;
  final String ready;
  final String action;

  /// Asked before an action that [UpdateSource.restarts] the app, if something
  /// would be lost.
  final String askTitle;
  final String askBody;
}

/// Where the bar above the tabs (`UpdateBar`) has its news from: the live
/// website or Google Play.
abstract class UpdateSource extends ChangeNotifier {
  /// There is news, and the bar was not closed today.
  bool get showable;

  UpdateWords get words;

  /// The action ends the running app.
  bool get restarts;

  /// A tap is being worked on.
  bool get busy => false;

  /// Looks for news, unless it has just looked.
  Future<void> check();

  /// What the bar's button does. Gives back a line for the user when it could
  /// do nothing.
  Future<String?> act();

  /// Hides the bar until tomorrow.
  void dismiss();
}
