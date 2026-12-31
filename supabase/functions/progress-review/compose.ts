/**
 * Writes a Progress Review from checked findings (AS6c, OI-300). Pure: no clock, no network, no user text but the lift
 * names inside the typed values. The order of the catalogue is the priority.
 */
import { CATALOGUE, CONTRACT_VERSION, type Finding, type Group, type Kind } from "./contract.ts";
import type { Section } from "./sections.ts";
import type { Since } from "./since.ts";

const MAX_PER_KIND: Record<Kind, number> = { win: 3, watchout: 3, note: 4 };
const MAX_NEXT = 3;

/**
 * Not in a review that is reduced for safety: no goal and no weight, and no remark about how somebody eats or logs food.
 * The flags stand for users such a remark can hurt.
 */
const NOT_WHEN_REDUCED: Group[] = ["goal", "weight", "logging", "protein"];

export interface ReviewText {
  finding_id: string;
  /** With `{{name}}` placeholders; the app fills them from the finding's values in the user's units. */
  text: string;
}

export interface Review {
  contract_version: number;
  source: "template";
  /** For safety: no goal, weight or food talk in it, and not stored. */
  reduced: boolean;
  headline: ReviewText;
  wins: ReviewText[];
  watchouts: ReviewText[];
  notes: ReviewText[];
  next_four_weeks: ReviewText[];
  findings: { id: string; code: string; kind: Kind; values: Record<string, unknown> }[];
  numbers_from: "device";
  doctor_line: true;
  /** Written in the catalogue's `other` words; not there = in the first ones (AS6e-2a). */
  wording?: "other";
  since?: Since;
  /** Not there = the app that asked knows none, or they are switched off (OI-793). */
  sections?: Section[];
}

/** Null when no win and no watch-out is left: notes alone are no review. */
export function composeReview(findings: Finding[], opts: { reduced: boolean; wording?: Review["wording"] }): Review | null {
  const codes = Object.keys(CATALOGUE);
  const usable = findings
    .filter((f) => !(opts.reduced && NOT_WHEN_REDUCED.includes(CATALOGUE[f.code].group)))
    .sort((a, b) => codes.indexOf(a.code) - codes.indexOf(b.code)); // stable: the app's order inside one code

  const of = (kind: Kind) => usable.filter((f) => CATALOGUE[f.code].kind === kind).slice(0, MAX_PER_KIND[kind]);
  const [wins, watchouts, notes] = [of("win"), of("watchout"), of("note")];
  const shown = [...wins, ...watchouts, ...notes];
  if (wins.length + watchouts.length === 0) return null;

  const id = (f: Finding) => `f${shown.indexOf(f) + 1}`;
  const words = (f: Finding) => opts.wording ? CATALOGUE[f.code].other : CATALOGUE[f.code];
  const line = (f: Finding): ReviewText => {
    const complete = Object.keys(CATALOGUE[f.code].values).every((name) => name in f.values);
    return { finding_id: id(f), text: complete ? words(f).text : words(f).text_without! };
  };

  return {
    contract_version: CONTRACT_VERSION,
    source: "template",
    reduced: opts.reduced,
    headline: line(shown[0]),
    wins: wins.map(line),
    watchouts: watchouts.map(line),
    notes: notes.map(line),
    next_four_weeks: [...watchouts, ...wins]
      .filter((f) => words(f).next)
      .slice(0, MAX_NEXT)
      .map((f) => ({ finding_id: id(f), text: words(f).next! })),
    findings: shown.map((f) => ({ id: id(f), code: f.code, kind: CATALOGUE[f.code].kind, values: f.values })),
    numbers_from: "device",
    doctor_line: true,
    wording: opts.wording,
  };
}
