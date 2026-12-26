// weekly-report/own_lines.ts: what the code itself writes into the report (OI-754, docs/plans/weekly-report-line-by-code.md).
//
// The headline, because the model, asked to copy a date, left out the weekday or wrote another day or month. The 7 days
// before, because the model, told both weeks and asked not to compare, wrote "protein intake trending down" and made the
// earlier number a target. So the model is told neither, and its own text stays as it wrote it between the two.

import { istDatesEnding } from "../_shared/exercise_day.ts";

// Own names, not Intl: the words and their order would be those of whatever locale data the server carries.
const WEEKDAYS = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
const MONTHS = [
  "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December",
];

/** An IST date ('YYYY-MM-DD') in words. */
function named(date: string): { weekday: string; day: string; month: string } {
  const at = new Date(`${date}T00:00:00Z`);
  return { weekday: WEEKDAYS[at.getUTCDay()], day: `${at.getUTCDate()}`, month: MONTHS[at.getUTCMonth()] };
}

/** "Sunday brief — Saturday, 26 December. Stand to." for the IST day of [now]. */
export function briefHeadline(now: Date): string {
  const { weekday, day, month } = named(istDatesEnding(1, now)[0]);
  return `Sunday brief — ${weekday}, ${day} ${month}. Stand to.`;
}

/**
 * "The 7 days before (12 to 18 December): 3 of 4 planned sessions completed, and 96g protein a day on average over 5
 * full days." or "". With the dates, for the report's own days are called "last week" in it.
 */
export function weekBeforeLine(sessions: string, protein: string, now: Date): string {
  const parts = [sessions, protein].filter((part) => part !== "");
  if (parts.length === 0) return "";
  const dates = istDatesEnding(14, now);
  const first = named(dates[0]), last = named(dates[6]);
  const from = first.month === last.month ? first.day : `${first.day} ${first.month}`;
  return `The 7 days before (${from} to ${last.day} ${last.month}): ${parts.join(", and ")}.`;
}

/** A word that makes a line a headline: the brief's name, or a day or month. */
const HEADLINE_NAME =
  /^(?:sunday|strategic|brief|stand|(?:mon|tues?|wed(?:nes)?|thu(?:rs?)?|fri|sat(?:ur)?|sun)(?:day)?|jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)$/;
/** What may stand beside it: "of", "26th", "2026". On its own ("3 of 4") it says something. */
const HEADLINE_FILLER = /^(?:to|the|of|for|\d+(?:st|nd|rd|th)?)$/;

/** Whether a first line is only a headline the model wrote all the same, or holds no word at all. A count is never one. */
function isHeadline(line: string): boolean {
  if (/\d\s+of\s+\d/i.test(line)) return false; // "Sunday: 3 of 4"
  const words = line.toLowerCase().match(/[\p{L}\p{N}]+/gu) ?? [];
  return words.length === 0 ||
    (words.some((word) => HEADLINE_NAME.test(word)) &&
      words.every((word) => HEADLINE_NAME.test(word) || HEADLINE_FILLER.test(word)));
}

/**
 * The model's finished text between the code's headline and the line about the 7 days before. "" when there is no report
 * in it (no text, nothing, or nothing but a headline): the handler then sends no report.
 */
export function withOwnLines(text: unknown, headline: string, before: string): string {
  if (typeof text !== "string") return "";
  const lines = text.trim().split(/\r\n|[\n\r\u0085\u2028\u2029]/);
  while (lines.length > 0 && isHeadline(lines[0])) lines.shift();
  if (lines.length === 0) return "";
  return [headline, lines.join("\n"), before].filter((part) => part !== "").join("\n\n");
}
