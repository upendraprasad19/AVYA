// weekly-report/own_lines.ts: what the code itself writes into the report (OI-754, docs/plans/weekly-report-line-by-code.md).
//
// The headline, because the model, asked to copy a date, left out the weekday or wrote another day or month. The 7 days
// before, because the model, told both weeks and asked not to compare, wrote "protein intake trending down" and made the
// earlier number a target. So the model is told neither, and its own text stays as it wrote it between the two.

import { istDatesEnding } from "../_shared/exercise_day.ts";

const day = (at: Date, parts: Intl.DateTimeFormatOptions) =>
  new Intl.DateTimeFormat("en-IN", { timeZone: "Asia/Kolkata", ...parts }).format(at);

/** "Sunday brief — Saturday, 26 December. Stand to." for the IST day of [now]. */
export function briefHeadline(now: Date): string {
  return `Sunday brief — ${day(now, { weekday: "long", day: "numeric", month: "long" })}. Stand to.`;
}

/**
 * "The 7 days before (12 to 18 December): 3 of 4 planned sessions completed, and 96g protein a day on average over 5
 * full days." or "". With the dates, for the report's own days are called "last week" in it.
 */
export function weekBeforeLine(sessions: string, protein: string, now: Date): string {
  const parts = [sessions, protein].filter((part) => part !== "");
  if (parts.length === 0) return "";
  const [first, last] = [0, 6].map((i) => new Date(`${istDatesEnding(14, now)[i]}T06:00:00Z`));
  const full = (at: Date) => day(at, { day: "numeric", month: "long" });
  const from = full(first).split(" ")[1] === full(last).split(" ")[1] ? day(first, { day: "numeric" }) : full(first);
  return `The 7 days before (${from} to ${full(last)}): ${parts.join(", and ")}.`;
}

/** The words a headline can be made of. A line that holds another word says something, and stays. */
const HEADLINE_WORD =
  /^(?:sunday|strategic|brief|stand|to|the|of|for|\d+(?:st|nd|rd|th)?|(?:mon|tues?|wed(?:nes)?|thu(?:rs?)?|fri|sat(?:ur)?|sun)(?:day)?|jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)$/;

/** The model's finished text between the code's headline and the line about the 7 days before. */
export function withOwnLines(text: unknown, headline: string, before: string): unknown {
  if (typeof text !== "string") return text;
  const lines = text.trim().split(/\r?\n/);
  // A headline the model wrote all the same goes, with the empty lines after it.
  while (lines.length > 0 && (lines[0].toLowerCase().match(/[\p{L}\p{N}]+/gu) ?? []).every((word) => HEADLINE_WORD.test(word))) lines.shift();
  // Nothing but a headline is no report, and gets no line of its own.
  if (lines.length === 0) return text.trim();
  return [headline, lines.join("\n"), before].filter((part) => part !== "").join("\n\n");
}
