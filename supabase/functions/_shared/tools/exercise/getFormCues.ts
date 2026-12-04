// supabase/functions/_shared/tools/exercise/getFormCues.ts
//
// Captain coach tool: returns the app's own form cues for a named exercise (coaching cues, common
// mistakes, breathing cue, warm-up), plus instructions, primary/secondary muscles, difficulty level and
// logging type. Reads from exercise_library.
//
// Source: APK Test #4 Plan C / C6. OI-538 Landing 4e-iii (founder ruling (c), one rule for the coach and
// the app; registry concept `server_form_cues_rule`): the row is found as the app's
// `ExerciseRepository.getByExactName` finds it (the exact name, else a name the row lists in
// `name_aliases`; nothing else, so the partial stage the app never had is gone) and the four coaching
// fields go through `_shared/exercise_cues.ts`, the port of the app's ONE parser `exerciseCuesOf`.
// `breathing_cue` / `warmup_protocol` are text columns since migration 198.
// Stated: the app's box also holds approved community rows (`user_custom_exercises`); this tool reads the
// library only, so such a name gets the general-cues hint. Names are compared ASCII-case-insensitively
// (the exact stage by `ilike`, the alias stage by toLowerCase; every live name and alias is ASCII).

import { z } from "npm:zod@3.25.76";
import type { ToolContext, ToolDefinition } from "../types.ts";
import { escapeLike } from "../../like_escape.ts";
import { dartTrim, exerciseCuesOf } from "../../exercise_cues.ts";

const schema = z.object({
  exercise_name: z
    .string()
    .min(1)
    // The longest library name is 50 characters and the longest alias 27; escapeLike can double the
    // length in the URL, so an oversized model-supplied name is refused before any read (rule 18).
    .max(200)
    .describe(
      "The exercise's name as the app shows it, or another name the library lists for it (e.g. 'Bench Press', 'Romanian Deadlift', 'Pull Up'). Use the name from the user's workout if available.",
    ),
});

type Args = z.infer<typeof schema>;

interface FormCuesResult {
  found: boolean;
  exercise_name?: string;
  matched_via?: "exact" | "alias";
  /** The cues the app shows: items split on ';', trimmed, blanks dropped (`exerciseCuesOf`). */
  coaching_cues?: string[];
  /** The mistakes the app shows: items trimmed, blanks dropped, never split. */
  common_mistakes?: string[];
  /** The app's breathing cue, or null when the app shows none (blank, or a bare number). */
  breathing_cue?: string | null;
  /** The app's warm-up, or null when the app shows none. */
  warmup_protocol?: string | null;
  /** Full instructions / movement description. */
  instructions?: string | null;
  /** Target muscles. */
  primary_muscles?: string[];
  secondary_muscles?: string[];
  /** 'Beginner' | 'Intermediate' | 'Advanced' — from difficulty_level column. */
  difficulty_level?: string | null;
  /** E.g. 'weight_reps', 'timed', 'bodyweight_reps' — helps coach give rep/time cues. */
  logging_type?: string | null;
  /** Set when no match was found. */
  error?: string;
  /** Set when no saved cues exist: tells the model to answer briefly from general knowledge (OI-507). */
  hint?: string;
}

const GENERAL_CUES_TAIL =
  "Give 2-4 brief coaching cues and 1-2 common mistakes from general knowledge, in the same " +
  "short style as the library cues. Say in one short line that these are general cues, not the " +
  "app's saved ones. Do not invent app data.";

/** Shown to the model when no saved cues exist (OI-507 item 4). */
export const NOT_FOUND_HINT =
  "No saved cues exist for this exercise (it may be the user's own custom exercise). " + GENERAL_CUES_TAIL;

/** Shown when the row is found but the app shows no cue, mistake, breathing or warm-up for it (4e-iii seat A F10). */
export const EMPTY_CUES_HINT = "The app shows no saved cues for this exercise. " + GENERAL_CUES_TAIL;

const ALIAS_READ_CAP = 200;

async function handler(
  ctx: ToolContext,
  args: Args,
): Promise<FormCuesResult> {
  const { sb } = ctx;
  // `*` is removed first: PostgREST reads it as `%` and it cannot be escaped (OI-507).
  // Dart's trim, as getByExactName (4e-iii round 2 R2A-F1: JS trim keeps U+0085).
  const name = dartTrim((args.exercise_name ?? "").replace(/\*/g, ""));

  if (name === "") {
    return { found: false, error: "exercise_name is required" };
  }

  const COLUMNS =
    "name, coaching_cues, common_mistakes, breathing_cue, warmup_protocol, instructions, primary_muscles, secondary_muscles, difficulty_level, logging_type";

  const shape = (
    row: Record<string, any>,
    matched_via: "exact" | "alias",
  ): FormCuesResult => {
    const cues = exerciseCuesOf(row);
    const empty = cues.cues.length === 0 && cues.mistakes.length === 0 && cues.breathing === null &&
      cues.warmup === null;
    return {
      found: true,
      exercise_name: row.name,
      matched_via,
      coaching_cues: cues.cues,
      common_mistakes: cues.mistakes,
      breathing_cue: cues.breathing,
      warmup_protocol: cues.warmup,
      instructions: row.instructions ?? null,
      primary_muscles: row.primary_muscles ?? [],
      secondary_muscles: row.secondary_muscles ?? [],
      difficulty_level: row.difficulty_level ?? null,
      logging_type: row.logging_type ?? null,
      ...(empty ? { hint: EMPTY_CUES_HINT } : {}),
    };
  };

  // Retired rows (is_active = false) are hidden, never deleted (workout_logs /
  // template_exercises reference them by FK). Every stage skips them (OI-438, OI-469).
  // Every ORDER BY name, id makes the pick deterministic where `limit(1)` alone left it to
  // the planner (OI-507 item 1); id breaks a tie between two active rows that share a name. The name is LIKE-escaped (item 2).
  // Stage 1: exact case-insensitive match
  const { data: exact, error: exactErr } = await sb
    .from("exercise_library")
    .select(COLUMNS)
    .ilike("name", escapeLike(name))
    .eq("is_active", true)
    .order("name")
    .order("id")
    .limit(1)
    .maybeSingle();

  if (exactErr) {
    throw new Error(`getFormCues exact query failed: ${exactErr.message}`);
  }

  if (exact) return shape(exact, "exact");

  // Stage 2: a name another row lists in name_aliases (OI-507 item 3), as the app's `_hasAlias`. A failed
  // or capped read THROWS (4e-iii): the tool loop answers `execution_failed`, as for the exact stage, never
  // the "no saved cues" hint for a name a row may carry.
  const { data: aliased, error: aliasErr } = await sb
    .from("exercise_library")
    .select(`${COLUMNS}, name_aliases`)
    .eq("is_active", true)
    .neq("name_aliases", "{}")
    .order("name")
    .order("id")
    .limit(200); // literal for the unbounded-read gate; MUST equal ALIAS_READ_CAP
  if (aliasErr) {
    throw new Error(`getFormCues alias query failed: ${aliasErr.message}`);
  }
  if ((aliased ?? []).length >= ALIAS_READ_CAP) {
    throw new Error(`getFormCues alias read hit the ${ALIAS_READ_CAP}-row cap`);
  }
  const want = name.toLowerCase();
  const hit = (aliased ?? []).find((r: Record<string, any>) =>
    (r.name_aliases ?? []).some((a: string) => dartTrim(String(a)).toLowerCase() === want)
  );
  if (hit) return shape(hit, "alias");

  return { found: false, exercise_name: name, hint: NOT_FOUND_HINT };
}

export const getFormCuesTool: ToolDefinition<Args, FormCuesResult> = {
  name: "getFormCues",
  family: "progress",
  kind: "read",
  tier: "free",
  description:
    "Returns the app's own form cues for a named exercise: coaching cues, common mistakes, breathing cue and warm-up (what the app's form panel shows), plus instructions, target muscles, difficulty level, and logging type. Call when the user asks how to do an exercise, requests a form check, asks 'what should I focus on for X', or asks about technique, breathing, or mistakes to avoid. When matched_via is 'alias', tell the user which exercise's cues you are giving (exercise_name). When breathing_cue or warmup_protocol is null, none is saved: do not invent one.",
  schema,
  maxLatencyMs: 3000,
  handler,
};
