// Weight photo timeline, slice 4 (D15): the pure Monday rule, every input row against an independent oracle.
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { MONDAY_REMINDER_TEXT, morningPushFor, weeklyCheckinKillSwitchOn } from "./monday_reminder.ts";

const SENTENCE = "New week: log your weight and add this week's photo.";
const ALERT = "Good morning Rahul! Push Day is scheduled today.";

Deno.test("the sentence is the approved one, word for word", () => {
  assertEquals(MONDAY_REMINDER_TEXT, SENTENCE);
});

// The oracle is a lookup table keyed on the two facts the user can see (is there a morning text for me, is the
// Monday sentence for me), written out by hand rather than derived the way the code derives it.
const EXPECTED: Record<string, { body: string; type: string; folded: boolean } | null> = {
  "alert+sentence": { body: `${ALERT} ${SENTENCE}`, type: "morning_brief", folded: true },
  "alert": { body: ALERT, type: "morning_brief", folded: false },
  "sentence": { body: SENTENCE, type: "weekly_checkin_reminder", folded: false },
  "nothing": null,
};

Deno.test("all 48 rows: alert (present, empty, absent) x morning x reminder x Monday x kill switch", () => {
  let rows = 0;
  const seen = new Set<string>();
  for (const alert of [ALERT, "", undefined]) {
    for (const morningEnabled of [true, false]) {
      for (const reminderEnabled of [true, false]) {
        for (const isMonday of [true, false]) {
          for (const reminderOff of [true, false]) {
            rows++;
            const getsAlert = alert === ALERT && morningEnabled;
            let getsSentence = true;
            if (!isMonday) getsSentence = false;
            if (!reminderEnabled) getsSentence = false;
            if (reminderOff) getsSentence = false;
            const key = getsAlert ? (getsSentence ? "alert+sentence" : "alert") : (getsSentence ? "sentence" : "nothing");
            seen.add(key);
            assertEquals(
              morningPushFor({ alert, morningEnabled, reminderEnabled, isMonday, reminderOff }),
              EXPECTED[key],
              JSON.stringify({ alert, morningEnabled, reminderEnabled, isMonday, reminderOff }),
            );
          }
        }
      }
    }
  }
  assertEquals(rows, 48);
  assertEquals([...seen].sort(), ["alert", "alert+sentence", "nothing", "sentence"]);
});

Deno.test("off Monday, or with the kill switch, the answer is the alert as stored or nothing (today's sends)", () => {
  for (const [isMonday, reminderOff] of [[false, false], [false, true], [true, true]] as const) {
    for (const reminderEnabled of [true, false]) {
      assertEquals(
        morningPushFor({ alert: ALERT, morningEnabled: true, reminderEnabled, isMonday, reminderOff }),
        { body: ALERT, type: "morning_brief", folded: false },
      );
      assertEquals(morningPushFor({ alert: ALERT, morningEnabled: false, reminderEnabled, isMonday, reminderOff }), null);
      assertEquals(morningPushFor({ alert: "", morningEnabled: true, reminderEnabled, isMonday, reminderOff }), null);
    }
  }
});

Deno.test("a whitespace alert is still an alert, as before the rule (sent as stored)", () => {
  for (const alert of ["   ", "\n\t"]) {
    assertEquals(
      morningPushFor({ alert, morningEnabled: true, reminderEnabled: true, isMonday: false, reminderOff: false }),
      { body: alert, type: "morning_brief", folded: false },
    );
    assertEquals(
      morningPushFor({ alert, morningEnabled: true, reminderEnabled: true, isMonday: true, reminderOff: false }),
      { body: `${alert} ${SENTENCE}`, type: "morning_brief", folded: true },
    );
  }
});

Deno.test("an alert that is not text is no alert: the sentence alone on Monday, nothing otherwise", () => {
  for (const alert of [42, null, { text: "x" }, ["x"], true]) {
    assertEquals(
      morningPushFor({ alert, morningEnabled: true, reminderEnabled: true, isMonday: true, reminderOff: false }),
      { body: SENTENCE, type: "weekly_checkin_reminder", folded: false },
      String(alert),
    );
    assertEquals(
      morningPushFor({ alert, morningEnabled: true, reminderEnabled: true, isMonday: false, reminderOff: false }),
      null,
      String(alert),
    );
  }
});

Deno.test("the alert is sent as stored (no trim) and joined to the sentence by one space", () => {
  const p = morningPushFor({ alert: " Hi. ", morningEnabled: true, reminderEnabled: true, isMonday: true, reminderOff: false });
  assertEquals(p?.body, ` Hi.  ${SENTENCE}`);
  const q = morningPushFor({ alert: " Hi. ", morningEnabled: true, reminderEnabled: false, isMonday: true, reminderOff: false });
  assertEquals(q?.body, " Hi. ");
});

Deno.test("kill switch: exactly lowercase true", () => {
  assertEquals(weeklyCheckinKillSwitchOn("true"), true);
  for (const v of [undefined, "", "TRUE", "True", "1", "yes", " true", "false"]) {
    assertEquals(weeklyCheckinKillSwitchOn(v), false, String(v));
  }
});
