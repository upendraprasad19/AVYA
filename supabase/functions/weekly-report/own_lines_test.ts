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
  assertEquals(withOwnLines(body.replaceAll("\n", "\r\n"), HEAD, LINE), `${HEAD}\n\n${body}\n\n${LINE}`);
  assertEquals(withOwnLines(body, HEAD, ""), `${HEAD}\n\n${body}`);
  assertEquals(withOwnLines("No data this week.", HEAD, LINE), `${HEAD}\n\nNo data this week.\n\n${LINE}`);
  assertEquals(withOwnLines("a $& b", "$&", "$1"), "$&\n\na $& b\n\n$1");
});

Deno.test("a headline the model wrote all the same goes, whatever date it names", () => {
  for (const first of [
    HEAD, "Sunday brief — 26 December. Stand to.", "Sunday brief — Sunday 25 May", "SUNDAY BRIEF - 26th of December 2026.  Stand to",
    "**Sunday brief — Sat. 26 Dec. Stand to.**", '"Sunday brief: Fri, 25 Sept."', "## Sunday Strategic Brief", "1. Sunday brief — Thurs 24 Dec.\nStand to.",
    "Sunday brief — 26 December.\n\n———\nStand to.",
  ]) assertEquals(withOwnLines(`${first}\n\nVerdict: Solid.\nStand to.`, HEAD, ""), `${HEAD}\n\nVerdict: Solid.\nStand to.`, first);
});

Deno.test("a first line that says anything more stays whole", () => {
  for (const first of [
    "Sunday brief — 26 December, and a promotion to Petty Officer earned. Stand to.", "Sunday brief — 26 December. Sessions: 3 of 4.",
    "Stand to. 3 sessions done.", "Sunday was the best day.", "रविवार 26 December", "Mayday: 0 of 4.", "Into the brief.", "3 of 4 to go",
  ]) assertEquals(withOwnLines(`${first}\nCarry on.`, HEAD, ""), `${HEAD}\n\n${first}\nCarry on.`, first);
});

Deno.test("no report in it: nothing is added, and what is no text is left alone", () => {
  assertEquals(withOwnLines("  \n ", HEAD, LINE), "");
  assertEquals(withOwnLines("Sunday brief — 26 December.\nStand to.", HEAD, LINE), "Sunday brief — 26 December.\nStand to.");
  for (const other of [undefined, null, 12, ["a"], { a: 1 }]) assertEquals(withOwnLines(other, HEAD, LINE), other);
});
