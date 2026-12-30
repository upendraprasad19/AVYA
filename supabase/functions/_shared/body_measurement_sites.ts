// TS twin of lib/core/constants/body_measurement_sites.dart (OI-297).
// The five body-measurement sites, in the order of the cloud `body_measurements`
// columns. Parity (Dart list == this list == live_schema_columns.json ==
// the two prompt lists in _shared/write_claim_prompt.ts) is pinned by
// test/contracts/body_measurement_sites_parity_test.dart. No Edge Function
// imports this yet; the first server importer is the L3 athlete state.
export const BODY_MEASUREMENT_SITES = ["chest", "waist", "hips", "arms", "neck"] as const;
export type BodyMeasurementSite = typeof BODY_MEASUREMENT_SITES[number];
