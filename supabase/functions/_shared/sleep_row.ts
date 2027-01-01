// The hours one night's row states, or null (CLAUDE.md rule 25, OI-727): the port of the app's one row rule,
// `HealthReadService.sleepHoursOfRow` (lib/core/services/health_read_service.dart). `sleep_hours`, else
// `duration_hrs` (the cloud's column), above 0 and at most 24; anything else (a stored 0, a blank, a text) is no night.
// Pinned with the app by testdata/sleep_row_fixture.json: sleep_row_test.ts (this port) and
// test/contracts/sleep_row_hours_parity_test.dart (the app's own function).
export function sleepHoursOfRow(row: unknown): number | null {
  if (typeof row !== "object" || row === null || Array.isArray(row)) return null;
  for (const field of ["sleep_hours", "duration_hrs"]) {
    const v = (row as Record<string, unknown>)[field];
    if (typeof v === "number" && v > 0 && v <= 24) return v;
  }
  return null;
}
