/**
 * Shared OneSignal push notification helper.
 *
 * Used by all cron Edge Functions (streak-guardian, expiry-reminder,
 * morning-alert, weekly-recap-ready) to send push notifications.
 *
 * Requires ONESIGNAL_APP_ID and ONESIGNAL_REST_API_KEY env vars.
 */

const ONESIGNAL_APP_ID = Deno.env.get("ONESIGNAL_APP_ID")!;
const ONESIGNAL_REST_API_KEY = Deno.env.get("ONESIGNAL_REST_API_KEY")!;

/**
 * The screens a tap can open. The app's half is `kPushScreens` (lib/core/router/push_tap.dart): a new name goes into
 * both, and an app that does not know it opens nothing.
 */
export type PushScreen = "/home" | "/train" | "/ai_coach" | "/profile" | "/profile/reports" | "/profile/recap";

/** A place on that screen. The app's half is `kPushSpots`: a new one goes into both; an app that does not know it opens the screen. */
export type PushSpot = "log_weight" | "ai_report" | "subscription";

export interface PushNotificationParams {
  /** Supabase user UUID (mapped to OneSignal external_id). */
  userId: string;
  /** Notification title (bold heading). */
  title: string;
  /** Notification body message. */
  message: string;
  /** The screen a tap opens. */
  screen?: PushScreen;
  /** The place on it the message is about. */
  spot?: PushSpot;
  /** The rank a promotion is about: the app celebrates it first. */
  rank?: string;
  /** Give up waiting for the answer after this long (it then reads `unknown`); absent = wait. */
  timeoutMs?: number;
}

/**
 * What became of a push. `refused`: it was definitely not taken (no credentials, or a 4xx answer other than 408).
 * `unknown`: it may have been taken (the request threw, 408, or a 5xx: a gateway can fail after the push went through).
 */
export type PushResult = "sent" | "refused" | "unknown";

/**
 * Send a push notification to a single user via OneSignal.
 *
 * Uses `include_aliases` with `external_id` targeting, which maps
 * to the Supabase UUID set via `OneSignal.login(user.id)` on the
 * Flutter client.
 *
 * @returns true if the API call succeeded (2xx), false otherwise.
 */
export async function sendPushNotification(params: PushNotificationParams): Promise<boolean> {
  return await sendPushNotificationDetailed(params) === "sent";
}

/** `sendPushNotification`, telling a definite refusal from an answer nobody got (AS7: only the first may be retried). */
export async function sendPushNotificationDetailed({
  userId,
  title,
  message,
  screen,
  spot,
  rank,
  timeoutMs,
}: PushNotificationParams): Promise<PushResult> {
  if (!ONESIGNAL_APP_ID || !ONESIGNAL_REST_API_KEY) {
    console.warn("OneSignal credentials not configured — skipping push.");
    return "refused";
  }

  try {
    const payload: Record<string, unknown> = {
      app_id: ONESIGNAL_APP_ID,
      include_aliases: { external_id: [userId] },
      target_channel: "push",
      headings: { en: title },
      contents: { en: message },
    };

    if (screen) {
      payload.data = {
        screen,
        ...(spot ? { spot } : {}),
        ...(rank ? { rank } : {}),
        // The app shows the message in the chat of this user, so the coach never opens without what it said.
        ...(screen === "/ai_coach" ? { chat_for: userId } : {}),
      };
    }

    const response = await fetch(
      "https://onesignal.com/api/v1/notifications",
      {
        method: "POST",
        headers: {
          Authorization: `Basic ${ONESIGNAL_REST_API_KEY}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify(payload),
        ...(timeoutMs ? { signal: AbortSignal.timeout(timeoutMs) } : {}),
      },
    );

    if (!response.ok) {
      const errorBody = await response.text();
      console.error(
        `OneSignal push failed for user ${userId}: ${response.status} — ${errorBody}`,
      );
      return response.status >= 400 && response.status < 500 && response.status !== 408 ? "refused" : "unknown";
    }

    return "sent";
  } catch (err) {
    console.error(`OneSignal push error for user ${userId}:`, err);
    return "unknown";
  }
}
