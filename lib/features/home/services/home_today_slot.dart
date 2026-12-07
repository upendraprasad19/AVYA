// What Home's today slot and header show around a phase build (OI-646,
// diagnose a7c3d1). Pure.

/// What fills Home's today slot.
enum HomeTodaySlot {
  /// A phase advance is generating: the card says so, nothing to tap.
  preparing,

  /// PRO, phase expired, no build running: the one-tap card (a4e2d9).
  generate,

  /// Free, phase expired: the plan-expired card.
  planExpired,

  /// Today's row (or a rest day when there is none).
  day,
}

/// [building] wins over everything: while an advance is generating, the plan
/// window is already the new one and today's row may not be written yet, which
/// used to draw as a rest day. Otherwise today's rule, unchanged: no row and an
/// expired phase is a card, PRO or free; anything else is the day.
HomeTodaySlot homeTodaySlot({
  required bool building,
  required bool hasRow,
  required bool phaseExpired,
  required bool isPro,
}) {
  if (building) return HomeTodaySlot.preparing;
  if (!hasRow && phaseExpired) {
    return isPro ? HomeTodaySlot.generate : HomeTodaySlot.planExpired;
  }
  return HomeTodaySlot.day;
}

/// The plan part of Home's header line: `WK 2 · PHASE 5`, or `NEXT PHASE`
/// while a build runs. During a build the week is already the new window's and
/// the phase is still the old number (it is committed last), so the two would
/// read "WK 1 · PHASE 5". A build is a PRO advance, never a free-tier hold, so
/// the hold form of [weekSegment] is replaced with the rest.
String homeHeaderPlanSegment({
  required bool building,
  required String weekSegment,
  required int phase,
}) =>
    building ? 'NEXT PHASE' : '$weekSegment · PHASE $phase';
