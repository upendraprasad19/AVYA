---
paths:
  - "exercise_media/**"
---

# Exercise animations

## Single-source-of-truth contracts

| Concept | Writer (this dir) | Reader entry point |
|---|---|---|
| `exercise_media_delivery` (Batch M2a) | `exercise_media/exercise_media_repository.dart` `ExerciseMediaRepository.ensure` — the ONLY caller of `ExerciseMediaStore.put` and of `ExerciseMediaClient.fetch` (one Dio class, `GET /storage/v1/object/authenticated/exercise-media/<name>`, never `storage.from`, never `package:http`). Total (no exception escapes); kill switch `configBox['disable_exercise_animations']` read at THIS sink on every call; one in-flight download per name; 10 s on-demand back-off stamped at call completion (every cooldown treats a stamp in the FUTURE, a clock stepped back, as expired); a decode failure bans the name for the session via `evict`, and a download or store read already under way is neither written back nor served once the name is banned; a body that reports more than the 1.5 MB WebP cap is cancelled while it streams. The device cache is files (native, 150 MB) or the Hive LazyBox `HiveService.mediaBlobStoreName` (web, 60 MB), with its own index inside the byte store; it deliberately survives `clearAllData()` (C8). No subscription gate (C7). | `lib/shared/widgets/exercise_plate/exercise_animation_view.dart` (asks once per object name; the thumb shows only the bundled still). Registry `exercise_media_delivery`; detail `docs/operations/EXERCISE_MEDIA.md` section 9. |
