/**
 * The six sections under a Progress Review (OI-793; docs/plans/progress-review-six-sections.md): which facts the app may
 * send for them, the limits of every value, and our sentence for each. Pure.
 *
 * Unlike a finding, a line that cannot be right is left out and counted, and the review is stored all the same (D4).
 * As in contract.ts, the sentences hold no digit and no number word: every number is a value the app sent.
 */
import { istDateStr } from "../_shared/ist_date.ts";
import { clean, type ValueSpec } from "./contract.ts";
import type { Review } from "./compose.ts";

export const MAX_SECTION_LINES = 40;
export const MAX_STEPS = 3;
/** The table takes 20,000 bytes of `review::text` (migration 221). */
export const MAX_REVIEW_BYTES = 19_000;

export const SECTION_IDS = ["training", "strength", "muscles", "body", "food", "next"] as const;
export type SectionId = typeof SECTION_IDS[number];

/** All that is left when the review is reduced for safety. An allow list: a section added later is hidden until it is in here. */
export const SECTIONS_WHEN_REDUCED: readonly SectionId[] = ["training", "strength", "muscles", "next"];

export const MUSCLE_GROUPS = [
  "Chest",
  "Back",
  "Shoulders",
  "Biceps",
  "Triceps",
  "Quads",
  "Hamstrings",
  "Glutes",
  "Core",
  "Calves",
];
export const TAPE_SITES = ["chest", "waist", "hips", "arms", "neck"];
export const BODY_FAT_SOURCES = ["photo", "tape", "typed"];

type SectionValue =
  | ValueSpec
  | { type: "past_day"; optional?: true }
  | { type: "one_of"; of: readonly string[] }
  | { type: "uuid" }
  | { type: "decimal"; min: number; max: number }
  | { type: "kg_optional" }
  | { type: "int_optional"; min: number; max: number }
  | { type: "groups" };

interface SectionSpec {
  section: Exclude<SectionId, "next">;
  values: Record<string, SectionValue>;
  text: string;
  /** Used when the optional values are not sent. */
  text_without?: string;
  /** How many lines of this code a review holds; one unless it says so. */
  max?: number;
  /** What to do about it, for the last section. */
  next?: string;
}

const count = (max: number, min = 0): ValueSpec => ({ type: "int", min, max });

/** In the order the lines stand in their section. */
export const SECTION_CATALOGUE: Record<string, SectionSpec> = {
  train_done: {
    section: "training",
    values: { done: count(56), planned: count(56, 1), weeks: count(8, 1) },
    text: "Planned workouts you did in the last {{weeks}}: {{done}} of {{planned}}.",
  },
  train_best_week: {
    section: "training",
    values: { monday: { type: "past_day" }, done: count(7, 1), planned: count(7, 1) },
    text: "Your best week began on {{monday}}: {{done}} of {{planned}} done.",
  },
  train_missed_day: {
    section: "training",
    values: { weekday: count(7, 1), missed: count(8, 1), planned: count(8, 1) },
    text: "{{weekday}} is the day that slips most often: {{missed}} of {{planned}} workouts were not done.",
    next: "Move your {{weekday}} workout to a day that suits you better.",
  },
  strength_lift: {
    section: "strength",
    values: {
      lift: { type: "lift" },
      from: { type: "set" },
      to: { type: "set" },
      record: { type: "kg_optional" },
      record_day: { type: "past_day", optional: true },
    },
    text: "{{lift}}: {{from}} before, {{to}} now. Your record is {{record}}, from {{record_day}}.",
    text_without: "{{lift}}: {{from}} before, {{to}} now.",
    max: 8,
  },
  muscle_sets: {
    section: "muscles",
    values: { groups: { type: "groups" } },
    text: "Sets a week, done and planned: {{groups}}.",
  },
  muscle_behind: {
    section: "muscles",
    values: { group: { type: "one_of", of: MUSCLE_GROUPS }, done: count(100), planned: count(100, 1) },
    text: "Furthest behind your plan: {{group}}, {{done}} of {{planned}} sets a week.",
    next: "Do the {{group}} sets of your plan first, while you are fresh.",
  },
  muscle_unknown: {
    section: "muscles",
    values: { sets: count(2000, 1) },
    text: "Sets not counted here, because the app does not know the muscles of those exercises: {{sets}}.",
  },
  body_weight: {
    section: "body",
    values: { from_kg: { type: "kg" }, from_day: { type: "past_day" }, to_kg: { type: "kg" }, to_day: { type: "past_day" } },
    text: "Weight: {{from_kg}} on {{from_day}}, {{to_kg}} on {{to_day}}.",
  },
  body_fat: {
    section: "body",
    values: {
      percent: { type: "decimal", min: 3, max: 60 },
      day: { type: "past_day" },
      source: { type: "one_of", of: BODY_FAT_SOURCES },
    },
    text: "Body fat: {{percent}}, {{source}} on {{day}}.",
  },
  body_tape: {
    section: "body",
    values: {
      site: { type: "one_of", of: TAPE_SITES },
      from_cm: { type: "decimal", min: 10, max: 300 },
      from_day: { type: "past_day" },
      to_cm: { type: "decimal", min: 10, max: 300 },
      to_day: { type: "past_day" },
    },
    text: "{{site}}: {{from_cm}} on {{from_day}}, {{to_cm}} on {{to_day}}.",
    max: 5,
  },
  body_photos: {
    section: "body",
    values: {
      then_id: { type: "uuid" },
      then_day: { type: "past_day" },
      now_id: { type: "uuid" },
      now_day: { type: "past_day" },
    },
    text: "Your photos, then and now: {{then_day}} and {{now_day}}.",
  },
  food_kcal: {
    section: "food",
    values: { kcal: count(20_000, 1), full_days: count(28, 1), target_kcal: { type: "int_optional", min: 1, max: 20_000 } },
    text:
      "On the {{full_days}} days with a full food log, the average was {{kcal}} a day. Your target on those days was {{target_kcal}}.",
    text_without: "On the {{full_days}} days with a full food log, the average was {{kcal}} a day.",
  },
  food_protein: {
    section: "food",
    values: { grams: count(1000, 1), target_grams: { type: "int_optional", min: 1, max: 1000 } },
    text: "Protein on those days: {{grams}} on average, with a target of {{target_grams}}.",
    text_without: "Protein on those days: {{grams}} on average.",
  },
  food_weekend: {
    section: "food",
    values: { weekday_kcal: count(20_000, 1), weekend_kcal: count(20_000, 1) },
    text: "From Monday to Friday you logged {{weekday_kcal}} a day, at the weekend {{weekend_kcal}}.",
  },
};

/** What a section says when nothing came for it. */
export const MISSING: Record<SectionId, string> = {
  training: "Nothing to count yet. This part fills when your first planned workouts are behind you.",
  strength: "Nothing to compare yet. This part follows lifts with weight that you log on several days, over some weeks.",
  muscles: "Nothing to compare yet. This part needs some weeks with a plan and logged workouts on this phone.",
  body: "Nothing to compare yet. This part shows your weight, tape measurements and photos, as far as they are on this phone.",
  food: "Not enough full days yet. This part needs days with most of your meals logged, over a few weeks.",
  next: "No single step stands out right now.",
};

export interface SectionLine {
  code: string;
  values: Record<string, unknown>;
}
/** With `{{name}}` places, filled by the app. */
export interface SectionText extends SectionLine {
  text: string;
  /** The reason of a step, with the same values. */
  why?: string;
}
export interface Section {
  id: SectionId;
  lines: SectionText[];
}

const DAY_MS = 24 * 60 * 60 * 1000;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

const isObject = (v: unknown): v is Record<string, unknown> => typeof v === "object" && v !== null && !Array.isArray(v);
const optional = (spec: SectionValue) =>
  spec.type === "kg_optional" || spec.type === "int_optional" || ("optional" in spec && spec.optional === true);

/** A real day, at most ten years back and not after tomorrow (a phone's clock can run ahead). */
function pastDay(v: unknown, today: string): string | undefined {
  if (typeof v !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(v)) return undefined;
  const t = Date.parse(`${v}T00:00:00Z`);
  if (Number.isNaN(t) || istDateStr(new Date(t)) !== v) return undefined;
  const ago = (Date.parse(`${today}T00:00:00Z`) - t) / DAY_MS;
  return ago >= -1 && ago <= 3660 ? v : undefined;
}

function groups(v: unknown): unknown {
  if (!Array.isArray(v) || v.length < 1 || v.length > MUSCLE_GROUPS.length) return undefined;
  const seen = new Set<string>();
  const out = [];
  for (const g of v) {
    if (!isObject(g) || Object.keys(g).length !== 3) return undefined;
    const [done, planned] = [clean(g.done, count(100), ""), clean(g.planned, count(100), "")];
    if (typeof g.group !== "string" || !MUSCLE_GROUPS.includes(g.group) || seen.has(g.group)) return undefined;
    if (done === undefined || planned === undefined) return undefined;
    seen.add(g.group);
    out.push({ group: g.group, done, planned });
  }
  return out;
}

function cleanValue(v: unknown, spec: SectionValue, today: string): unknown {
  switch (spec.type) {
    case "past_day":
      return pastDay(v, today);
    case "one_of":
      return typeof v === "string" && spec.of.includes(v) ? v : undefined;
    case "uuid":
      return typeof v === "string" && UUID.test(v) ? v.toLowerCase() : undefined;
    case "decimal":
      return typeof v === "number" && v >= spec.min && v <= spec.max ? Math.round(v * 10) / 10 : undefined;
    case "groups":
      return groups(v);
    case "kg_optional":
      return clean(v, { type: "kg" }, today);
    case "int_optional":
      return clean(v, count(spec.max, spec.min), today);
    default:
      return clean(v, spec, today);
  }
}

function cleanLine(raw: unknown, today: string): SectionLine | null {
  if (!isObject(raw) || Object.keys(raw).length !== 2 || typeof raw.code !== "string" || !isObject(raw.values)) return null;
  if (!Object.hasOwn(SECTION_CATALOGUE, raw.code)) return null;
  const spec = SECTION_CATALOGUE[raw.code];
  if (Object.keys(raw.values).some((k) => !Object.hasOwn(spec.values, k))) return null;
  const values: Record<string, unknown> = {};
  for (const [name, valueSpec] of Object.entries(spec.values)) {
    if (!Object.hasOwn(raw.values, name)) {
      if (optional(valueSpec)) continue;
      return null;
    }
    const v = cleanValue(raw.values[name], valueSpec, today);
    if (v === undefined) return null;
    values[name] = v;
  }
  // More done than planned is no share. Sets are: somebody can do more than the plan has.
  const { done, missed, planned } = values as Record<string, number>;
  if (spec.section === "training" && Math.max(done ?? 0, missed ?? 0) > planned) return null;
  // "Furthest behind: 12 of 8" would say the opposite.
  if (raw.code === "muscle_behind" && done >= planned) return null;
  if (values.from_day && values.to_day && values.from_day >= values.to_day) return null;
  if (values.then_id && (values.then_id === values.now_id || values.then_day! > values.now_day!)) return null;
  return { code: raw.code, values };
}

/**
 * The lines the app sent, as they are stored; null = none were sent (an older app) or not one could be
 * read ("nothing to count yet" would be untrue then), and the review has no sections.
 * [dropped] counts what was left out.
 */
export function parseSections(raw: unknown, today: string): { lines: SectionLine[] | null; dropped: number } {
  if (raw === undefined) return { lines: null, dropped: 0 };
  if (!Array.isArray(raw) || raw.length > MAX_SECTION_LINES) return { lines: null, dropped: 1 };
  const lines: SectionLine[] = [];
  const kept: Record<string, number> = {};
  const names = new Set<string>();
  let dropped = 0;
  for (const r of raw) {
    const line = cleanLine(r, today);
    const name = line && `${line.code}|${String(line.values.lift ?? line.values.site ?? "").toLowerCase()}`;
    if (!line || names.has(name!) || (kept[line.code] ?? 0) >= (SECTION_CATALOGUE[line.code].max ?? 1)) {
      dropped++;
      continue;
    }
    names.add(name!);
    kept[line.code] = (kept[line.code] ?? 0) + 1;
    lines.push(line);
  }
  return { lines: lines.length === 0 && dropped > 0 ? null : lines, dropped };
}

/** The sections of [review], in their order. A section that is cut for safety is not named at all. */
export function composeSections(lines: SectionLine[], review: Review): Section[] {
  const codes = Object.keys(SECTION_CATALOGUE);
  const shown = SECTION_IDS.filter((id) => !review.reduced || SECTIONS_WHEN_REDUCED.includes(id));
  const usable = lines
    .filter((l) => shown.includes(SECTION_CATALOGUE[l.code].section))
    .sort((a, b) => codes.indexOf(a.code) - codes.indexOf(b.code)); // stable: the app's order inside one code
  const written = usable.map((l): SectionText => {
    const spec = SECTION_CATALOGUE[l.code];
    const complete = Object.keys(spec.values).every((name) => name in l.values);
    return { ...l, text: complete ? spec.text : spec.text_without! };
  });
  return shown.map((id) => {
    const own = id === "next" ? steps(written, review) : written.filter((l) => SECTION_CATALOGUE[l.code].section === id);
    return { id, lines: own.length > 0 ? own : [{ code: `${id}_missing`, values: {}, text: MISSING[id] }] };
  });
}

/** What to watch comes first, then what the sections found, then what goes well. Each step says why. */
function steps(written: SectionText[], review: Review): SectionText[] {
  const of = (list: Review["wins"]): SectionText[] =>
    list.flatMap((line) => {
      const step = review.next_four_weeks.find((n) => n.finding_id === line.finding_id);
      const finding = review.findings.find((f) => f.id === line.finding_id)!;
      return step ? [{ code: finding.code, values: finding.values, text: step.text, why: line.text }] : [];
    });
  const found = written.flatMap((l): SectionText[] => {
    const next = SECTION_CATALOGUE[l.code].next;
    return next ? [{ code: l.code, values: l.values, text: next, why: l.text }] : [];
  });
  return [...of(review.watchouts), ...found, ...of(review.wins)].slice(0, MAX_STEPS);
}

/** How long Postgres writes [v] as `jsonb::text`: a space after every comma and colon. */
export function storedBytes(v: unknown): number {
  const write = (x: unknown): string =>
    Array.isArray(x)
      ? `[${x.map(write).join(", ")}]`
      : isObject(x)
      ? `{${
        Object.entries(x).filter(([, y]) => y !== undefined).map(([k, y]) => `${JSON.stringify(k)}: ${write(y)}`).join(", ")
      }}`
      : JSON.stringify(x);
  return new TextEncoder().encode(write(v)).length;
}

/** [review] with its sections; without them when it would not fit into the table: the summary is worth more. */
export function withSections(review: Review, lines: SectionLine[] | null): Review {
  if (lines === null) return review;
  const whole = { ...review, sections: composeSections(lines, review) };
  return storedBytes(whole) <= MAX_REVIEW_BYTES ? whole : review;
}
