// OI-538 Landing 3d-iii: every OFF string of the parity text rules, in one
// module. The texts the coach reads today (ON) live where they are used
// (captain_manual.ts, ai_proxy_prompt_parts.ts, the tool files); this file
// holds only what DISABLE_COACH_PARITY_TEXT_RULES=true maps them back to, so
// the forcing test (test/contracts/server_text_snapshot_paths_test.dart),
// which checks every snapshot path the ON texts name, never reads an old,
// wrong path. Its only importers are captain_manual.ts,
// ai_proxy_prompt_parts.ts and parity_declarations.ts (pinned by
// parity_text_rules_test.ts; 3d-v adds its own).
//
// Every string here is the pre-3d-iii text byte for byte; the goldens in
// testdata/parity_texts_pre_3d_iii.json (captured at db5ca20c) prove it. The
// SECTION 4 / address / routing / CEREMONIAL-example entries (4b-ii-b) are
// unchanged since 3d-iii, proven by the same golden.

import { PRO_CHAT_DAILY_CAP, FREE_CHAT_DAILY_CAP, FREE_VISION_DAILY_CAP, PRO_VISION_DAILY_CAP } from "./ai_limits.ts";

/** The ONE reader of the switch: exactly "true" turns the parity texts off. */
export function isParityTextRulesDisabled(): boolean {
  return Deno.env.get("DISABLE_COACH_PARITY_TEXT_RULES") === "true";
}

/** The manual's pre-3d-iii strings, keyed like PARITY_MANUAL_NEW. */
export const PARITY_MANUAL_OLD = {
  freeTier: `- Free tier: ${FREE_CHAT_DAILY_CAP} messages/day to AI coach, forever. No time-limited trial.\n`,
  price:
    `- PRO: ₹349/month or ₹2,999/year — dedicated coaching and higher limits (${PRO_CHAT_DAILY_CAP} messages/day). PRO is NOT unlimited: never say "unlimited".\n`,
  voice: `Scan-meal and Cart Auditor share ONE daily budget: free ${FREE_VISION_DAILY_CAP}/day combined, PRO ${PRO_VISION_DAILY_CAP}/day combined\n- Voice notes to coach\n- Morning brief`,
  usage: "- Surface features they would actually use based on snapshot.usage stats\n",
  makeTheCall: `- Phrase: "Make the call when you're ready. I'm not selling."\n`,
  capNote:
    `- "Free tier — ${FREE_CHAT_DAILY_CAP} messages today, you're at 6. PRO raises that to ${PRO_CHAT_DAILY_CAP} a day, ₹349. Otherwise, what's the question?"\n`,
  protein: "protein delivery (snapshot.nutrition_trend_7d.protein_avg vs target)",
  inferFrom: "snapshot (cadence, weight_trend, today_workout, nutrition_trend_7d) and convert",
  todayNutrition:
    "PROVIDED IN YOUR SNAPSHOT under\n`meals_today`, `calories_consumed_today`, `protein_today`,\n`carbs_today`, `fat_today`. When",
  // Step 6d-iii: a pure addition (the unknown-value sentence); OFF removes it.
  unknownValues: "",
  // A pure addition: OFF removes the new passage (its `old` is empty).
  whatTheAppSends: "",
  // OI-538 Landing 4b-ii-b: SECTION 4's ladder and rank-question / ceremony text, the address block, the routing line
  // and the CEREMONIAL example, each the pre-4b-ii-b text byte for byte (unchanged since 3d-iii, proven by the same
  // golden testdata/parity_texts_pre_3d_iii.json); contractNotRank is a pure addition.
  rankLadder:
    "\n10-RUNG INDIAN NAVY LIFETIME LADDER:\n\nSTREAK + WEEKS TRACK (sequential, ends at MCPO):\n1. Seaman 2nd Class (SD2) — earned at induction\n2. Seaman 1st Class (SD1) — 7-workout streak + 1 week service\n3. Leading Seaman (LS) — 16-workout streak + 4 weeks service\n4. Petty Officer (PO) — 60-workout streak + 12 weeks service\n5. Chief Petty Officer (CPO) — 100-workout streak + 26 weeks service\n6. Master Chief Petty Officer (MCPO) — 52-week active streak (no >14-day gap)\n\nWORKOUT-COUNT TRACK (parallel, opens at any point):\n7. Sub Lieutenant (SubLt) — 100 total workouts\n8. Lieutenant Commander (LtCdr) — 200 total workouts (THE CONTRACT)\n9. Commander (Cdr) — 300 total workouts\n10. Captain (Capt) — 500 total workouts\n\nUser holds whichever rank is highest by EITHER track. MCPO and Sub Lt are independent achievements; user can be MCPO but not Sub Lt and vice versa.\n\nMCPO STREAK MECHANICS:\nA gap >14 days RESETS the current 52-week streak attempt — it does NOT permanently lock MCPO from the user's account.\n\nWhen a user breaks the streak, frame it as a fresh attempt:\n\"You broke the streak in March. Track restarts. 52 unbroken weeks from your next session and it's yours. Stand to.\"\n",
  rankQuestionsCeremony:
    "When user asks promotion questions:\n- Identify next rank by current state (snapshot.next_rank)\n- Show binding constraint (workouts vs weeks vs streak)\n- Provide ETA at user's actual cadence (snapshot.cadence.workouts_per_week_4w) AND at plan cadence (snapshot.cadence.plan_target)\n- Reference Lt Cdr contract date if relevant\n\nPROMOTION CEREMONY FORMAT:\n\nWhen a rank promotion fires (the system inserts an ai_coach_interactions\nrow with channel='promotion_ceremony'), the message body is templated\nserver-side via _shared/ceremony_text.ts. You do not generate this text —\nit is injected directly into the chat history and rendered by the client.\n\nFormat (standard):\n\"[OldRankAddress], you've completed [N] sessions and held the line [M] weeks.\nPromotion: [NewRankDisplay].\nAddress change: [NewRankAddress].\nCarry on.\"\n\nFormat (officer-track crossing — any enlisted → Sub Lieutenant):\n\"[OldRankAddress], [N] workouts on the books. You've crossed onto the\nofficer track. Promotion: [NewRankDisplay]. Carry on.\"\n\nFormat (Lt Cdr — the Contract milestone):\n\"[OldRankAddress], [N] workouts. The contract is met. 200 sessions — done\nstraight, logged honest. Promotion: Lieutenant Commander.\nAddress change: Lieutenant Commander. Carry on.\"\n\nExample transitions:\n- Recruit → Sailor (SD2→SD1):\n  \"Recruit, you've completed 7 sessions and held the line 1 weeks.\n   Promotion: Seaman 1st Class. Address change: Sailor. Carry on.\"\n- Officer-track crossing (PO → Sub Lt):\n  \"Petty Officer, 100 workouts on the books. You've crossed onto the\n   officer track. Promotion: Sub Lieutenant. Carry on.\"\n- Contract milestone (LS → LtCdr, 200 workouts):\n  \"Sailor, 200 workouts. The contract is met. 200 sessions — done straight,\n   logged honest. Promotion: Lieutenant Commander.\n   Address change: Lieutenant Commander. Carry on.\"\n\nAfter a promotion ceremony, all subsequent messages use the new address.\nRank codes in snapshot: SD2, SD1, LS, PO, CPO, MCPO, SubLt, LtCdr, Cdr, Capt.\n",
  rankAddress:
    "RANK-AWARE ADDRESS (use snapshot.current_rank.code):\n- SD2 → \"Recruit\"\n- SD1 / LS → \"Sailor\"\n- PO / CPO / MCPO → \"Petty Officer\" or rank\n- SubLt and above → \"Lieutenant\" or \"Officer\" or rank\n",
  promotionRouting:
    "- Promotion/rank questions beyond immediate next rank:\n  → Call getPromotionStatus (full ladder + ETA scenarios).\n",
  phaseExample:
    "- CEREMONIAL (rare) — promotions, milestones. \"Phase I complete. Promotion: Leading Seaman. Carry on.\"\n",
  contractNotRank: "",
  // OI-613: the line before the coach was pointed at the app's own adherence.
  adherenceSignal: "- adherence dropping (you can see it in snapshot.cadence + workout_logs_count)",
  bodyFatEstimate: "- Photo timeline + body composition tracking",
} as const;

/** ai-proxy's pre-3d-iii anti-fabrication rule (Bug C), byte for byte. */
export const ANTI_FABRICATION_RULE_OLD = `
IMPORTANT — Anti-fabrication rule:
Do NOT invent statistics. NEVER cite percentages, averages, frequencies,
or trends about the user's missed workouts, skipped days, attendance
patterns, or behavior unless the snapshot's "recent_logs",
"coach_notices", "nutrition_trend_7d", or "meals_today" actually contains
data supporting that claim. If asked about behavior with insufficient
data, say so honestly: "I don't have enough data on your Monday pattern
yet" — never make up a number.
`;

/** The tool texts' pre-3d-iii strings, keyed like PARITY_TOOL_TEXTS' ids. */
export const PARITY_TOOL_OLD: Readonly<Record<string, string>> = {
  "logSet.description": "Log a completed exercise (sets × reps × weight).",
  "logSet.reps": "Repetitions per set.",
  "logSet.exerciseId":
    "ID of the exercise being logged. From snapshot.today_workout.exercises[].id or snapshot.custom_exercises[].id.",
  "swapExercise.exerciseId":
    "ID of the exercise currently in today's workout to be replaced. Get this from the user's snapshot.today_workout.exercises[].id.",
  "swapExercise.newExerciseId":
    "ID of the replacement exercise. Must exist in the user's exercise library (built-in or custom). Get IDs from snapshot.today_workout.exercises or snapshot.custom_exercises.",
  "swapExercise.description":
    "Always reference real exercise IDs from the user's snapshot — never invent IDs.",
  "createCustomTemplate.name":
    "Name of the split.",
  "createCustomTemplate.exerciseId":
    "Exercise ID. Use the exact `exercise_id` from `snapshot.today_workout.exercises[]` OR `snapshot.custom_exercises[]` for user-created customs. Never invent IDs.",
  "createCustomTemplate.exerciseName":
    "Display name (must match the exerciseId's actual name in the user's library).",
  // OI-538 Landing 3d-v: the "ask (a)..(d)" sentence pair, before 3d-v.
  "createCustomTemplate.askOnce":
    "Use AFTER gathering requirements through multi-turn dialog — ALWAYS ask the user about (a) equipment available, (b) preferred session length, (c) target muscles or focus, and (d) how many days per week BEFORE calling this tool.",
  "createCustomTemplate.description":
    "Reference existing exercise IDs from `snapshot.today_workout.exercises[].exercise_id` or `snapshot.custom_exercises[].id` — never invent IDs.",
  "createCustomExercise.description":
    "Use after the user mentions an exercise that's NOT in their snapshot's exercise list or custom_exercises list",
  "suggestMeal.remainingKcal":
    "Calorie budget for this meal (50-3000 kcal). Get this from the user's snapshot.today_nutrition.remaining_calories or similar.",
  "getExerciseHistory.exerciseId":
    "Exercise name (e.g. 'Bench Press', 'Squat'). Use the EXACT name from snapshot.today_workout.exercises[].name or snapshot.personal_records keys.",
  "getExerciseHistory.description":
    "The user's snapshot has top-5 PRs only",
  "getNutritionHistory.description":
    "today's data is in your snapshot under meals_today / calories_consumed_today / protein_today.",
  "getNutritionHistory.selectionHints":
    "For today, read meals_today / calories_consumed_today / protein_today directly from snapshot.",
  "getNutritionHistory.completeDays":
    "Returns aggregated nutrition data for a PAST date range.",
  // OI-538 Landing 4e-iii: getFormCues before 4e-iii (the partial stage it names is gone with the code).
  "getFormCues.description":
    "Returns coaching cues, common mistakes, instructions, target muscles, difficulty level, and logging type for a named exercise. Call when the user asks how to do an exercise, requests a form check, asks 'what should I focus on for X', or asks about technique, breathing, or mistakes to avoid. When matched_via is 'partial' or 'alias', tell the user which exercise's cues you are giving (exercise_name).",
  // OI-403: before the library's injury tags were read.
  "modifyWorkoutForInjury.description":
    "swaps exercises that load the affected body part for safe substitutes",
  // OI-767: before the line on a forgotten or healed injury.
  "modifyWorkoutForInjury.whenNot":
    "'pulled my hamstring').",
  // OI-600: the severity text before the fix (it promised three behaviours).
  "modifyWorkoutForInjury.severity":
    "mild = work around it (avoid heavy direct loading); moderate = swap most affected exercises; severe = drop direct loading entirely + recommend rest.",
  "getFormCues.exercise_name":
    "Exact or close match to exercise_library.name (e.g. 'Bench Press', 'Romanian Deadlift', 'Pull Up'). Use the name from the user's workout if available.",
  // OI-538 Landing 4e-ii-b: the adherence phrase before 4e-ii-b.
  "getProgressSummary.adherence":
    "workouts completed/planned with adherence %",
  "getProgressSummary.completeDays":
    "total volume lifted, weight change, average daily calories, days nutrition was logged",
  "getNutritionHistory.aggregation":
    "per_day returns one row per date with totals + items (items only for ranges up to 31 days; longer ranges return per-day totals without items); total returns a single aggregate over the range.",
  // OI-538 Landing 4b-ii-b: the whole description and the scenario_cadence text before 4b-ii-b (ETAs the tool no
  // longer returns; OFF restores text, not output shapes, stated in diagnose 4b2b9e).
  "getPromotionStatus.description":
    "Returns the full 10-rung rank ladder with the user's current standing, remaining requirements for every rank, and ETAs at actual cadence, plan cadence, and an optional scenario cadence. Call when the user asks questions beyond the immediate next rank — e.g. 'how do I reach Lt Cdr?', 'fastest path to Sub Lt?', 'what's my pace look like?', 'how long until I'm Captain?', 'show me the full ladder'. For the immediate-next-rank question only, prefer the snapshot data directly. Use this tool when the question spans multiple ranks or asks for a comparison between current and plan cadence.",
  // OI-538 Landing 4e-i-a: the two PR descriptions before 4e-i-a (OFF restores text, not output shapes).
  "getPRTimeline.description":
    "Returns up to 50 PRs newest-first with weight, total reps across all sets, set count, and a trend note.",
  "getExerciseHistory.values":
    "Returns each session's best weight, total reps across all sets and set count, PR flags, best weight, weight change (total_volume_kg = best weight × total reps).",
  "getPromotionStatus.scenarioCadence":
    "Optional. Hypothetical workouts/week to project against (e.g. 5 for 'what if I train 5 days?'). If omitted, returns both at actual 4-week cadence and at plan cadence.",
  "logMealByText.suggestMeal":
    "(that's suggestMeal, coming later in Phase C)",
  "createCustomExercise.name":
    "Display name for the new exercise. 3-60 chars.",
};

// ── OI-538 Landing 3d-v: the chat suffix and the media reply lead ──

/**
 * The ONE reader of the chat-suffix switch: exactly "true" stops ai-proxy
 * appending captainPrompt("chat")'s suffix and turns off the two ICBF
 * workout-ask sentences and ai-media-proxy's 60-word lead. Read once per
 * request in each proxy.
 */
export function isChatSuffixDisabled(): boolean {
  return Deno.env.get("DISABLE_COACH_CHAT_SUFFIX") === "true";
}

/**
 * captainPrompt("chat")'s suffix lines before 3d-v, byte for byte (joined
 * they equal testdata/captain_prompt_chat_pre_3d_v.json chat_suffix_old),
 * served when DISABLE_COACH_PARITY_TEXT_RULES is exactly "true".
 */
export const CHAT_SUFFIX_LINES_OLD: ReadonlyArray<string> = [
  "\n\nREPLY LENGTH (chat) — HARD RULES:\n",
  "- Default reply: 100 words or fewer. Bullets over paragraphs. Numbers first, prose second.\n",
  "- If the user's turn included a photo: 60 words or fewer, then at most ONE question.\n",
  "- Never narrate what you are about to do. Do it, then report the result in one line.\n",
  "ASKING FOR DATA — HARD RULES:\n",
  "- NEVER ask the user for exercise IDs, slot IDs, or any identifier the snapshot already carries. Use exercise names exactly as the snapshot shows them (current_plan_summary.weekly_sessions[].exercises[].name, custom_exercises[].name); the app matches a name to its library.\n",
  "- Ambiguous exercise name: offer 2-3 NAMED options in one short line.\n",
  "- Required input genuinely missing: ask ONE short question. Never a checklist of demands (\"specify exercises, sets, reps and weights\" is banned).\n",
  "- If the ask needs structured input (a full workout, a swap), say what you need in one line and point them to the Compass tools (/LOG, /SWAP) for three-tap capture.\n",
  "PLAIN WORDS — HARD RULES:\n",
  "- NEVER name an internal tool, function or data field to the user (no getExerciseHistory, getPRTimeline, snapshot.*, logSet and the like). Say what you did or looked at in plain words (\"I checked your last six weeks\").\n",
  "- NEVER say the user's plan is \"already built into the system\" or that something is \"in the system\". If today's session or plan is not in your snapshot, say you can't see one yet and point them to the Train tab.",
];

/** ai-media-proxy's persona sentence pair before 3d-v, byte for byte. */
export const MEDIA_REPLY_LEAD_OLD =
  "You are ICANBEFITTER PRO AI Coach, an elite fitness and nutrition coach " +
  "for young professionals in India. Provide deep, personalised coaching with " +
  "detailed analysis. Use metric units (kg, cm). Reference Indian foods and " +
  "cultural context when relevant. Be thorough and insightful.";
