# Weight photo timeline, slice 4: the Monday reminder

Programme board `docs/plans/weight-photo-timeline.md`, founder decision **D15**: "Monday
reminder: one push every Monday morning for weigh-in plus photo, off switch in settings. Folded
into any other morning push that day."

Tier: `platform` (`supabase/functions/morning-alert/**`, `supabase/functions/_shared/**`,
`lib/features/profile/services/notification_prefs_repository.dart`). Two plan-review rounds,
a B-pass, a plan-review record. Execution inline, one worktree (`weight-photo-monday-reminder`).
Not a bug fix. No migration, no new cron job, no new table. **Live steps, each with the
founder's own go:** the `morning-alert` deploy (and a dry run before it). The app half (the
settings switch) ships in the next APK build; the server half is inert for a user until
deployed.

## 1. What the user gets

- Every Monday morning, at the time the morning check-in already arrives (the user's wake-up
  quarter, 07:00 when none is set), the morning push ends with one more sentence:
  `New week: log your weight and add this week's photo.`
- A user who has turned the morning check-in OFF still gets that sentence on Mondays, alone, as
  its own push (D15: "one push every Monday morning"), unless the new switch is off.
- Settings > Notifications gains one switch, **Monday weigh-in and photo** (on by default).
  Off: no sentence and no Monday-only push. The morning check-in is unaffected.
- Never two pushes: the sentence rides inside the morning push when there is one (D15: "folded
  into any other morning push that day").
- Free and PRO alike (a free user's one photo a week is exactly the Monday photo).

Readings for the founder (not blocking): (1) the reminder goes to users the morning job already
knows (active in the last 7 days); an inactive user gets the existing "come back" push instead.
(2) It is sent even when the user already weighed in or added a photo earlier that Monday
morning (the job does not read those tables; one sentence, once a week). (3) On by default for
everyone, including existing accounts. (4) The tap opens Home, where the weight sheet and its
photo check-in row are.

## 2. Ground truth (base `main`; verify every line)

- `supabase/functions/morning-alert/index.ts`: two modes. GENERATE (02:00 IST) writes the text
  to `user_daily_snapshots.snapshot_json.morning_alert` for users active in the last 7 days.
  DELIVER (every 15 minutes, 03:30 to 12:29 IST) asks the RPC `morning_alert_pick_quarter` for
  today's snapshot rows whose user's `wake_up_time` falls in the current quarter (07:00 for
  none), fetches the chunk's preferences (`fetchNotificationPrefs`), and per user: returns when
  `snapshot_json.morning_alert` is empty; returns when `isNotificationEnabled(prefs, uid,
  "morning_checkin")` is false; returns on `shouldSendProactive(..., "morning_brief")` false;
  a dry run counts `wouldSend`; else `sendPushToUser(deps, uid, "ICANBEFITTER", alertMsg)` and,
  when it succeeded, marks the proactive slot (and a Telegram copy when connected).
- `_shared/notification_prefs.ts` `isNotificationEnabled`: false ONLY when the stored entry
  has `enabled === false`; a missing user, key or entry sends.
- `_shared/proactive_dedup.ts`: the `ProactiveType` union and a single slot per user (the same
  type on the same IST day is refused; there is no cross-type cap and no push log).
- `_shared/ist_date.ts`: `istDayOfWeek` (Sunday = 0), `istDateStr`.
- Client: `lib/features/profile/services/notification_prefs_repository.dart` (`allKeys`, ten
  keys; `emissionMap()` emits every key, default enabled), settings rows in
  `lib/features/profile/screens/notification_settings_screen.dart` (`_NotificationRow`), the
  Profile tab's "N/M enabled" count from `controllableKeys`.
- Pins a new key must satisfy: `test/contracts/notification_prefs_parity_test.dart` (the count
  `allKeys.length == 10`; every client key is a quoted string in the `ProactiveType` union or
  its legacy-name map), `test/contracts/notification_prefs_server_guard_test.dart`
  (`_guardOwner`: every key is guarded in its owning function), the registry concepts
  `notification_preferences` and `notification_cron_eligibility_and_pro_gate`.
- Rule 25 registry `docs/architecture/coach-one-rule.md`: `fn:morning-alert` rows; the new
  sentence states no number and no rule the app shows.
- Deno tests next to the function: `handler_test.ts`, `index_test.ts`, `today_facts_test.ts`;
  CI runs `deno test --no-check --allow-all --node-modules-dir=auto supabase/functions/`.
- The handler has a seam (`handler(req, deps)`), a strict body and `{"dry_run": true}`.

## 3. Design

### 3.1 One pure rule: `supabase/functions/morning-alert/monday_reminder.ts`

```ts
export const WEEKLY_CHECKIN_PREF_KEY = "weekly_checkin_reminder";
export const MONDAY_REMINDER_TEXT =
  "New week: log your weight and add this week's photo.";

/** What DELIVER sends to one user, or null. */
export function morningPushFor(input: {
  alert: string | undefined;      // snapshot_json.morning_alert
  morningEnabled: boolean;        // the morning_checkin preference
  reminderEnabled: boolean;       // the weekly_checkin_reminder preference
  isMonday: boolean;              // IST
  reminderOff: boolean;           // the kill switch
}): { body: string; type: "morning_brief" | "weekly_checkin_reminder" } | null;
```

- `withAlert = alert is a non-empty string && morningEnabled`;
  `withReminder = isMonday && reminderEnabled && !reminderOff`.
- both: `{ body: alert + " " + MONDAY_REMINDER_TEXT, type: "morning_brief" }`;
- only the alert: `{ body: alert, type: "morning_brief" }` (today's behaviour, byte for byte);
- only the reminder: `{ body: MONDAY_REMINDER_TEXT, type: "weekly_checkin_reminder" }`;
- neither: null.

`isMonday` = `istDayOfWeek(now) === 1`, computed once per run from the run's own `now`.

### 3.2 DELIVER uses it

The three early returns (empty alert, the `morning_checkin` preference) are replaced by ONE
call of `morningPushFor`; null returns. The dedup asks `shouldSendProactive(..., push.type)`
and the mark after a successful push stamps `push.type`; the dry-run count, the push call
(`sendPushToUser(deps, uid, "ICANBEFITTER", push.body)`), the Telegram copy and the telemetry
are unchanged. With the kill switch on, or on any day but Monday, the function's output for
every input is what it is today.

`ProactiveType` gains `"weekly_checkin_reminder"` (the reminder-only push dedups on its own
type; a folded push stays `morning_brief`). Because the slot holds ONE type per user, a later
push of another type that Monday overwrites it; the next quarter's run does not pick the user
again (the RPC selects by the wake-up quarter), so no second reminder follows. Reviewer: verify.

Kill switch: env `DISABLE_WEEKLY_CHECKIN_REMINDER` (exactly `"true"`), read once per run in
the handler, logged in the run's summary line as `weekly_checkin_reminder=<on|off>`.

GENERATE is not changed. A user with an empty `morning_alert` still has a snapshot row only if
generate wrote one; the reminder reaches exactly the users DELIVER iterates today.

### 3.3 The app's switch

- `NotificationPrefsRepository`: a new key `weekly_checkin_reminder` in `allKeys` (eleven),
  not PRO-only, default enabled; it travels with the others (`emissionMap`, the merge RPC).
- `notification_settings_screen.dart`: one `_NotificationRow` directly under "Morning
  Check-in": title `Monday Weigh-in & Photo`, an icon in the row style, no time picker.
- Copy stays in the screen as its siblings' titles do.

### 3.4 Registries and pins

- `notification_prefs_parity_test.dart`: the count becomes 11; the new key is in the union.
- `notification_prefs_server_guard_test.dart`: `_guardOwner['weekly_checkin_reminder'] =
  morning-alert`; the guard it looks for is the literal
  `isNotificationEnabled(deliverPrefs, snap.user_id, WEEKLY_CHECKIN_PREF_KEY)` or the quoted
  key, whichever shape that test reads (reviewer: name the exact shape).
- `docs/architecture/coach-one-rule.md`: a `fn:morning-alert` row for the Monday sentence,
  `none:` (it states nothing the app shows).
- `docs/sot_registry.yaml` `notification_preferences`: the new key in its key list.
- `supabase/functions/CLAUDE.md` row `morning_alert_today_facts` gains the Monday sentence and
  the switch; `lib/features/profile/CLAUDE.md` the settings row; `docs/naming_conventions.md`
  the key.

## 4. Risks

| Risk | Cover |
|---|---|
| A user gets two pushes on Monday morning | One decision per user per run (`morningPushFor`); the folded push is ONE push; the reminder-only push has its own dedup type. Handler test: one `sendPush` call per user in each of the four cases. |
| The morning push changes on other days, or with the switch off | `morningPushFor` returns the alert unchanged; a golden handler test runs Tuesday and Monday-with-kill-switch against today's expected sends. |
| A user who turned the morning check-in off is surprised by a Monday push | Stated in section 1 (D15's wording), the new switch is beside the morning one, and the release note says so. Founder reading. |
| The preference key drifts between client and server | One literal on each side, pinned by the two parity tests; the server constant is imported by the handler. |
| The push names something the app does not have | The sentence says "log your weight and add this week's photo": both are on the weight sheet for every user (slice 1). |
| A deploy from a stale tree rolls back main's function | The deploy protocol's `git diff` check before the deploy (functions CLAUDE.md), from `main` after the merge. |

## 5. Tests

1. `supabase/functions/morning-alert/monday_reminder_test.ts` (pure): the full truth table of
   `morningPushFor` (alert present / empty / undefined x morning on / off x reminder on / off
   x Monday / not x kill switch), with the exact body and type of each outcome.
2. `handler_test.ts` additions (the existing fake deps): on a Monday run, user A (morning on,
   reminder on) gets ONE push whose body ends with the sentence; B (morning off, reminder on)
   gets the sentence alone and is marked `weekly_checkin_reminder`; C (reminder off) gets the
   plain alert; D (both off) nothing; E (empty alert, reminder on) the sentence alone. The same
   five on a Tuesday: exactly today's sends. With the kill switch: today's sends on a Monday.
   A dry run sends and marks nothing and counts each would-send.
3. Dart: `notification_prefs_parity_test.dart`, `notification_prefs_server_guard_test.dart`
   updated; a widget test that the settings screen shows the new row under Morning Check-in
   and that its toggle writes `weekly_checkin_reminder` through the repository; the
   repository's round-trip tests follow `allKeys` by themselves.
4. `deno check --node-modules-dir=none supabase/functions/morning-alert/index.ts` and the whole
   `deno test` tree before the push.

Mutations: the fold dropped (alert only on Monday); the reminder sent on a Tuesday; the kill
switch ignored; the reminder-only case sent when the preference is off; the morning preference
ignored for the alert; the type of the reminder-only push left as `morning_brief`; Monday read
as `=== 0`.

## 6. Live steps (each needs the founder's go; not part of the merge)

1. After the merge to `main` and green CI: a dry run of the CURRENT live function is not
   needed; deploy `morning-alert` from `main` with the deploy protocol, then
   `{"mode": "deliver", "dry_run": true}` once and read `wouldSend`.
2. The first Monday after the deploy: read `cron_call_log` for the deliver runs.
The settings switch reaches users with the next APK build (the founder starts builds).

## 7. Open points for the reviewer

1. Is section 2 right? In particular: does DELIVER iterate users whose `morning_alert` is
   empty (does generate write a row with an empty text, and does `morning_alert_pick_quarter`
   return rows without the key)? If not, who never gets the reminder-only push?
2. `shouldSendProactive` / the mark: exact signatures, what the mark stores, and whether a
   new type string needs anything besides the union (a DB check constraint, an enum, a test
   list)? Can the reminder-only type and a later `pr_celebration` that morning interact badly?
3. The exact text shapes `notification_prefs_server_guard_test.dart` and
   `notification_prefs_parity_test.dart` look for, so the plan's 3.4 can name them.
4. Is there any other consumer of the preference key list (the Profile "N/M enabled" count,
   the snapshot push, an Edge Function that enumerates keys, `daily-snapshot`) that a new key
   breaks or that must learn it?
5. Is a kill switch the right shape here given the handler's existing dry-run seam, and is
   anything in section 3 untestable with the function's existing fake deps?
6. Does CLAUDE.md rule 25's registry test require a row for this sentence, and in which form?

## 8. Review round 1 (verdict: NOT converged; 2 P1, 3 P2, 3 P3) and the binding changes

Round 1 confirmed section 2 and answered the open points: GENERATE writes `morning_alert` for
every user active in the last 7 days without reading preferences, and the RPC
`morning_alert_pick_quarter` (migration 046, its only definition) returns every row that has
the key, so a user with the morning check-in OFF IS reached by DELIVER; a new proactive type
needs only the union entry (no constraint, no enum); no other function enumerates the keys and
no other function needs a redeploy. Binding; this section wins over sections 1 to 6.

1. **(P1) The Telegram copy is built from the push, not from the snapshot text.** Today it
   sends `<b>Good Morning!</b>\n\n${alertMsg}`; left as it is, a reminder-only user (morning
   check-in OFF) would get the whole morning text there. A pure
   `telegramCopyFor(push)` in `monday_reminder.ts`: for `morning_brief` exactly today's string
   over `push.body`; for `weekly_checkin_reminder` the body alone (no "Good Morning!" header).
   Unit-tested (the bot token is read at module load, so a real send cannot be asserted);
   section 3.2's "the Telegram copy is unchanged" is withdrawn.
2. **(P1) No registry row.** `coach_one_rule_registry_test.dart` allows a `none:` row only as
   its surface's ONLY row, and `fn:morning-alert` already has rows. Nothing is added to
   `docs/architecture/coach-one-rule.md`; the PR body states that the sentence states no number
   and no rule the app shows (self-attested). Section 3.4's row is withdrawn.
3. **(P2) The test harness changes, listed.** `handler_test.ts` today fixes `NOW` at a Monday
   (2031-03-10 IST) and its fake push records only the user id. The harness gains: a per-run
   `now` (so a Tuesday run exists and the existing deliver case is moved to it or re-asserted),
   the push MESSAGE in what the fake records, preference rows seeded through `user_preferences`
   (`notification_preferences`), an env set-and-restore helper for the kill switch (as
   `withCronSecret`), and the mark type read from the `coach_memory` upsert. The existing
   deliver test's expectations are re-stated for a Monday with the sentence (its user ids do
   not change).
4. **(P2) The Dart counts.** `notification_pro_key_scoping_test.dart` (`free.length` 8 -> 9 and
   its "ALL 10 keys" name) beside `notification_prefs_parity_test.dart` (10 -> 11).
5. **(P2) Telemetry and order.** The switch state goes to `console.log` only; `logCronEnd`'s
   `errorSummary` is not touched (a dry-run test pins it as exactly `dry_run`). Section 1's
   "inert until deployed" is replaced by: once `morning-alert` is deployed, EVERY reached user
   gets the Monday sentence, and only a build with the switch can turn it off. So live step 1
   is ordered AFTER the APK build that carries the switch (founder decision at the deploy ask;
   before the store launch every account is a testing account).
6. **(P3) The guard literal.** `notification_prefs_server_guard_test.dart` reads the
   comment-stripped `morning-alert/index.ts` for the QUOTED key. So `index.ts` itself contains
   `isNotificationEnabled(deliverPrefs, snap.user_id, "weekly_checkin_reminder")` (and keeps
   the quoted `"morning_checkin"` call); `monday_reminder.ts` exports no key constant. The
   parity test needs `"weekly_checkin_reminder"` in double quotes in `proactive_dedup.ts`.
7. **(P3) Copy and tone.** The sentence is plain and imperative like the function's own
   weekday lines; the reminder-only push carries no name and no `applyTone` wrapper (stated).
   The Wardroom file holds design tokens, no push copy rule; the psychology lens is applied at
   build (`.claude/skills/psychology-pass-fitness`): no guilt, no streak threat, one clear
   action.
8. **(P3) The dry run tells the two apart:** the response gains `would_send_folded` and
   `would_send_reminder_only` beside `wouldSend` (their sum for a Monday run's new sends), and
   the live dry run of section 6 reads them.
9. Also: `deno check --node-modules-dir=none` on `index.ts`; the context-artifact budget
   re-checked after the nested CLAUDE.md edits; the deploy payload is verified to contain the
   new sibling `monday_reminder.ts` (`emit_payload --auto`).

## 9. Review round 2 (verdict: CONVERGED; no P0/P1, 5 P2, 3 P3), a founder note, and the binding changes

Round 2 re-read the deliver path, the harness, the client and the registries; the truth table
(48 rows) is fully defined, every non-Monday and kill-switch-on input sends what it sends
today, and the harness changes of 8.3 are possible with the existing fake. Binding; this
section wins over sections 1 to 8.

0. **Founder, 2026-12-06: "Telegram? There's no telegram."** Telegram is dropped (2026-11-04);
   the send in `morning-alert` is dormant code (OI-476). This slice writes NO new Telegram code:
   8.1's `telegramCopyFor` is withdrawn. The dormant block stays byte for byte and is reached
   only when the push carries the morning alert (`push.type === "morning_brief"`), with today's
   string over the ALERT (never the Monday sentence). A reminder-only push never reaches it, so
   a user who turned the morning check-in off cannot get the morning text through it.
1. **(P2) Registry cites.** Every `line_range` / `line` cite of the edited files
   (`notification_prefs_repository.dart`, `notification_settings_screen.dart`,
   `morning-alert/index.ts`, `proactive_dedup.ts`) is recomputed from the diff hunks after the
   last edit; the registry prose "TEN" / "length 10" follows the count.
2. **(P2) Rollback.** (a) the secret `DISABLE_WEEKLY_CHECKIN_REMINDER=true` (founder, dashboard
   or MCP, never the supabase CLI); (b) redeploy from the pre-merge `main` SHA with
   `emit_payload --auto`. The switch is recorded in `docs/operations/SECRET_INVENTORY.md`,
   `docs/naming_conventions.md` and `docs/operations/CRON_REGISTRY.md` beside
   `DISABLE_PARTIAL_DAY_REMINDER`.
3. **(P2) A failed preference read.** `fetchNotificationPrefs` returns an empty map on failure
   and absent means SEND, so on a Monday every reached user gets the alert plus the sentence
   and nobody gets a reminder-only push (that needs a stored `morning_checkin: false`). Stated,
   and a handler test with `failWhen` on `user_preferences` pins it.
4. **(P2) The pure test enumerates** all 48 rows in a loop against an independent oracle (exact
   body and type), plus a whitespace-only and a non-string alert.
5. **(P2) Every Dart pin named:** `notification_pro_key_scoping_test.dart` (free 8 -> 9, "ALL
   10", the pro count), `notification_prefs_parity_test.dart` (the count and its test name).
   The new widget test also asserts the toggle writes `{enabled: false}` for the key through
   the repository, and is mutated by deleting the row.
6. **(P3)** `would_send` is the total; `would_send_folded` and `would_send_reminder_only` are
   subsets of it.
7. **(P3) Readings:** the dedup's staleness (a touch of `coach_memory.updated_at` by another
   writer) is inherited from `morning_brief` and applies to the reminder-only type alike.
8. **(P3)** The slot overwrite of 3.2 is confirmed harmless (the RPC picks a user only in
   their own wake-up quarter).
