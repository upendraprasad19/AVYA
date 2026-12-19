// The Monday weigh-in and photo reminder (weight photo timeline, slice 4,
// founder decision D15): one sentence, once a week, folded into the morning
// push when there is one and sent alone when the user turned the morning
// check-in off. Pure: no I/O, no clock, no env.

/** The Monday sentence. States no number and no rule the app shows. */
export const MONDAY_REMINDER_TEXT =
  "New week: log your weight and add this week's photo.";

export type MorningPush = {
  body: string;
  type: "morning_brief" | "weekly_checkin_reminder";
  /** True when the Monday sentence was added to the morning alert. */
  folded: boolean;
};

/** Kill switch `DISABLE_WEEKLY_CHECKIN_REMINDER`: exactly lowercase `"true"`. */
export function weeklyCheckinKillSwitchOn(raw: string | undefined): boolean {
  return raw === "true";
}

/** What DELIVER sends to one user this run, or null for nothing. */
export function morningPushFor(input: {
  /** `snapshot_json.morning_alert`. */
  alert: unknown;
  /** The `morning_checkin` preference. */
  morningEnabled: boolean;
  /** The `weekly_checkin_reminder` preference. */
  reminderEnabled: boolean;
  /** Monday in IST. */
  isMonday: boolean;
  /** The kill switch. */
  reminderOff: boolean;
}): MorningPush | null {
  // Any non-empty text is an alert, blank-looking or not, exactly as the
  // deliver path judged it before this rule existed (`if (!alertMsg) return`).
  // A value that is not text is no alert (generate only ever writes text).
  const alert = typeof input.alert === "string" && input.alert !== ""
    ? input.alert
    : null;
  const withAlert = alert !== null && input.morningEnabled;
  const withReminder = input.isMonday && input.reminderEnabled &&
    !input.reminderOff;
  if (withAlert && withReminder) {
    return {
      body: `${alert} ${MONDAY_REMINDER_TEXT}`,
      type: "morning_brief",
      folded: true,
    };
  }
  if (withAlert) return { body: alert!, type: "morning_brief", folded: false };
  if (withReminder) {
    return {
      body: MONDAY_REMINDER_TEXT,
      type: "weekly_checkin_reminder",
      folded: false,
    };
  }
  return null;
}
