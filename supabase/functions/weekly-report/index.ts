import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.39.3";
import { geminiChat, labelForModel, MODEL_PRO } from "../_shared/gemini.ts";
import { freeAiEnded } from "../_shared/ai_access.ts";
import { weeklyReportDenied } from "../_shared/ai_ended.ts";
import { reportGeminiExhaustion } from "../_shared/gemini_failure_alert.ts";
import {
  captainManual, dietStrategyManualRulesOff, foodTypeManualRulesOff,
} from "../_shared/captain_manual.ts";
import { weeklyReportDietStrategyLine } from "../_shared/diet_strategies.ts";
import { dietPreferenceLine } from "../_shared/food_types.ts";
import { istDateStr } from "../_shared/ist_date.ts";
import { buildDayMap, istDatesEnding, istDateWindow } from "../_shared/exercise_day.ts";
import { type Adherence, anchorKeyOf, workoutAdherence } from "../_shared/adherence.ts";
import { readAdherenceInputs } from "../_shared/adherence_reads.ts";
import type { SummaryRow } from "../_shared/live_exercise_rows.ts";
import { fetchWleWindow } from "../_shared/wle_window_read.ts";
import { weekWorkoutRows } from "./week_rows.ts";
import { reportWeekLineFor } from "../_shared/hold_week.ts";
import { weeklyNutritionBlock, weeklyNutritionReadsOf } from "./nutrition_block.ts";
import { loadActiveLibrary, loadPlateauScan } from "../_shared/plateau_scan.ts";
import { plateauToneLine, toneInstructionFor } from "./plateau_tone.ts";
import { readWeekWeights, weeklyWeightLine } from "./weight_block.ts";
import {
  adherencePctForTone, NOT_SET_TEXT, progressLines, storedNumberText, storedWordText, weekAdherenceText,
  weekWorkoutLines, workoutSummaryOf,
} from "./week_facts.ts";
import { briefHeadline, weekBeforeLine, withOwnLines } from "./own_lines.ts";
import { proteinBeforeText, sessionsBeforeText, weekReads } from "./week_before.ts";
import {
  asAuthoredPrompt, sanitizeIdentifier
} from "../_shared/sanitize_for_prompt.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

// 2026-10-01 · The weekly report runs on MODEL_PRO (gemini-3.1-flash-lite since
// the Gemini 3.x migration; the 2.5 slugs 404 on the new key) with `thinking:
// "on"`. It is the ONLY surface that turns thinking on — runs at most once per
// week per user. The persisted `model_used` is the RAW slug that answered
// (`modelUsed ?? PRO_MODEL_LABEL` below); PRO_MODEL_LABEL is only the fallback.
const PRO_MODEL_LABEL = labelForModel(MODEL_PRO);

// ── OI-162 slice 3a — the free first-report gate reads a LEDGER, not a log ──
//
// It used to count rows in `ai_coach_interactions` with channel='weekly_report'
// and no date bound. Those rows are non-`app_event`, so `rolling-context`
// summarises and DELETES all but the newest 10 once a user passes 50 — and a
// LIFETIME quota has no window to survive deletion on. The one free report
// silently regenerated. `usage_counters` is not pruned by anything.
const WEEKLY_REPORT_FREE_QUOTA_KEY = "weekly_report_free";
const WEEKLY_REPORT_FREE_LIMIT = 1;

// The lifetime sentinel: `'epoch'::timestamptz` === 1970-01-01T00:00:00+00.
// `cleanup_usage_counters()`'s predicate is TWO-SIDED — `window_start <>
// 'epoch' AND window_start < now() - interval '7 days'` — so an epoch row is
// excluded from retention by the FIRST conjunct, permanently. Dropping that
// conjunct would recreate the original bug inside the new table.
const LIFETIME_WINDOW = "1970-01-01T00:00:00+00:00";

function jsonResponse(body: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

/** The model gave no report: the app asks to try again, and the callers store and count nothing. */
function emptyAnswer(): Response {
  return jsonResponse({ error: "Empty response from AI. Please try again." }, 502);
}

serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (req.method !== "POST") {
    return jsonResponse({ error: "Method not allowed" }, 405);
  }

  try {
    // ── Auth ────────────────────────────────────────────────────
    const authHeader = req.headers.get("Authorization");
    if (!authHeader) {
      return jsonResponse({ error: "Missing authorization header" }, 401);
    }

    const supabase = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);
    const token = authHeader.replace("Bearer ", "");
    const {
      data: { user },
      error: authError,
    } = await supabase.auth.getUser(token);

    if (authError || !user) {
      return jsonResponse({ error: "Invalid or expired token" }, 401);
    }

    const userId = user.id;

    // ── Parse body ─────────────────────────────────────────────
    const body = await req.json();
    const requestUserId = body.user_id as string | undefined;

    // Allow passing user_id in body for server-to-server calls,
    // but always fall back to the authenticated user.
    const targetUserId = requestUserId || userId;

    // Ensure the user can only request their own report
    if (targetUserId !== userId) {
      return jsonResponse({ error: "Forbidden: user_id mismatch" }, 403);
    }

    // ── Verify PRO subscription ────────────────────────────────
    const { data: subscription, error: subError } = await supabase
      .from("subscriptions")
      .select("status, end_date")
      .eq("user_id", targetUserId)
      .eq("status", "active")
      .gt("end_date", new Date().toISOString())
      .order("end_date", { ascending: false })
      .limit(1)
      .maybeSingle();

    // Allow first free report (check if user has ever generated one).
    //
    // audit-2026-09-02 CODE-8 — FAIL CLOSED on a query error. `count` is null
    // when the query fails, and `(null ?? 0) === 0` made isFirstReport TRUE, so
    // any transient PostgREST failure granted an unbounded thinking-on Gemini
    // report to a free user. The sibling subscription query above already
    // destructures its error (`subError`); this one did not — same function,
    // mirror not applied. Related: c8f229 (verify-payment fail-open guard).
    // OI-162 slice 3a. ADVISORY read of the durable ledger.
    //
    // ⚠ `.maybeSingle()`, NEVER `.single()`. This has THREE outcomes, not the
    // two the old `count: "exact"` read had, and the third is the one that
    // matters: a count query returns `count: 0` for "no rows", but a
    // value-select returns `data: null, error: null` — a SUCCESSFUL read of a
    // row that is not there. `.single()` would instead throw PGRST116 and
    // arrive here as an error, which the fail-closed rule below turns into a
    // refusal. Every user is in the absent state at cutover (`usage_counters`
    // holds no `weekly_report_free` rows), so conflating absent with
    // unreadable would refuse EVERY first-time free user, permanently.
    const { data: freeReportQuota, error: previousReportError } =
      await supabase
        .from("usage_counters")
        .select("used")
        .eq("user_id", targetUserId)
        .eq("quota_key", WEEKLY_REPORT_FREE_QUOTA_KEY)
        .eq("window_start", LIFETIME_WINDOW)
        .maybeSingle();

    if (previousReportError) {
      console.error(
        `[weekly-report] previous-report count failed for user=${targetUserId}` +
          ` — failing closed (treating as NOT first report):`,
        previousReportError.message,
      );
    }

    // A failed count DENIES rather than grants. Compound case, stated because
    // it is a real cost: if the subscription query ALSO failed, a genuine PRO
    // user gets 403 NOT_PRO. That is the intended trade — a denied report is
    // recoverable, an unbounded thinking-on Gemini call is not — and the log above
    // is what makes such a 403 attributable rather than mysterious.
    // The three outcomes, spelled out because getting the third wrong locks
    // out every free user:
    //   populated error -> FAIL CLOSED, deny (unchanged behaviour)
    //   row present     -> `used >= 1`, the one free report is already spent
    //   row ABSENT      -> a legitimate `used = 0`. GRANT.
    const isFirstReport = previousReportError
      ? false
      : (freeReportQuota?.used ?? 0) === 0;
    const hasPro = subscription && !subError;

    // The one free report goes with the free weeks of AI.
    const ended = !hasPro && isFirstReport && await freeAiEnded(supabase, targetUserId);
    if (weeklyReportDenied(Boolean(hasPro), isFirstReport, ended)) {
      return jsonResponse(
        {
          error: "PRO subscription required for ongoing weekly reports",
          code: "NOT_PRO",
        },
        403,
      );
    }

    // ── Gather last 7 days of data ─────────────────────────────
    // audit-2026-05-11 H-9 — IST-anchored 7-day window: the 7 IST dates
    // ending today (not Mon-Sun, not UTC).
    const now = new Date();
    // L1b (B3): exactly 7 IST dates ending today (was 8) — the SAME window
    // for the nutrition, exercise and workout-summary reads so the report's
    // days line up.
    const weekDates = istDatesEnding(7, now);
    const sevenDaysAgoStr = weekDates[0];
    const todayStr = weekDates[weekDates.length - 1];
    // OI-592 (rule 25): the adherence reads of the coach tool and the app's rule, started here so they run beside
    // the reads below; never rejects, `null` = unavailable.
    // AS6b-3: this read and the nutrition read ask for 14 dates, for the 7 days before. Both rules take only the
    // dates they are asked about, so the window's own numbers do not move.
    const reads = weekReads(now);
    const adherenceP = readAdherenceInputs(supabase, targetUserId, reads.from, todayStr, reads.days, {
      label: "weekly-report",
      deadlineMs: 10000,
    });
    const dayMap = await buildDayMap(now);

    // 1. Nutrition logs for the past 7 days
    const { data: nutritionLogs, error: nutritionError } = await supabase
      .from("nutrition_logs")
      .select(
        // OI-538 4c: every field the app's restore reads (id, rev, entries), so the day totals are the app's.
        "id, date, rev, meal_type, entries, total_calories, total_protein, total_carbs, total_fat, total_fiber",
      )
      .eq("user_id", targetUserId)
      .gte("date", reads.from)
      .lte("date", todayStr)
      .order("date", { ascending: true });

    if (nutritionError) {
      console.error("Nutrition query error:", nutritionError);
    }

    // 2. User profile for targets. daily_calories/protein_grams/carbs_grams/
    // fat_grams are the canonical stored macro targets (the SoT the Nutrition /
    // Profile / Diet-Plan screens show) — fix 2026-06-02 macro-mismatch: read
    // these instead of recomputing a divergent target server-side.
    // Diet plan Unit 3b-3 B-pass (seat A finding 2): the prompt carries the
    // strategy line only while DISABLE_DIET_STRATEGY_MANUAL_RULES is not
    // exactly "true" (read once here); switched off, the prompt is the
    // pre-3b-3 one. diet_strategy is selected either way (migration 179 is
    // live; a conditional select string defeats supabase-js row typing).
    const dietStrategyOn = !dietStrategyManualRulesOff();
    const { data: userProfile, error: profileError } = await supabase
      .from("user_profile")
      .select(
        "current_weight_kg, target_weight_kg, primary_goal, fitness_experience, days_per_week, activity_level, diet_preference, bmr, tdee, daily_calories, protein_grams, carbs_grams, fat_grams, target_history, onboarding_completed_at, diet_strategy",
      )
      .eq("user_id", targetUserId)
      .single();

    if (profileError) {
      console.error("Profile query error:", profileError);
    }

    // 3. User progress
    // OI-592: no row is "not set" (maybeSingle), a failed read is "unavailable"; neither prints a default.
    const { data: userProgress, error: progressError } = await supabase
      .from("user_progress")
      .select("current_phase, current_week, current_streak_weeks, total_workouts_done")
      .eq("user_id", targetUserId)
      .maybeSingle();
    if (progressError) {
      console.error("Progress query error:", progressError);
    }
    const profileFailed = profileError != null;
    const progressFailed = progressError != null;

    // 3b. Unit 3D-a (FOB-4): a Phase-I user in a hold week TODAY (as the app shows it, `holdOrdinalForDate(today)`)
    // reads the hold, not the clamped "Current week: 4". Fails closed: no progress row, a phase other than exactly 1
    // or a failed read keeps today's line (`fetchHoldOrdinals` never throws).
    const weekLine = await reportWeekLineFor(supabase, targetUserId, userProgress, todayStr);

    // 4a. Exercise-level data from workout_log_exercises (per-set granular data)
    // workout_logs now stores summary rows; exercise details are in workout_log_exercises.
    // Selected by workout_log_id (UUID v5 of each window date), NOT by
    // completed_at (the write time); one live row per exercise-day.
    let exerciseRaw: SummaryRow[] = [];
    let exerciseError: { message?: string } | null = null;
    let exerciseTruncated = false;
    try {
      const wle = await fetchWleWindow<SummaryRow>((ids, withCount) =>
        supabase
          .from("workout_log_exercises")
          .select(
            "id, user_id, workout_log_id, exercise_id, exercise_name, set_number, reps, weight_kg, duration_seconds, is_pr, completed_at, deleted_at",
            withCount ? { count: "exact" } : undefined,
          )
          .eq("user_id", targetUserId)
          .in("workout_log_id", ids)
          .is("deleted_at", null), weekDates, { maxPages: 5, label: "weekly-report:wle" });
      exerciseRaw = wle.rows;
      exerciseTruncated = wle.truncated;
    } catch (e) {
      exerciseError = { message: String(e) };
    }

    if (exerciseError) {
      console.error("Exercise logs query error:", exerciseError);
    }

    // 4b. Workout-level summary from workout_logs (duration, rpe, workout_name)
    const { data: workoutSummaries, error: summaryError } = await supabase
      .from("workout_logs")
      .select("date, workout_name, duration_seconds, rpe")
      .eq("user_id", targetUserId)
      .gte("date", sevenDaysAgoStr)
      .lte("date", todayStr)
      .order("date", { ascending: true });

    if (summaryError) {
      console.error("Workout summary query error:", summaryError);
    }

    // Merge into unified workoutLogs format for downstream code.
    // Each row is a per-exercise SUMMARY (not per-set). set_number = total sets for that exercise.
    // Summary logs provide: date, duration_seconds, rpe
    const workoutLogs: Array<Record<string, unknown>> = weekWorkoutRows(
      exerciseRaw,
      dayMap,
      weekDates,
    ) as unknown as Array<Record<string, unknown>>;

    // Attach RPE from workout summaries to the first exercise entry of each date
    const rpeByDate: Record<string, number | null> = {};
    for (const ws of workoutSummaries ?? []) {
      const d = (ws as Record<string, unknown>).date as string;
      const rpe = (ws as Record<string, unknown>).rpe as number | null;
      if (rpe && !rpeByDate[d]) rpeByDate[d] = rpe;
    }
    for (const wl of workoutLogs) {
      const d = wl.date as string;
      if (rpeByDate[d] && wl.rpe === null) {
        wl.rpe = rpeByDate[d];
      }
    }

    // OI-592: a failed or page-cut exercise read means the week's rows are not all here; the report says so and
    // sends no workout tiles (never a week of zeros). The summary read (RPE only) is another read.
    const exerciseUnavailable = exerciseError !== null || exerciseTruncated;

    // 5. Weight (OI-538 4e-ii-a2-i): the window's weigh-ins and the last one before it, by the app's rule
    //    (weight_block.ts); a failed read is "unavailable", never an empty week.
    const weekWeights = await readWeekWeights(supabase, targetUserId, sevenDaysAgoStr, todayStr);

    // ── Nutrition (OI-538 Landing 4c, founder decision 3) ───────
    // The app's own rule over the app's own day totals: weeklyNutritionBlock (nutrition_block.ts). A failed read is
    // "unavailable", no target is "not set", no judged day is null: never a fallback, never 0.
    const nutritionReads =
      weeklyNutritionReadsOf({ data: nutritionLogs, error: nutritionError }, { data: userProfile, error: profileError });
    const proteinBefore = proteinBeforeText(nutritionReads, now);
    const nutrition = weeklyNutritionBlock(nutritionReads, weekDates, todayStr);

    // ── Aggregate workout data ─────────────────────────────────
    const workouts = workoutLogs ?? [];
    const workoutDays = new Set(workouts.map((w: Record<string, unknown>) => w.date)).size;
    const totalSets = workouts.reduce(
      (sum: number, w: Record<string, unknown>) => sum + ((w.sets_completed as number) || 0),
      0,
    );
    const prs = workouts.filter((w: Record<string, unknown>) => w.is_pr === true);
    // Guard zero denominator: RPE is workout-level and currently never written
    // by the Flutter app, so all values are null. Avoid NaN.
    const rpeEntries = workouts.filter(
      (w: Record<string, unknown>) => w.rpe != null && (w.rpe as number) > 0,
    );
    const avgRpe =
      rpeEntries.length > 0
        ? (
            rpeEntries.reduce(
              (sum: number, w: Record<string, unknown>) => sum + (w.rpe as number),
              0,
            ) / rpeEntries.length
          ).toFixed(1)
        : "N/A";


    // ── Weight trend (the app's rule, weight_block.ts) ──────────
    const weightChange = weeklyWeightLine({ ...weekWeights, from: sevenDaysAgoStr, to: todayStr });

    // ── Build AI prompt ────────────────────────────────────────
    // Determine adherence for tone scaling
    // OI-592 (rule 25): the app's adherence over these 7 IST dates (`workoutAdherence`), from the same reads the
    // coach tool uses. A failed read, a failed profile read (the anchor) or a throw = unavailable (null).
    const adherenceInputs = await adherenceP;
    let adherence: Adherence | null = null;
    let anchor: string | null = null;
    if (adherenceInputs !== null && !profileFailed) {
      try {
        anchor = anchorKeyOf(userProfile?.onboarding_completed_at ?? null, adherenceInputs.earliestLogDate);
        adherence = workoutAdherence(adherenceInputs.rows, anchor, sevenDaysAgoStr, todayStr, adherenceInputs.cloud);
      } catch (e) {
        console.error(`[weekly-report] adherence fold failed: ${e instanceof Error ? e.name : "error"}`);
        adherence = null;
      }
    }
    // AS6b-3: after the fold above, so that nothing here can cost this window's own number. Neither text can throw.
    const sessionsBefore = sessionsBeforeText(adherenceInputs, adherence, anchor, now);
    const adherencePct = adherencePctForTone(adherence);
    const weekFacts = {
      unavailable: exerciseUnavailable,
      daysTrained: workoutDays,
      totalSets,
      prNames: prs.map((p: Record<string, unknown>) => String(p.exercise_name)),
      avgRpe,
    };

    // Determine if user earned a rank promotion this week
    const weekStart = sevenDaysAgoStr;
    const { data: rankPromoThisWeek } = await supabase
      .from("ai_coach_interactions")
      .select("id")
      .eq("user_id", targetUserId)
      .eq("channel", "promotion_ceremony")
      .gte("created_at", istDateWindow([weekStart]).start)
      .limit(1)
      .maybeSingle();
    const hadRankPromotion = rankPromoThisWeek != null;

    // Pick tone register for the briefing. The plateau is the app's (OI-538 Landing 4d-ii, diagnose 7b3e9d): a flat
    // compound lift from the server port of the app's scan, with its own reads, run only when the tone can use it. An
    // unavailable scan is never STRATEGIC.
    const toneInstruction = await toneInstructionFor({
      hadRankPromotion,
      adherencePct,
      plateauTone: async () => {
        const plateauScan = await loadPlateauScan(supabase, targetUserId, todayStr, await loadActiveLibrary(supabase));
        if (plateauScan.status === "unavailable") {
          console.warn(`[weekly-report] plateau scan unavailable: ${plateauScan.reason}`);
        }
        return plateauToneLine(plateauScan);
      },
    });

    const systemPrompt = `${captainManual()}

You are delivering the SUNDAY STRATEGIC BRIEF — the user's weekly briefing.
This is a mission debrief and forward order, not a cheerleading session.

RESPONSE FORMAT (plain text, no markdown headings, no bullet symbols — use em-dash where lists are needed):

No header line: a headline with the date is added above your text. Begin with the verdict.

1. LAST WEEK VERDICT (3-4 lines):
   — Sessions: the Planned sessions completed line, as written. [One-word verdict: Solid / Acceptable / Below standard / Absent; when none were planned or it is unavailable, give no verdict and say so]
   — Volume: the Total sets completed line, as written (the user data holds no earlier week of sets to compare with)
   — Top lift: best exercise result this week (exercise name, weight, reps)
   — Nutrition: protein average vs target. Mention fiber if relevant.
2. THIS WEEK MISSION (3-4 lines):
   — Sessions scheduled: the Plan days per week line, as written (when it says not set, say so)
   — Risk factors: only a pattern the user data below shows (planned sessions missed, a nutrition gap, a weight trend against the goal); none shown, say none
   — One specific focus point for the coming week
3. CLOSING: one of — "Carry on." / "Eyes on the numbers." — match to tone

${toneInstruction}

HARD RULES:
- No exclamation marks. Period.
- No cheap praise ("great job", "amazing", "you crushed it").
- No performative empathy ("I know it's been tough").
- Every number you cite must come from the user data injected below. If a data point is missing, say "no data" — do not invent.
- Total output: 8-12 lines. Tight. The user reads this in 30 seconds, not 3 minutes.
- DO NOT wrap in JSON. DO NOT use markdown. Plain briefing text only.`;

    // NOTE: The downstream JSON parse + report struct is preserved for
    // backwards compatibility with the client. Gemini is instructed to return
    // plain text above, so the JSON parse will fall through to the fallback
    // struct. The full brief text is stored in "summary"; legacy bullet fields
    // (top_wins / areas_to_improve / recommendations) are empty arrays.
    // Client renders summary as a full multi-line text block (C4 follow-up done).

    // Empty for Balanced, for a caller without PRO, and with the switch off.
    const dietStrategyLine = dietStrategyOn
      ? weeklyReportDietStrategyLine(userProfile?.diet_strategy, Boolean(hasPro))
      : "";

    const userMessage = `Generate my weekly nutrition and fitness report based on this data:

**USER PROFILE:**
- Current weight: ${storedNumberText(userProfile?.current_weight_kg, "kg", profileFailed)}
- Target weight: ${storedNumberText(userProfile?.target_weight_kg, "kg", profileFailed)}
- Goal: ${
      storedWordText(userProfile?.primary_goal, profileFailed, (g) =>
        sanitizeIdentifier(g.replace(/_/g, " "), { fallback: NOT_SET_TEXT }))
    }
- Experience: ${
      sanitizeIdentifier(userProfile?.fitness_experience as string | null, {
        fallback: "unknown",
      })
    }
- Activity level: ${
      storedWordText(userProfile?.activity_level, profileFailed, (v) =>
        sanitizeIdentifier(v, { fallback: NOT_SET_TEXT }))
    }
- Diet preference: ${
      // Diet plan Unit 2b: a closed label set (Veg, Non-veg, Eggetarian,
      // Pescatarian, Vegan) from _shared/food_types.ts, never the raw stored
      // string; null reads as the default, Non-veg. With
      // DISABLE_FOOD_TYPE_MANUAL_RULES exactly "true" the pre-2b line returns.
      // OI-47 (that path): `diet_preference` was one of the fields
      // daily-snapshot's AI extraction WROTE from conversation text, so text
      // a user typed could reach the report through the stored profile.
      foodTypeManualRulesOff()
        ? sanitizeIdentifier(userProfile?.diet_preference as string | null, {
          fallback: "no preference",
        })
        : dietPreferenceLine(userProfile?.diet_preference)
    }
- TDEE: ${storedNumberText(userProfile?.tdee, "kcal", profileFailed)}
- Daily calorie target: ${nutrition.calorieTargetText}
- Daily protein target: ${nutrition.proteinTargetText}${dietStrategyLine ? `\n${dietStrategyLine}` : ""}

${nutrition.weekSection}

**THIS WEEK'S WORKOUTS:**
${weekWorkoutLines(weekFacts).join("\n")}
- Planned sessions completed: ${weekAdherenceText(adherence)}
- Plan days per week: ${storedNumberText(userProfile?.days_per_week, "", profileFailed)}

**WEIGHT TREND:**
- ${weightChange}

**PROGRESS:**
${progressLines(userProgress, progressFailed, weekLine).join("\n")}`;

    // ── Call MODEL_PRO with thinking ON (MODEL_FALLBACK on 5xx/429/404) ──
    // jsonMode: false — Captain Brief returns plain text, not JSON.
    // The JSON parse below will fall through to fallback, which places
    // the full brief in report.summary (correct client behaviour).
    const { content: aiContent, modelUsed, tokensUsed, lastError, attemptStatuses } = await geminiChat({
      model: MODEL_PRO,
      systemPrompt,
      userPrompt: asAuthoredPrompt(userMessage),
      // Thought tokens count against maxOutputTokens (~135 at `low` in the
      // probe, up to ~850 at `high`): 1500 left too little headroom for the
      // visible report once thinking is on, so the cap is 4096.
      thinking: "on",
      maxTokens: 4096,
      temperature: 0.7,
      timeoutMs: 40_000,
      jsonMode: false,
      // f7a2c9 — no other retry on this path. Safe despite the 40s base
      // timeout: geminiChat's own retryDeadlineMs (20s) is checked BETWEEN
      // passes, not within one, so on this single-report-per-week endpoint
      // the added worst-case latency is bounded, not multiplicative with
      // timeoutMs (confirmed in plan review round 2).
      retries: 2,
    });

    if (!aiContent) {
      // OI-238 (sibling of A5/OI-226 — the same gap, on the 5 Gemini-calling
      // functions that fix didn't cover): reuse the SAME dedup source as
      // ai-proxy/tool-loop.ts ("ai_proxy_gemini_exhausted") since this is a
      // live, user-invoked request sharing the same GEMINI_API_KEY/quota as
      // chat + nutrition — a real outage should page the founder ONCE, not
      // once per surface. `endpoint: "weekly_report"` keeps this call site
      // distinguishable in the alert summary/context_json.
      await reportGeminiExhaustion(
        supabase,
        "ai_proxy_gemini_exhausted",
        lastError ?? null,
        "weekly_report",
        undefined,
        attemptStatuses,
      );
      return emptyAnswer();
    }

    // ── Parse AI response as JSON ──────────────────────────────
    let report: {
      summary: string;
      compliance_percent: number | null;
      top_wins: string[];
      areas_to_improve: string[];
      recommendations: string[];
    };

    try {
      // Strip markdown code fences if present
      let cleaned = aiContent.trim();
      if (cleaned.startsWith("```json")) {
        cleaned = cleaned.slice(7);
      } else if (cleaned.startsWith("```")) {
        cleaned = cleaned.slice(3);
      }
      if (cleaned.endsWith("```")) {
        cleaned = cleaned.slice(0, -3);
      }
      cleaned = cleaned.trim();

      report = JSON.parse(cleaned);
    } catch {
      // If AI didn't return valid JSON, the new C4 plain-text brief path
      // lands here by design. Store the full brief text in summary — do not
      // truncate. Legacy bullet fields are left empty so the client can
      // detect the new format (non-empty summary + empty lists).
      console.error(
        "AI response is plain text (new brief format) — using fallback struct",
      );
      report = {
        summary: aiContent.trim(),
        compliance_percent: nutrition.compliancePercent,
        top_wins: [],
        areas_to_improve: [],
        recommendations: [],
      };
    }

    // ── Override compliance_percent with computed value if AI hallucinated ──
    report.compliance_percent = nutrition.compliancePercent;

    // The headline and the 7 days before are the code's own words (own_lines.ts says why).
    report.summary = withOwnLines(report.summary, briefHeadline(now), weekBeforeLine(sessionsBefore, proteinBefore, now));
    // An answer with no report in it is an empty one: not stored, and the free report is not used up.
    if (report.summary === "") {
      console.error("[weekly-report] the answer held no report: nothing stored");
      return emptyAnswer();
    }

    // ── Log interaction ────────────────────────────────────────
    const { data: snapshotData } = await supabase
      .from("user_daily_snapshots")
      .select("id")
      .eq("user_id", targetUserId)
      .order("snapshot_date", { ascending: false })
      .limit(1)
      .maybeSingle();

    // ⚠ CORRECTED by OI-162 slice 3a. This comment used to read "this insert is
    // the SOLE writer for the `previousReportCount` reader above" — true until
    // the gate moved onto `usage_counters`, and false now. **The insert no
    // longer feeds the gate at all**; `consume_quota` below is the ledger's
    // only writer. Left as a correction rather than deleted, because the
    // original wiring is exactly what a future reader would otherwise assume.
    //
    // What this insert IS still the sole writer of, and why it must never
    // become conditional: the persisted copy of the report. `ai_response` here
    // is the only server-side record of the generated text
    // (`reports_screen.dart:47` caches one latest report, not a list), and
    // `sync_coach.dart:178-181` restores `ai_coach_interactions` with NO
    // channel filter, so this row is also what a reinstall pulls back.
    //
    // audit-2026-09-02 CODE-8 (writer half): supabase-js RESOLVES (never
    // rejects) on a PostgREST error, so the outer catch cannot see it — which
    // is why the failure is logged explicitly below rather than thrown.
    const { error: reportLogError } = await supabase
      .from("ai_coach_interactions")
      .insert({
        user_id: targetUserId,
        snapshot_id: snapshotData?.id ?? null,
        channel: "weekly_report",
        user_message:
          `Weekly report request for ${sevenDaysAgoStr} to ${todayStr}`,
        ai_response: JSON.stringify(report),
        model_used: modelUsed ?? PRO_MODEL_LABEL,
        tokens_used: tokensUsed,
        created_at: new Date().toISOString(),
      });

    if (reportLogError) {
      // ⚠ MESSAGE CORRECTED by OI-162 slice 3a (B-pass 4d7054d4). It used to
      // say "the first-free-report gate stays open until this is fixed" — true
      // while the gate COUNTED these rows, false now that it reads the ledger.
      // A failed insert no longer holds the gate open; it loses the only
      // persisted copy of the report.
      console.error(
        `[weekly-report] report-log insert FAILED for user=${targetUserId}` +
          ` — the report was generated but NOT persisted, so it is absent from` +
          ` restore and from history. The quota is deliberately NOT consumed` +
          ` below in this case:`,
        reportLogError.message,
      );
    }

    // ── OI-162 slice 3a — consume the ledger unit ────────────────────────────
    //
    // ORDER IS LOAD-BEARING: this runs AFTER the insert above, never before.
    // There is no transaction spanning the two (they are separate PostgREST
    // calls), so one can fail alone, and the two orderings are not equally
    // harmful. Consume-then-insert-fails permanently burns a LIFETIME unit AND
    // loses the row — and that row is the only persisted copy of the report
    // (`reports_screen.dart:47` caches one, `sync_coach.dart` restores every
    // channel unfiltered). Insert-then-consume-fails merely under-counts, which
    // is recoverable and leaves the user with what they were given.
    //
    // PRO DOES NOT CONSUME. `:118` never refuses PRO, so this key meters the
    // FREE tier only — and `reports_screen.dart` fires a report on every screen
    // open, so consuming unconditionally would burn a PRO user's key on their
    // first visit and return -1 forever after. Same exemption-before-consume
    // shape as `enforce_chat_app_daily_limit` (migration 129). Consequence,
    // stated because it is real: the ledger freezes while PRO, so a downgrade
    // resumes from the pre-upgrade value.
    // ⚠ GATED ON THE INSERT HAVING SUCCEEDED (B-pass 4d7054d4, finding 5).
    // Ordering alone was not enough. Running the insert first protects against
    // consume-then-insert-fails — but an insert that fails and a consume that
    // succeeds reaches the SAME end state by another route: a LIFETIME unit
    // burned and the only copy of the report lost. `!reportLogError` closes it.
    // Skipping the consume here under-counts, which is the recoverable
    // direction and the one this design chooses everywhere else.
    if (!hasPro && !reportLogError) {
      const { data: consumedCount, error: consumeError } = await supabase.rpc(
        "consume_quota",
        {
          p_user_id: targetUserId,
          p_quota_key: WEEKLY_REPORT_FREE_QUOTA_KEY,
          p_window_start: LIFETIME_WINDOW,
          p_limit: WEEKLY_REPORT_FREE_LIMIT,
        },
      );

      // ⚠ `-1` IS NOT AN ERROR. consume_quota returns it on exhaustion with no
      // `error` field (migration 128) — a successful RPC. Logging it as a
      // failure would fire on every ordinary second attempt and drown the real
      // under-counts this line exists to surface.
      if (consumeError) {
        console.error(
          `[weekly-report] consume_quota FAILED for user=${targetUserId}` +
            ` — the report was delivered but the ledger did not move,` +
            ` so this user's free report is under-counted:`,
          consumeError.message,
        );
      } else if (consumedCount === -1) {
        console.warn(
          `[weekly-report] free report delivered to user=${targetUserId}` +
            ` while the quota was already exhausted — a concurrent` +
            ` first-ever request won the race past the advisory gate.`,
        );
      }
    }

    // ── Return structured report ───────────────────────────────
    return jsonResponse({
      ...report,
      generated_at: now.toISOString(),
      period_start: sevenDaysAgoStr,
      period_end: todayStr,
      model_used: modelUsed ?? PRO_MODEL_LABEL,
      tokens_used: tokensUsed,
      nutrition_summary: {
        days_logged: nutrition.daysLogged,
        complete_days: nutrition.completeDays,
        avg_calories: nutrition.avgCalories,
        avg_protein: nutrition.avgProtein,
        avg_carbs: nutrition.avgCarbs,
        avg_fat: nutrition.avgFat,
        calorie_target: nutrition.calorieTarget,
        protein_target: nutrition.proteinTarget,
        on_target_days: nutrition.compliance?.onTarget ?? null,
        judged_days: nutrition.compliance?.judged ?? null,
      },
      // OI-592: absent when the exercise read was not whole (the app hides the tiles for a missing summary).
      ...(workoutSummaryOf(weekFacts) ? { workout_summary: workoutSummaryOf(weekFacts) } : {}),
    });
  } catch (err) {
    // Sanitised 5xx: never leak raw exception / SQL text.
    const requestId = crypto.randomUUID().split("-")[0];
    console.error(`[weekly-report] request_id=${requestId}`, err);
    return jsonResponse(
      { error: "Internal server error", request_id: requestId },
      500,
    );
  }
});
