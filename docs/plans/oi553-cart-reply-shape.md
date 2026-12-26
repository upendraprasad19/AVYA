# OI-553 — the Cart Auditor reply has the shape the screen reads (plan v4, 2026-12-01; R1 folds [R1-Fn], R2 folds [R2-Fn], R3 converged, its P3 notes [R3-Fn])

Board: OI-538 run, task x1. Tier L (Edge Function prompt; CLAUDE.md 4.12.6). Execution mode: inline, one worktree
(`oi553-cart-reply-shape`, branched from `main` after Landing 3d-iii merges, because both touch
`ai-proxy/index.ts` and `_shared/testdata/server_text_words.json`).

## The defect (writer / reader, named by file:line at 9d75edca)

- **Writer:** `supabase/functions/ai-proxy/index.ts` cart branch (`type === "cart_auditor"`, ~L765-800): `cartPrompt`
  asks for `{"items":[{name, category, quantity, calories_per_serving, protein_per_serving, carbs_per_serving,
  fat_per_serving, is_healthy, concern}], "summary":{total_items, healthy_count, unhealthy_count,
  total_estimated_calories, total_estimated_protein, health_score, top_suggestion}}`; the parsed JSON is returned
  unchanged (`JSON.parse(stripJsonFences(content))` -> `new Response(JSON.stringify(parsed))`).
- **Reader (the only one):** `CartAuditorNotifier.analyseCart` (`lib/features/nutrition/providers/nutrition_provider.dart`
  ~L1516-1550) stores `response.data` as `result` (a Map cast); `cart_auditor_section.dart` `_buildResult` (~L208-310)
  reads `result['items']` -> `item['name']` (String, else "Unknown"), `item['verdict']` (String; `'good'` = green check,
  anything else = amber warning), `result['health_score']` (num, top level; ring hidden when null) and
  `result['swap_suggestions']` -> `swap['from'] / ['to'] / ['reason']` (Strings; line `from → to (reason)`).
- **Effect:** the PRO Cart Auditor shows item names only, every one with the amber warning icon (no `verdict`), no
  score (nested under `summary`), no swaps (never asked). Since the first commit (`ef878afb`); no prior diagnose (grep
  `cart` over docs/diagnoses: only the counter / quota / telemetry fixes). Class: writer/reader drift.
- **Found by:** the Landing 3d-iii forcing test (11 `model_output_unread` entries in `server_text_words.json`).

## Fix side: the server

A server change reaches every installed build without an APK; the app's reader is a plain, reasonable shape. The client
does not change.

## Changes

1. **Two new modules [R1-F1]:** `supabase/functions/_shared/cart_reply_legacy.ts` holds ONLY `CART_PROMPT_OLD` (today's
   prompt, bytes moved unchanged, proven by a golden captured at the base; one template literal, no `${}`), and is NOT
   scanned by the forcing test (the `parity_text_legacy.ts` pattern; its only importer is `cart_reply.ts`, pinned).
   **`supabase/functions/_shared/cart_reply.ts`** holds the rest and IS added to the forcing test's `_sharedFiles`:
   - `CART_PROMPT_NEW`: asks for exactly the screen's shape:
     `{"items":[{"name":"product name","verdict":"good"}],"health_score":65,"swap_suggestions":[{"from":"Maggi","to":"whole wheat pasta","reason":"more fiber and protein"}]}`
     with rules: one entry per distinct food product; `verdict` is `"good"` for an everyday, minimally processed item
     and `"swap"` for an ultra-processed / high-sugar / high-sodium one; `health_score` an integer 0-100 for the
     whole cart; one `swap_suggestions` entry per `"swap"` item where a healthier, commonly available Indian
     alternative exists (at most 5); `reason` a few words; return ONLY the JSON object.
   - `normalizeCartReply(parsed: unknown): unknown` (pure, never throws): a non-plain-object input is returned as given
     (today's behaviour for a JSON array / scalar: the client's `as Map` cast throws into its catch, "Analysis failed",
     no quota tick; checked in R1). Otherwise a NEW object: every key of `parsed` kept, then the three
     screen keys set:
     - `items`: from `parsed.items` when an array, each element that is a plain object mapped to
       `{...el, name, verdict}` where `name` is a non-blank string trimmed, a finite number as its decimal text, else
       `"Unknown"` [R1-F2], and `verdict` is the element's own
       `"good"` / `"swap"` (case-insensitive, trimmed), else `"good"` when `el["is_healthy"] === true` (read with a STRING
       key, so the word is a literal the forcing test sees, [R2-F1]), else `"swap"` when
       `is_healthy === false`, else `"swap"` (the screen's own default look); non-object elements dropped; at most 60 items kept
       (the screen renders every item; `maxTokens` 2048 already bounds the reply, the cap makes it explicit) [R1-F2];
       absent or non-array -> `[]`.
     - `health_score`: the first usable of top-level `health_score`, then `summary.health_score` (only when `summary`
       is a plain object; a null / string / array `summary` is ignored), where usable = a finite number or a string
       matching `^\s*-?\d+(\.\d+)?\s*$` (JSON mode often quotes numbers; a sign allowed so the string and number paths
       agree) [R1-F2, R2-F3]; rounded and clamped to 0..100 (a 0-1 fraction such as 0.8 shows as 1: accepted, the
       prompt asks for 0-100);
       none -> the key is omitted (the screen hides the ring; it casts `as num?`, so a string must never reach it).
     - `swap_suggestions`: from `parsed.swap_suggestions` when an array, keeping plain-object elements whose `from`
       and `to` are non-blank strings (trimmed), `reason` the trimmed string or `""` for anything else [R1-F2], at most 5,
       each element exactly `{from, to, reason}`; absent or non-array -> `[]`. An old-shape
       `summary.top_suggestion` is NOT converted (decision D-1: the screen prints `from → to (reason)`, and a free
       sentence has no from / to; under the new prompt the model sends the list itself).
   - `isCartReplyShapeRuleDisabled()`: `DISABLE_CART_REPLY_SHAPE_RULE === "true"`, read once per cart request.
   - Two pure choosers [R1-F4]: `cartPromptFor(on)` (`on ? CART_PROMPT_NEW : CART_PROMPT_OLD`) and
     `cartBodyFor(on, parsed)` (`JSON.stringify(on ? normalizeCartReply(parsed) : parsed)`), so the switch logic is
     tested behaviourally.
   - **Output invariant** (what the reader casts): `health_score` absent or a finite number in 0..100; `items` an array
     of plain objects each with a String `name` and `verdict` in {good, swap}; `swap_suggestions` an array (<= 5) of
     exactly `{from: String, to: String, reason: String}`. Pinned by a property test over a table of adversarial inputs
     (nulls at every level, wrong types, numeric strings, arrays for objects, 100 items) [R1-F2].
2. **`ai-proxy/index.ts` cart branch:** `const cartShapeOn = !isCartReplyShapeRuleDisabled();` once, right after the
   branch opens; `const cartPrompt = cartPromptFor(cartShapeOn);` (the variable name and `userPrompt:
   asAuthoredPrompt(cartPrompt)` kept, `prompt_sites_sanitized.test.ts`); on success the body is
   `cartBodyFor(cartShapeOn, parsed)`, computed right after `JSON.parse` and BEFORE the success
   `resolveVisionPlaceholder` (so nothing after the success stamp can throw into the `failed_parse` catch), and the
   success line `await resolveVisionPlaceholder(labelForModel(modelUsed), "success", tokensUsed);` kept verbatim
   (`row_model_label_test.ts:110` counts exactly 2) [R2-F2]; one log line
   `[ai-proxy] cart_auditor cart_reply_shape=<bool> items=<n>` (no item names). The reservation, placeholder,
   refund, telemetry and status codes are unchanged and keep their order. `maxTokens` stays 2048. Existing source pins
   on this branch stay valid and run in the pre-review gate loop [R1-F4]: `gemini_backoff_retry_test.ts:347-352`
   (anchor `if (type === "cart_auditor" && body.image) {`, `geminiChat({` within 1600 chars, `retries: 2` within 1000:
   moving the literal out shortens the distance), `quota_refund_wiring_test.dart` (~120-130: refund then
   `resolveVisionPlaceholder("failed_gemini"`, order unchanged; the `refundableGeminiChatFailure(` count unchanged),
   `prompt_sites_sanitized.test.ts` (`asAuthoredPrompt(` at the site), `row_model_label_test.ts:110`. A new source pin: in the cart branch
   `isCartReplyShapeRuleDisabled(` appears once and `cartShapeOn` is the argument of both `cartPromptFor(` and
   `cartBodyFor(`.
3. **Switch OFF = byte-identical:** the prompt string sent to `geminiChat` equals `CART_PROMPT_OLD` (golden) and the
   response body equals `JSON.stringify(parsed)`.
4. **Cross-language fixture** [R1-F3] `supabase/functions/_shared/testdata/cart_reply_fixture.json`: `{model_new: <a reply in
   the new shape>, model_old: <a reply in today's shape>, expected_new: normalizeCartReply(model_new),
   expected_old: normalizeCartReply(model_old)}`. Deno asserts both `expected_*`; a Dart widget test pumps
   `CartAuditorSection`'s result view with `expected_new` and with `expected_old` and asserts: the score ring text,
   one green check per `good` item and one warning per `swap` item (count `Icons.check_circle` /
   `Icons.warning_amber_rounded`), the swap line `from → to (reason)`, the score `'$score'` and `'/100'`. So writer and
   reader are pinned against one file. The widget test overrides `cartAuditorProvider.overrideWith(() => _FakeCart(result))` (a
   `CartAuditorNotifier` subclass whose `build()` returns `CartAuditorState(result: <fixture>)`),
   `cartAuditorRemainingProvider.overrideWithValue(5)` and `subscriptionInfoProvider.overrideWith(() => _FakeSub())`
   (`SubscriptionInfoData` with `isPro: true`; `profile_provider.dart:648`) [R2-F4], pumps with `pump()` + a fixed
   `pump(Duration)` (no `pumpAndSettle`: `WardRing` may animate), and opens Hive with `setUpHiveForTests` BEFORE the first pump (`UsageCounterService.used` reads
   it through `MigratedKey.readWithDefault`) [R3-F3], lazily (CLAUDE.md 4.9: the
   path_provider mock makes GoogleFonts fail loudly; open Hive lazily and render the fonts in the first test), because
   `UsageCounterService.instance.used(...)` reads Hive directly.
5. **Forcing test** [R1-F1]: `_shared/cart_reply.ts` added to `_sharedFiles` (every literal scanned). Allow-list:
   removed (no scanned literal uses them once the OLD prompt is in the unscanned legacy file; the `(c)` test rejects
   stale entries): `calories_per_serving`, `carbs_per_serving`, `fat_per_serving`, `healthy_count`,
   `protein_per_serving`, `top_suggestion`, `total_estimated_calories`, `total_estimated_protein`, `total_items`,
   `unhealthy_count`. Changed: `is_healthy` -> category `old_reply_key` with a reason (the normaliser maps an old-shape
   reply's `is_healthy` to `verdict`; it stays "seen" because `cart_reply.ts` reads it as the literal
   `el["is_healthy"]`) [R2-F1]. Kept: `health_score` (`value`, `cart_auditor_section.dart`). Added:
   `swap_suggestions` (`value`, `cart_auditor_section.dart`, a string literal there). Both `health_score` and
   `swap_suggestions` stay "seen" through the new prompt's JSON example [R2-F1]. The new prompt's other words are
   checked at build time: any new snake_case word is declared or the wording avoids it.
6. **Records / docs:** `docs/architecture/ai.md` (~L175, describes the cart reply) [R1-F6]; diagnose (full template: writer/reader drift is a recurrence class); SoT concept
   `cart_auditor_reply_shape` (writer `normalizeCartReply`, readers `CartAuditorNotifier.analyseCart`,
   `CartAuditorSection._buildResult`; `behavioral_test_path` the widget test); `supabase/functions/CLAUDE.md` row +
   the `cart_auditor` row of the request-type table; `lib/features/nutrition/CLAUDE.md` `cart_auditor_section.dart`
   line (it says "AI macro/cost audit": correct it); naming rows in the format of `docs/naming_conventions.md` L588-591 [R1-F5]
   ("Edge Function secret, a KILL switch read once per request by `ai-proxy` (`isCartReplyShapeRuleDisabled` in
   `_shared/cart_reply.ts`): exactly `"true"` ... Logged `cart_reply_shape=`. Removal: OI-NNN. NOT an enabling
   switch"), plus `cart_reply.ts` / `cart_reply_legacy.ts`;
   OI-553 to closed_issues.md (append); a new OI for removing the switch (mint), `upstream_blocked` on a device check.
   Plan-review record (tier L, full ×2: the ship-dark
   one-round tier does not apply) [R1-F5], closure ledger, B-pass.
7. **Deploy:** ai-proxy only, after the merge (rollback payload archived first).

## Recorded decisions

- D-1. An old-shape `summary.top_suggestion` is not converted into a swap line (above).
- D-2 [R3-F2]. An item with neither a usable `verdict` nor a boolean `is_healthy` is `"swap"` (amber), the look the
  screen gives every item today; the new prompt asks for `verdict` on every item.
- D-3 [R3-F1]. No fraction rule: a score of 0.8 shows as 1 (the prompt asks for 0-100; a fraction rule would guess).
- D-4. Fix side is the server (no APK); the reader is unchanged.

## Tests and mutants (rule 21)

Deno `_shared/cart_reply_test.ts`: `cartPromptFor(false)` = golden; `cartBodyFor(false, x)` = `JSON.stringify(x)`; ON prompt names each screen key; normalise: new shape kept;
old shape mapped (`is_healthy` -> verdict, `summary.health_score` -> top level); verdict case/trim; non-object element
dropped; non-array items -> `[]`; score clamp 0/100 and rounding, NaN / string -> omitted; swaps filtered (blank
from/to dropped, max 5, non-string reason -> ""); name number / blank; score numeric string, non-object summary;
items cap 60; the output-invariant property table; a non-object parsed returned as given; the input not mutated;
switch exactly `"true"`; `cart_reply_legacy.ts` imported only by `cart_reply.ts`.
The source pin of item 2 over `ai-proxy/index.ts`. Dart widget test (fixture). Mutants: verdict default flipped; `is_healthy` mapping inverted; summary fallback
dropped; clamp dropped; swap filter `&&` -> `||`; max 5 dropped; items cap dropped; numeric-string score not parsed;
non-object summary read; name number -> "Unknown"; switch truthy; wiring passes `true`; OFF path
normalises; the widget test's fixture side (score key renamed in the fixture writer).

## Device checks (after deploy)

A PRO account on the web app: Cart Auditor with a grocery screenshot shows a score ring, green / amber icons per item
and swap lines. (Founder device check; listed in the close-out.)

## Out of scope

The quota (OI-428), the image size, the model choice. The screen's copy and layout (a reader change would need an
APK).
