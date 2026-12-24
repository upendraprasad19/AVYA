---
paths:
  - "providers/ai_coach_provider.dart"
  - "repositories/coach_interaction_repository.dart"
  - "repositories/coach_media_repository.dart"
  - "screens/ai_coach/attach_button.dart"
  - "screens/ai_coach/chat_area.dart"
  - "screens/ai_coach/media_picker.dart"
  - "widgets/chat_bubble.dart"
---

# Photos in the chat

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| `chat_media_signed_url` | `ai-media-proxy` Edge Function (PRO only) — SSRF-allowlisted to `chat-media`, `coach-media`, `progress-photos` Storage buckets only (corrected 2026-07-30, Unit 8 — this row previously named a bucket, `chat-attachments`, that never existed in the codebase) | `WardroomChatBubble` photo renderer. |
| `coach_media_consent` (Unit 8, OI-25) | `CoachInteractionRepository.recordMediaSaveDecision` writes `media_save_state` (`null`\|`'saved'`\|`'declined'`) on the `coach_<ms>` row; `CoachMediaRepository.saveForLater` copies `chat-media` → `coach-media`. | `ChatBubble` save chip (`mediaAnalysisComplete && mediaSaveState == null`); `SavedCoachPhotosScreen` via `CoachMediaRepository.list()`. |

## Common pitfalls

| Pitfall | How to avoid | Source |
|---|---|---|
| Photo analysis returns 500 with no actionable error | APK Test #16.1 / Theme C — `ai-media-proxy` now classifies into 400 (user input) / 502 (upstream) / 500 (server) via `HttpError` shape. Chat bubble renders "photo-failed" state distinctly. | (relocated 2026-05-18 — see docs/diagnoses/INDEX.md, a local build: CLAUDE.md §4.1.5) |

## Tests pinning the rules here

- `test/widgets/chat_bubble_media_consent_test.dart`, `test/router/saved_coach_photos_route_test.dart`.
- `test/contracts/ai_media_proxy_ssrf_allowlist_test.dart` pins the exact `ALLOWED_BUCKETS` set (`chat-media`, `coach-media`, `progress-photos`).
