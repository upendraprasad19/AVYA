/**
 * The findings contract of the Progress Review, version 1 (AS6c, OI-300; docs/plans/athlete-state-as6c-progress-review-server.md
 * section 4): which facts the app may send, the type and limits of every value, and our sentence for each.
 *
 * The catalogue is also written to `_shared/testdata/progress_review_contract.json` (contract_test.ts compares the two),
 * so the app's side can be tested against the same list. The lines about an earlier review are in since.ts.
 *
 * Every number a user sees comes from a typed value the app sent: our sentences hold no digit and no number word. Outside
 * the groups `goal` and `weight` they do not talk about weight, goals or diet.
 */
import { istDateStr } from "../_shared/ist_date.ts";
import { sanitizeIdentifier } from "../_shared/sanitize_for_prompt.ts";

export const CONTRACT_VERSION = 1;
export const MAX_FINDINGS = 20;
export const MAX_LIFTS = 3;

export type Kind = "win" | "watchout" | "note";
export type Group = "goal" | "lifts" | "days" | "logging" | "protein" | "weight" | "sleep" | "steps";

export type ValueSpec =
  | { type: "date"; optional?: true }
  | { type: "kg" }
  | { type: "set" } // {kg, reps}
  | { type: "lift" }
  | { type: "weekdays" }
  | { type: "slot" }
  | { type: "int"; min: number; max: number };

interface Words {
  text: string;
  /** Used when the optional value is not sent. */
  text_without?: string;
  next?: string;
}

export interface CodeSpec extends Words {
  kind: Kind;
  group: Group;
  values: Record<string, ValueSpec>;
  /** The same in other words, for every second review of a user (AS6e-2a). */
  other: Words;
}

/** In order of priority: compose.ts takes the first ones of each kind. */
export const CATALOGUE: Record<string, CodeSpec> = {
  goal_reached: {
    kind: "win",
    group: "goal",
    values: {},
    text: "You have reached your goal weight.",
    next: "Hold here for a while before you choose the next goal.",
    other: {
      text: "Your goal weight is reached.",
      next: "Give your body time at this weight before you set a new goal.",
    },
  },
  goal_held: {
    kind: "win",
    group: "goal",
    values: {},
    text: "You are close to the weight you want to hold.",
    other: { text: "Your weight is close to where you want to hold it." },
  },
  goal_on_track: {
    kind: "win",
    group: "goal",
    values: { date: { type: "date", optional: true } },
    text: "At your current pace you will reach your goal around {{date}}.",
    text_without: "You are moving toward your goal, and it is a long road.",
    other: {
      text: "If your pace stays the same, you reach your goal around {{date}}.",
      text_without: "You are getting closer to your goal, and there is still a long way to go.",
    },
  },
  lift_up: {
    kind: "win",
    group: "lifts",
    values: { lift: { type: "lift" }, from: { type: "set" }, to: { type: "set" } },
    text: "{{lift}} improved, from {{from}} to {{to}}.",
    next: "Keep building {{lift}} in small steps.",
    other: {
      text: "{{lift}} went up: {{from}} before, {{to}} now.",
      next: "Go on adding a little to {{lift}}, step by small step.",
    },
  },
  training_days: {
    kind: "win",
    group: "days",
    values: { days: { type: "weekdays" } },
    text: "Your usual training days: {{days}}.",
    next: "Keep your training days as fixed as they are now.",
    other: {
      text: "You usually train on these days: {{days}}.",
      next: "Keep the same days free for your training.",
    },
  },
  logging_good: {
    kind: "win",
    group: "logging",
    values: { good_days: { type: "int", min: 0, max: 366 }, window_days: { type: "int", min: 1, max: 366 } },
    // The fact: food at two meals or more. That is no full day of food.
    text: "On {{good_days}} of {{window_days}} days you logged more than a single meal.",
    other: { text: "Your food log holds more than a single meal on {{good_days}} of {{window_days}} days." },
  },
  // The mean of the full days, not of each day or meal.
  protein_even: {
    kind: "win",
    group: "protein",
    values: {},
    text: "On average, your days of food bring enough protein.",
    other: { text: "Your days of food hold enough protein on average." },
  },
  goal_behind: {
    kind: "watchout",
    group: "goal",
    values: { date: { type: "date", optional: true } },
    text: "At your current pace you will reach your goal around {{date}}. That is later than your plan.",
    text_without: "You are moving toward your goal, slower than your plan.",
    next: "Stay with your plan and keep logging.",
    other: {
      text: "If your pace stays the same, you reach your goal around {{date}}, which is later than your plan.",
      text_without: "You are getting closer to your goal, but at a slower pace than your plan.",
      next: "Follow your plan day by day, and log as you go.",
    },
  },
  goal_not_moving: {
    kind: "watchout",
    group: "goal",
    values: {},
    text: "Your weight has not moved toward your goal yet.",
    next: "Stay with your plan and keep logging.",
    other: {
      text: "Your weight is not moving toward your goal so far.",
      next: "Follow your plan day by day, and log as you go.",
    },
  },
  goal_drifted: {
    kind: "watchout",
    group: "goal",
    values: { gap: { type: "kg" } },
    text: "Your weight is {{gap}} away from where you want to hold it.",
    next: "Weigh in regularly, so you see early which way it goes.",
    other: {
      text: "You are {{gap}} away from the weight you want to hold.",
      next: "Step on the scale regularly, and you will notice early where it is heading.",
    },
  },
  lift_down: {
    kind: "watchout",
    group: "lifts",
    values: { lift: { type: "lift" }, from: { type: "set" }, to: { type: "set" } },
    text: "{{lift}} dropped back, from {{from}} to {{to}}.",
    next: "Start {{lift}} a little lighter and build it up again.",
    other: {
      text: "{{lift}} went down: {{from}} before, {{to}} now.",
      next: "Take a little off {{lift}} and work your way up again.",
    },
  },
  protein_short: {
    kind: "watchout",
    group: "protein",
    values: { slot: { type: "slot" } },
    text: "On average, your days of food are short of protein. Of your main meals, {{slot}} brings the least.",
    next: "Add a protein food to your {{slot}}.",
    other: {
      text: "Your days of food fall short of protein on average, and of your main meals {{slot}} brings the least.",
      next: "Plan a protein food for your {{slot}}.",
    },
  },
  logging_thin: {
    kind: "watchout",
    group: "logging",
    values: { good_days: { type: "int", min: 0, max: 366 }, window_days: { type: "int", min: 1, max: 366 } },
    text: "You logged more than a single meal on {{good_days}} of {{window_days}} days, so this review can only say part of the story.",
    next: "Log your main meals on the day you have them.",
    other: {
      text: "With more than a single meal logged on {{good_days}} of {{window_days}} days, this review knows only part of the story.",
      next: "Log each main meal soon after you have had it.",
    },
  },
  lift_steady: {
    kind: "note",
    group: "lifts",
    values: { lift: { type: "lift" }, from: { type: "set" }, to: { type: "set" } },
    text: "{{lift}} is holding steady: {{from}} before, {{to}} now.",
    other: { text: "{{lift}} is about the same: {{from}} before, {{to}} now." },
  },
  weight_down: {
    kind: "note",
    group: "weight",
    values: { per_week: { type: "kg" } },
    text: "Your weight is going down by about {{per_week}} a week.",
    other: { text: "You are losing about {{per_week}} a week." },
  },
  weight_up: {
    kind: "note",
    group: "weight",
    values: { per_week: { type: "kg" } },
    text: "Your weight is going up by about {{per_week}} a week.",
    other: { text: "You are gaining about {{per_week}} a week." },
  },
  weight_steady: {
    kind: "note",
    group: "weight",
    values: {},
    text: "Your weight is holding steady.",
    other: { text: "Your weight is not changing much." },
  },
  usual_sleep: {
    kind: "note",
    group: "sleep",
    values: { minutes: { type: "int", min: 1, max: 1440 }, nights: { type: "int", min: 1, max: 366 } },
    text: "You usually sleep about {{minutes}}, counted over {{nights}} nights.",
    other: { text: "Counted over {{nights}} nights, you usually get about {{minutes}} of sleep." },
  },
  usual_steps: {
    kind: "note",
    group: "steps",
    values: { steps: { type: "int", min: 1, max: 100000 }, days: { type: "int", min: 1, max: 366 } },
    text: "You usually walk about {{steps}} steps a day, counted over {{days}} days.",
    other: { text: "Counted over {{days}} days, you usually take about {{steps}} steps a day." },
  },
};

export const SAFETY_FLAGS = [
  "minor",
  "age_unknown",
  "underweight_now",
  "underweight_target",
  "safety_unknown",
  "rapid_loss",
  "very_low_intake",
] as const;

export interface Finding {
  code: string;
  values: Record<string, unknown>;
}

/** How many findings were left out, by reason. */
export interface Dropped {
  bad_value: number;
  same_group: number;
  too_many_lifts: number;
}

/**
 * What the app asks for (AS6e-1b): where the user stands, a review, or a review with the user's yes to spending the one a
 * free user has. AS6e-2a: the list of the stored ones.
 */
export const ASKS = ["status", "review", "free_review", "list"] as const;
export type Ask = typeof ASKS[number];

/** It writes nothing, and carries no finding. */
export const onlyLooks = (ask: Ask) => ask === "status" || ask === "list";

export type ParsedRequest =
  | { ok: true; ask: Ask; forUser: string; findings: Finding[]; flags: string[]; dropped: Dropped }
  | { ok: false; error: "bad_request" | "unsupported_version" | "no_findings" | "bad_finding" };

function isObject(v: unknown): v is Record<string, unknown> {
  return typeof v === "object" && v !== null && !Array.isArray(v);
}

function hasExactly(o: Record<string, unknown>, keys: string[]): boolean {
  const own = Object.keys(o);
  return own.length === keys.length && keys.every((k) => Object.hasOwn(o, k));
}

function wholeIn(v: unknown, min: number, max: number): number | undefined {
  return typeof v === "number" && Number.isInteger(v) && v >= min && v <= max ? v : undefined;
}

function kg(v: unknown): number | undefined {
  if (typeof v !== "number" || !Number.isFinite(v)) return undefined;
  const rounded = Math.round(v * 100) / 100;
  return rounded > 0 && rounded <= 500 ? rounded : undefined;
}

const DAY_MS = 24 * 60 * 60 * 1000;

/** A real `yyyy-MM-dd` from 2 days before [today] (the IST day) to 400 days after it. */
function day(v: unknown, today: string): string | undefined {
  if (typeof v !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(v)) return undefined;
  const t = Date.parse(`${v}T00:00:00Z`);
  if (Number.isNaN(t) || istDateStr(new Date(t)) !== v) return undefined;
  const ahead = (t - Date.parse(`${today}T00:00:00Z`)) / DAY_MS;
  return ahead >= -2 && ahead <= 400 ? v : undefined;
}

/** The value as it is stored, or undefined when it is not one. */
export function clean(v: unknown, spec: ValueSpec, today: string): unknown {
  switch (spec.type) {
    case "date":
      return day(v, today);
    case "kg":
      return kg(v);
    case "set": {
      if (!isObject(v) || !hasExactly(v, ["kg", "reps"])) return undefined;
      const w = kg(v.kg);
      // A set can be stored without reps (0), and an older row holds the sum of its sets.
      const reps = wholeIn(v.reps, 0, 1000);
      return w === undefined || reps === undefined ? undefined : { kg: w, reps };
    }
    case "lift": {
      if (typeof v !== "string") return undefined;
      // Without braces, or a name could look like one of our placeholders.
      return sanitizeIdentifier(v.replace(/[{}]/g, " "), { maxLen: 60, fallback: "" }) || undefined;
    }
    case "weekdays": {
      if (!Array.isArray(v) || v.length < 1 || v.length > 7) return undefined;
      const days = v.map((d) => wholeIn(d, 1, 7));
      if (days.includes(undefined) || new Set(days).size !== days.length) return undefined;
      return (days as number[]).sort((a, b) => a - b);
    }
    case "slot":
      return v === "breakfast" || v === "lunch" || v === "dinner" ? v : undefined;
    case "int":
      return wholeIn(v, spec.min, spec.max);
  }
}

/** The finding with its values as they are stored, or null when a value is missing, extra or out of range. */
function cleanFinding(code: string, values: unknown, today: string): Finding | null {
  const spec = CATALOGUE[code];
  if (!isObject(values)) return null;
  if (Object.keys(values).some((k) => !Object.hasOwn(spec.values, k))) return null;
  const out: Record<string, unknown> = {};
  for (const [name, valueSpec] of Object.entries(spec.values)) {
    if (!Object.hasOwn(values, name)) {
      if (valueSpec.type === "date" && valueSpec.optional) continue;
      return null;
    }
    const v = clean(values[name], valueSpec, today);
    if (v === undefined) return null;
    out[name] = v;
  }
  if (typeof out.good_days === "number" && out.good_days > (out.window_days as number)) return null;
  if (code === "lift_up" || code === "lift_down") {
    const [from, to] = [out.from, out.to] as { kg: number; reps: number }[];
    const [low, high] = code === "lift_up" ? [to, from] : [from, to];
    if (low.kg < high.kg && low.reps < high.reps) return null; // says the opposite of its code
  }
  return { code, values: out };
}

/**
 * Checks a request body. A wrong structure is refused; a known finding with a value that cannot be right is left out and
 * counted, and the rest goes on. [today] is the IST day.
 */
export function parseRequest(body: unknown, today: string): ParsedRequest {
  if (!isObject(body) || !Object.hasOwn(body, "contract_version")) return { ok: false, error: "bad_request" };
  // Before the other keys: another version can have others.
  if (body.contract_version !== CONTRACT_VERSION) return { ok: false, error: "unsupported_version" };
  const ask = ASKS.find((a) => a === body.ask);
  // `sections` may be there (OI-793): sections.ts reads it, and nothing in it refuses a request.
  const { sections: _, ...rest } = body;
  if (
    !hasExactly(rest, ["contract_version", "ask", "for_user", "findings", "safety_flags"]) || !ask || typeof body.for_user !== "string"
  ) return { ok: false, error: "bad_request" };
  const flags = body.safety_flags;
  if (
    !Array.isArray(flags) || new Set(flags).size !== flags.length ||
    !flags.every((f) => (SAFETY_FLAGS as readonly unknown[]).includes(f))
  ) return { ok: false, error: "bad_request" };
  if (!Array.isArray(body.findings) || body.findings.length > MAX_FINDINGS) return { ok: false, error: "bad_request" };
  if (onlyLooks(ask) && body.findings.length > 0) return { ok: false, error: "bad_request" };
  if (!onlyLooks(ask) && body.findings.length === 0) return { ok: false, error: "no_findings" };
  for (const f of body.findings) {
    if (!isObject(f) || !hasExactly(f, ["code", "values"]) || typeof f.code !== "string" || !Object.hasOwn(CATALOGUE, f.code)) {
      return { ok: false, error: "bad_finding" };
    }
  }

  const findings: Finding[] = [];
  const dropped: Dropped = { bad_value: 0, same_group: 0, too_many_lifts: 0 };
  const groups = new Set<Group>();
  const lifts = new Set<string>();
  for (const f of body.findings as { code: string; values: unknown }[]) {
    const finding = cleanFinding(f.code, f.values, today);
    if (!finding) {
      dropped.bad_value++;
      continue;
    }
    const group = CATALOGUE[f.code].group;
    if (group === "lifts") {
      const name = (finding.values.lift as string).toLowerCase();
      if (lifts.has(name)) {
        dropped.same_group++;
        continue;
      }
      if (lifts.size === MAX_LIFTS) {
        dropped.too_many_lifts++;
        continue;
      }
      lifts.add(name);
    } else if (groups.has(group)) {
      dropped.same_group++;
      continue;
    }
    groups.add(group);
    findings.push(finding);
  }
  return { ok: true, ask, forUser: body.for_user, findings, flags: flags as string[], dropped };
}
