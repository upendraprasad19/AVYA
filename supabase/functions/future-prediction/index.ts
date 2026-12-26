import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient, SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2.39.3";
import { istDateStr } from "../_shared/ist_date.ts";
import { predictLift, predictStreakWeeks, predictWeight } from "./trend.ts";
import { adherenceOverFourWeeks, type AdherenceOptions } from "./adherence.ts";
import { buildDayMap, resolveDay } from "../_shared/exercise_day.ts";
import { liveSummaryRows, type SummaryRow } from "../_shared/live_exercise_rows.ts";
import { fetchAllPages } from "../_shared/paged_fetch.ts";

/**
 * A PR row that counts for a lift's kg trend (OI-538 Landing 4e-i-a): flagged, a weighted type (`weight_reps`,
 * `weighted_bodyweight`, or none: the app reads a missing type as `weight_reps`) and a weight above 0. The value is the
 * summary's `weight_kg` (the writer's max weight, equal to the app's `bestPerSetWeight`): a forecast input, never a
 * number shown.
 */
export function isLiftTrendPr(r: { is_pr?: unknown; logging_type?: unknown; weight_kg?: unknown }): boolean {
  const t = r.logging_type;
  const weightedType = t === null || t === undefined || t === "weight_reps" || t === "weighted_bodyweight";
  return r.is_pr === true && weightedType && typeof r.weight_kg === "number" && r.weight_kg > 0;
}

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

/**
 * Generate a local fallback prediction without AI (used for all users).
 * Real trend math where there's enough history; per-field static-formula
 * fallback otherwise — never all-or-nothing.
 */
export async function generateLocalPrediction(
  supabase: SupabaseClient,
  userId: string,
  profile: Record<string, unknown>,
  progress: Record<string, unknown>,
  opts: AdherenceOptions = {},
): Promise<Record<string, unknown>> {
  const currentWeight = (profile.current_weight_kg as number) ?? 70;
  const targetWeight = (profile.target_weight_kg as number) ?? currentWeight;
  const goal = (profile.primary_goal as string) ?? "general_fitness";
  const experience = (progress.detected_experience_level as string) ?? "beginner";
  const daysPerWeek = (profile.days_per_week as number) ?? 3;

  // Static formulas stay as the FALLBACK for each field individually —
  // never all-or-nothing.
  const weightFallback = Math.round((currentWeight + (targetWeight - currentWeight) * 0.3) * 10) / 10;
  const liftMultipliers: Record<string, Record<string, number>> = {
    beginner: { squat: 0.8, bench: 0.5, deadlift: 1.0 },
    intermediate: { squat: 1.2, bench: 0.8, deadlift: 1.5 },
    advanced: { squat: 1.5, bench: 1.1, deadlift: 1.8 },
  };
  const multipliers = liftMultipliers[experience] ?? liftMultipliers.beginner;
  const liftFallback = {
    squat: Math.round(currentWeight * multipliers.squat),
    bench: Math.round(currentWeight * multipliers.bench),
    deadlift: Math.round(currentWeight * multipliers.deadlift),
  };
  const streakFallback = Math.min(daysPerWeek >= 4 ? 10 : 8, 13);

  const since90 = istDateStr(new Date(Date.now() - 90 * 24 * 3600 * 1000));
  const { data: weightRows } = await supabase
    .from("weight_logs")
    .select("date, weight_kg")
    .eq("user_id", userId)
    .gte("date", since90)
    .order("date", { ascending: true });

  const predictedWeight = predictWeight(
    (weightRows ?? []).map((r: Record<string, unknown>) => ({
      date: r.date as string,
      weight_kg: r.weight_kg as number,
    })),
    weightFallback,
  );

  const dayMap = await buildDayMap();

  async function liftPrediction(matchSubstring: string, fallback: number): Promise<number> {
    // L1b (B1): read ALL of the user's live rows for the lift (no `is_pr`
    // filter), keep ONE per (user, day, exercise), THEN the PRs — a superseded
    // row's stale PR must not enter the trend. No lower bound (all history).
    const rows = await fetchAllPages<SummaryRow>(
      () =>
        supabase
          .from("workout_log_exercises")
          .select("id, user_id, workout_log_id, exercise_id, set_number, is_pr, completed_at, weight_kg, logging_type, deleted_at")
          .eq("user_id", userId)
          .is("deleted_at", null)
          .ilike("exercise_id", `%${matchSubstring}%`),
      { orderBy: "id", label: `future-prediction ${matchSubstring}` },
    );
    // The PR's DAY is its resolved workout day (an edited old log keeps its own date).
    // OI-538 Landing 4e-i-a: the flag fires for every logging type, so only a weighted lift's PR is a weight
    // (`isLiftTrendPr`); a reps, time or km PR never enters a kg trend.
    const prs = liveSummaryRows(rows, dayMap)
      .filter(isLiftTrendPr)
      .map((r) => ({ day: resolveDay(r, dayMap), weight_kg: r.weight_kg as number }))
      .filter((r): r is { day: string; weight_kg: number } => r.day !== null)
      .sort((a, b) => (a.day < b.day ? -1 : a.day > b.day ? 1 : 0));
    return predictLift(
      prs.map((r) => ({ completed_at: `${r.day}T00:00:00+05:30`, weight_kg: r.weight_kg })),
      fallback,
    );
  }

  const [squatKg, benchKg, deadliftKg] = await Promise.all([
    liftPrediction("squat", liftFallback.squat),
    liftPrediction("bench", liftFallback.bench),
    liftPrediction("deadlift", liftFallback.deadlift),
  ]);

  // 4-week adherence (OI-538 Landing 4b-i): the app's completion rule over the app's week rows
  // (`_shared/schedule_completion.ts`, the rank cron's function), IST, blank days counted as the app counts them.
  // History = the loaded rows hold a row whose status is not `rest` (an all-moved / dropped window is history with
  // rate 0, as before); no such row -> the flat fallback (a new user's empty schedule is not "0 % adherence"); a
  // failed read -> the fallback too (as the old -1.0 sentinel did).
  const adherenceRate = await adherenceOverFourWeeks(supabase, userId, opts);
  const predictedStreak = predictStreakWeeks(adherenceRate, streakFallback);

  const taglines: Record<string, string[]> = {
    build_muscle: [
      "Stronger than yesterday, every single day.",
      "Your muscles are waiting to grow — let's make it happen.",
    ],
    lose_fat: [
      "Every kg lost is a victory earned.",
      "Your transformation starts with today's workout.",
    ],
    general_fitness: [
      "Fitter, faster, stronger — that's your 90-day story.",
      "The best version of you is 90 days away.",
    ],
    strength: [
      "Prepare to surprise yourself with what you can lift.",
      "Heavy iron, strong mind — your future is powerful.",
    ],
  };

  const goalTaglines = taglines[goal] ?? taglines.general_fitness;
  const tagline = goalTaglines[Math.floor(Math.random() * goalTaglines.length)];

  return {
    predicted_weight_kg: predictedWeight,
    predicted_bf_pct: null,
    predicted_lifts: { squat_kg: squatKg, bench_kg: benchKg, deadlift_kg: deadliftKg },
    predicted_streak_weeks: predictedStreak,
    confidence: "medium",
    tagline,
    source: "local",
  };
}

serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (req.method !== "POST") {
    return new Response(JSON.stringify({ error: "Method not allowed" }), {
      status: 405,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }

  try {
    // Validate JWT
    const authHeader = req.headers.get("Authorization");
    if (!authHeader) {
      return new Response(
        JSON.stringify({ error: "Missing authorization header" }),
        {
          status: 401,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    const supabaseClient = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);
    const token = authHeader.replace("Bearer ", "");
    const {
      data: { user },
      error: authError,
    } = await supabaseClient.auth.getUser(token);

    if (authError || !user) {
      return new Response(
        JSON.stringify({ error: "Invalid or expired token" }),
        {
          status: 401,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    const userId = user.id;

    // Parse request body
    let trigger: "onboarding" | "monthly" = "onboarding";
    try {
      const body = await req.json();
      if (body?.trigger === "monthly") trigger = "monthly";
    } catch {
      // Default to onboarding trigger
    }

    // For monthly predictions, verify PRO subscription
    if (trigger === "monthly") {
      const { data: subscription, error: subError } = await supabaseClient
        .from("subscriptions")
        .select("status, end_date")
        .eq("user_id", userId)
        .eq("status", "active")
        .gt("end_date", new Date().toISOString())
        .order("end_date", { ascending: false })
        .limit(1)
        .single();

      if (subError || !subscription) {
        return new Response(
          JSON.stringify({
            error: "PRO subscription required for monthly predictions",
            code: "NOT_PRO",
          }),
          {
            status: 403,
            headers: { ...corsHeaders, "Content-Type": "application/json" },
          },
        );
      }
    }

    // Check if user already has a recent prediction (within 30 days for monthly)
    if (trigger === "monthly") {
      // audit-2026-05-11 H-6 — 30-day re-prediction window now
      // IST-anchored so the monthly cycle aligns with the user's
      // calendar instead of UTC's.
      const thirtyDaysAgo = new Date();
      thirtyDaysAgo.setDate(thirtyDaysAgo.getDate() - 30);
      const cutoffStr = istDateStr(thirtyDaysAgo);

      const { data: recentPrediction } = await supabaseClient
        .from("user_daily_snapshots")
        .select("snapshot_json")
        .eq("user_id", userId)
        .gte("snapshot_date", cutoffStr)
        .not("snapshot_json->future_prediction", "is", null)
        .order("snapshot_date", { ascending: false })
        .limit(1)
        .single();

      if (recentPrediction?.snapshot_json?.future_prediction) {
        return new Response(
          JSON.stringify({
            status: "existing",
            prediction: recentPrediction.snapshot_json.future_prediction,
            message: "Recent prediction still active (generated within 30 days)",
          }),
          {
            status: 200,
            headers: { ...corsHeaders, "Content-Type": "application/json" },
          },
        );
      }
    }

    // Fetch user_profile
    const { data: profileData, error: profileError } = await supabaseClient
      .from("user_profile")
      .select("*")
      .eq("user_id", userId)
      .single();

    if (profileError || !profileData) {
      return new Response(
        JSON.stringify({ error: "User profile not found. Complete onboarding first." }),
        {
          status: 404,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    // Fetch user_progress
    const { data: progressData } = await supabaseClient
      .from("user_progress")
      .select("*")
      .eq("user_id", userId)
      .single();

    const progress = progressData ?? {
      total_workouts_done: 0,
      current_streak_weeks: 0,
      detected_experience_level: "beginner",
      current_phase: 1,
    };

    const prediction = await generateLocalPrediction(
      supabaseClient,
      userId,
      profileData as Record<string, unknown>,
      progress as Record<string, unknown>,
    );

    // Add metadata
    prediction.generated_at = new Date().toISOString();
    prediction.trigger = trigger;
    prediction.prediction_horizon_days = 90;

    // Store prediction in user_daily_snapshots — IST-anchored to
    // match daily-snapshot writer + ai-proxy reader semantics
    // (audit-2026-05-11 H-6).
    const todayStr = istDateStr();

    const { data: existingSnapshot } = await supabaseClient
      .from("user_daily_snapshots")
      .select("id, snapshot_json")
      .eq("user_id", userId)
      .eq("snapshot_date", todayStr)
      .single();

    const updatedJson = {
      ...(existingSnapshot?.snapshot_json ?? {}),
      future_prediction: prediction,
    };

    const { error: upsertError } = await supabaseClient
      .from("user_daily_snapshots")
      .upsert(
        {
          user_id: userId,
          snapshot_date: todayStr,
          snapshot_json: updatedJson,
          created_at: new Date().toISOString(),
        },
        { onConflict: "user_id,snapshot_date" },
      );

    if (upsertError) {
      console.error("Failed to store prediction:", upsertError);
      // Still return the prediction even if storage fails
    }

    return new Response(
      JSON.stringify({
        status: "success",
        prediction,
      }),
      {
        status: 200,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  } catch (err) {
    // Sanitised 5xx: never leak raw exception / upstream provider text.
    const requestId = crypto.randomUUID().split("-")[0];
    console.error(`[future-prediction] request_id=${requestId}`, err);
    return new Response(
      JSON.stringify({ error: "Internal server error", request_id: requestId }),
      {
        status: 500,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  }
});
