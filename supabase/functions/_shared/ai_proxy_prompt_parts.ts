// The fixed prompt parts ai-proxy appends after the coach's system prompt.
// OI-538 Landing 3d-iii commit 1: moved here unchanged from ai-proxy/index.ts
// (Bug C, APK Test #3, 2026-04-26) so a test can read the text without
// booting the function; _shared/testdata/parity_texts_pre_3d_iii.json holds
// the text as it was, and ai_proxy_prompt_parts_test.ts compares byte for byte.

/** The anti-fabrication rule (Bug C: "100% skip Monday workouts"). */
export function antiFabricationRule(): string {
  return `
IMPORTANT — Anti-fabrication rule:
Do NOT invent statistics. NEVER cite percentages, averages, frequencies,
or trends about the user's missed workouts, skipped days, attendance
patterns, or behavior unless the snapshot's "recent_logs",
"coach_notices", "nutrition_trend_7d", or "meals_today" actually contains
data supporting that claim. If asked about behavior with insufficient
data, say so honestly: "I don't have enough data on your Monday pattern
yet" — never make up a number.
`;
}
