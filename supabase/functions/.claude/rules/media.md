---
paths:
  - "_shared/coach_replies.ts"
  - "_shared/founder_digest_content.ts"
  - "_shared/pg_text.ts"
  - "_shared/subscription.ts"
  - "ai-media-proxy/**"
  - "clean-orphan-media/**"
---

# Photos and video: ai-media-proxy and the orphan-media cron

## AI Architecture (canonical)

| Function | Model | Tier | Notes |
|---|---|---|---|
| `ai-media-proxy` | Gemini 3.1 Flash Lite (`MODEL_FLASH_LITE`, Vision) | **5 free LIFETIME image analyses, then PRO** · video PRO-only · **PRO: 10 images / 5 videos per IST day** (`pro_media_daily_caps` row below). Free gate = `usedSoFar >= FREE_IMAGE_ANALYSIS_LIMIT` in the serve handler (cite by SYMBOL), metered on `usage_counters` (`free_image_analysis`, `'epoch'`). | SSRF allowlist (`ALLOWED_BUCKETS`): `chat-media`, `coach-media`, `progress-photos` only + user-scope assertion on path (OI-28), evaluated over the URL as `fetch` will REQUEST it (`parseStorageUrl` uses `new URL()`; `..` / `%2e%2e` cannot pass). The cap key follows Storage's content-type, not the client's `media_type`; `checkFreeImageQuota` runs pre-fetch AND post-fetch. Pins: `ai-media-proxy/index_test.ts`. Provenance: `docs/architecture/functions-detail.md`. |

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| `media_free_image_lifetime_gate` | `consume_quota('free_image_analysis', 'epoch')` in `ai-media-proxy/index.ts`, AFTER the interaction insert | advisory read `readFreeImageQuota` → 5-lifetime gate. **TWO writes, both required**; `.maybeSingle()`; fails CLOSED (`gate_reason: "quota_unavailable"`). `checkFreeImageQuota` is called from TWO sites (pre-fetch and post-fetch mirror) — removing the mirror lets a free user bypass the cap by labelling images "video". Pins: `media_free_image_lifetime_gate_writer_to_reader_test.dart`, `pro_media_daily_caps_writer_to_reader_test.dart`. |
| `pro_media_daily_caps` | ONE atomic `consume_quota(proQuotaKey, istDayStartIso(), proCap)` in `ai-media-proxy/index.ts`, `isPro`, AFTER `fetchImageAsBase64` and BEFORE `geminiChat` — `pro_image_daily` (10) / `pro_video_daily` (5; was 50/10 until Part B, 2026-10-01) by content-type-reconciled `isVideo` | RPC `-1` → HTTP 200 `gated: true`, `gate_reason: pro_image_daily_limit_reached` / `pro_video_daily_limit_reached`, `COACH_REPLIES.proImageDailyCapReached(proCap)` / `proVideoDailyCapReached(proCap)`, `resets_at` = next IST midnight; RPC error → `pro_quota_unavailable`, subscriptions-read error → `tier_unavailable`, both fail CLOSED. Consume-FIRST here, consume-AFTER for the free meter (deliberate). Pin: `pro_media_daily_caps_writer_to_reader_test.dart`. |
| `chat_media_signed_url` | `ai-media-proxy` issues short-TTL signed URL after SSRF allowlist check | `WardroomChatBubble` photo renderer. |
| `clean_orphan_media_pro_recheck` | `clean-orphan-media/logic.ts` `removeFromBucket`: the ONLY Storage `.remove(` there, `chat-media` only, reached solely when `readProState` (`_shared/subscription.ts`) answers exactly `"free"` | the RPC `find_orphan_chat_media` (migration 071) pre-filters PRO; `"unknown"` (error, throw, non-array, empty id) KEEPS the object and lands in `cron_call_log.error_summary`; the run ends `failed`/500 (it pages) only when >= 5 candidates AND a majority were undecided (`isSystematicFailure`). Pins: `clean-orphan-media/logic_test.ts`, `_shared/subscription_test.ts`, `clean_orphan_media_pro_recheck_test.dart`. OI-321. |
