// Captain's Log (athlete state), AS1b: how much data stands behind a learned
// fact. One type for every fact (design §3); the registry row is in
// docs/architecture/athlete-state.md.

/// How much data stands behind a learned fact.
///
/// A fact below [usable] is shown as "not enough data yet" or as tentative; it
/// never drives a forecast or a proposal.
enum FactConfidence {
  notEnoughData('not_enough_data'),
  low('low'),
  medium('medium'),
  high('high');

  const FactConfidence(this.storageName);

  /// The name a stored or sent value carries.
  final String storageName;

  /// True for [medium] and [high] only.
  bool get usable => this == medium || this == high;
}
