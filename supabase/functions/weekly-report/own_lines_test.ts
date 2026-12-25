// OI-754: the headline and the line about the 7 days before are the code's words (docs/plans/weekly-report-line-by-code.md).
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { briefHeadline, weekBeforeLine, withOwnLines } from "./own_lines.ts";

/** Saturday, 26 December 2026, 09:30 IST: the report's days are 20 to 26, the 7 before them 13 to 19. */
const NOW = new Date("2026-12-26T04:00:00Z");
const HEAD = "Sunday brief — Saturday, 26 December. Stand to.";
const LINE = "The 7 days before (13 to 19 December): 3 of 4 planned sessions completed.";

Deno.test("the headline says the IST day, on both sides of its midnight", () => {
  assertEquals(briefHeadline(NOW), HEAD);
  assertEquals(briefHeadline(new Date("2026-12-26T18:29:59Z")), HEAD); // 23:59:59
  assertEquals(briefHeadline(new Date("2026-12-26T18:30:00Z")), "Sunday brief — Sunday, 27 December. Stand to.");
  assertEquals(briefHeadline(new Date("2026-12-25T18:30:00Z")), HEAD); // 00:00
});

Deno.test("the headline over 400 days: the weekday and the date of the calendar, each month's name", () => {
  const seen = new Set<string>();
  for (let i = 0; i < 400; i++) {
    const at = new Date(Date.UTC(2027, 10, 1, 4) + i * 86400000); // 2028 has a 29 February
    const en = (parts: Intl.DateTimeFormatOptions) => new Intl.DateTimeFormat("en-US", { timeZone: "Asia/Kolkata", ...parts }).format(at);
    const month = en({ month: "long" });
    assertEquals(briefHeadline(at), `Sunday brief — ${en({ weekday: "long" })}, ${en({ day: "numeric" })} ${month}. Stand to.`);
    seen.add(month);
  }
  assertEquals(seen.size, 12);
});

Deno.test("the line: both numbers, one of them, none", () => {
  const sessions = "3 of 4 planned sessions completed", protein = "96g protein a day on average over 5 full days";
  assertEquals(weekBeforeLine(sessions, protein, NOW), `The 7 days before (13 to 19 December): ${sessions}, and ${protein}.`);
  assertEquals(weekBeforeLine(sessions, "", NOW), LINE);
  assertEquals(weekBeforeLine("", protein, NOW), `The 7 days before (13 to 19 December): ${protein}.`);
  assertEquals(weekBeforeLine("", "", NOW), "");
});

Deno.test("the line's dates: over the end of a month and of a year, and by the IST day", () => {
  const dates = (at: string) => weekBeforeLine("x", "", new Date(at)).match(/\((.*)\)/)![1];
  assertEquals(dates("2027-01-09T04:00:00Z"), "27 December to 2 January");
  assertEquals(dates("2027-01-13T04:00:00Z"), "31 December to 6 January");
  assertEquals(dates("2027-01-14T04:00:00Z"), "1 to 7 January");
  assertEquals(dates("2026-12-26T18:29:59Z"), "13 to 19 December");
  assertEquals(dates("2026-12-26T18:30:00Z"), "14 to 20 December");
});

Deno.test("the model's text stands unchanged between the two", () => {
  const body = [
    "Last week verdict:", "— Sessions: 0 of 4 completed. Verdict: Absent.", "— Volume: 0 sets completed.",
    "— Nutrition: 70g protein average.", "", "This week mission:", "— Sessions scheduled: 4.", "", "Carry on.",
  ].join("\n");
  assertEquals(withOwnLines(body, HEAD, LINE), `${HEAD}\n\n${body}\n\n${LINE}`);
  assertEquals(withOwnLines(`\n ${body}\n\n`, HEAD, LINE), `${HEAD}\n\n${body}\n\n${LINE}`);
  for (const end of ["\r\n", "\r", "\u0085", "\u2028", "\u2029"]) {
    assertEquals(withOwnLines(`Sunday brief — 25 May.\n\n${body}`.replaceAll("\n", end), HEAD, LINE), `${HEAD}\n\n${body}\n\n${LINE}`);
  }
  assertEquals(withOwnLines(body, HEAD, ""), `${HEAD}\n\n${body}`);
  assertEquals(withOwnLines("No data this week.", HEAD, LINE), `${HEAD}\n\nNo data this week.\n\n${LINE}`);
  assertEquals(withOwnLines("a $& b", "$&", "$1"), "$&\n\na $& b\n\n$1");
});

Deno.test("a headline the model wrote all the same goes, whatever date it names", () => {
  for (const first of [
    HEAD, "Sunday brief — 26 December. Stand to.", "Sunday brief — Sunday 25 May", "SUNDAY BRIEF - 26th of December 2026.  Stand to",
    "**Sunday brief — Sat. 26 Dec. Stand to.**", '"Sunday brief: Fri, 25 Sept."', "## Sunday Strategic Brief", "1. Sunday brief — Thurs 24 Dec.\nStand to.",
    "Sunday brief — 26 December.\n\n———\nStand to.", "Sunday brief\n26 December 2026", "26th of December", "Saturday",
  ]) assertEquals(withOwnLines(`${first}\n\nVerdict: Solid.\nStand to.`, HEAD, ""), `${HEAD}\n\nVerdict: Solid.\nStand to.`, first);
});

Deno.test("a first line that says anything more stays whole", () => {
  for (const first of [
    "Sunday brief — 26 December, and a promotion to Petty Officer earned. Stand to.", "Sunday brief — 26 December. Sessions: 3 of 4.",
    "Stand to. 3 sessions done.", "Sunday was the best day.", "रविवार 26 December", "Mayday: 4.", "Into the brief.", "3 of 4 to go", "3 of 4", "4",
    "To the 4th", "Kumar:", "Sunday: 3 of 4", "May 3  OF 4.", "Mon 2 of 3\nTue 1 of 1",
  ]) assertEquals(withOwnLines(`${first}\nCarry on.`, HEAD, ""), `${HEAD}\n\n${first}\nCarry on.`, first);
});

Deno.test("no report in it: nothing, nothing but a headline, or no text at all", () => {
  for (const none of ["", "  \n ", "———", "```\n```", "Sunday brief — 26 December.\nStand to.", undefined, null, 12, ["a"], { a: 1 }]) {
    assertEquals(withOwnLines(none, HEAD, LINE), "", `${none}`);
  }
});

Deno.test("no part of a date is read in the machine's own zone (source)", async () => {
  // Supabase runs in UTC and GitHub's tests in IST: neither would show it.
  const source = await Deno.readTextFile(new URL("./own_lines.ts", import.meta.url));
  assertEquals(source.match(/\.get(?!UTC)(?:Day|Date|Month|FullYear|Hours)\(/g), null);
  assertEquals(source.match(/\.getUTC(?:Day|Date|Month)\(/g)?.length, 3);
});
