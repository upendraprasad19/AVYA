/// The Home "target reached" card (weight photo timeline, slice 3b). Plain
/// lines. The change line is `ProgressPhotoCopy.viewerChangeSince`.
class GoalReachedCopy {
  GoalReachedCopy._();

  static const String title = 'Target reached';

  /// "86.4 kg → 78.0 kg": where the approach started and the latest weigh-in.
  static String weights(double start, double now) =>
      '${start.toStringAsFixed(1)} kg → ${now.toStringAsFixed(1)} kg';

  /// Screen-reader hint of the card when it opens then vs now.
  static const String openHint = 'Opens then vs now';

  static const String dismissLabel = 'Dismiss';

  /// Screen-reader labels of the two photos.
  static const String firstPhoto = 'First progress photo';
  static const String latestPhoto = 'Latest progress photo';
}
