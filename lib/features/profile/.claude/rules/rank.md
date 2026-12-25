---
paths:
  - "providers/promotion_history_provider.dart"
  - "repositories/rank_promotion_repository.dart"
  - "screens/promotion_celebration_screen.dart"
  - "screens/rank_ladder_screen.dart"
  - "widgets/rank_chip_full_width.dart"
  - "widgets/rank_service_record_sheet.dart"
  - "widgets/service_record_section.dart"
---

# Rank ladder, promotion, service record

## What lives here

- `rank_ladder_screen.dart` — Indian Navy 11-rung lifetime ladder + promotion celebrations.
- `promotion_celebration_screen.dart` — rank-up modal.

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| `rank_promotion_log` | server-side `evaluate-rank-promotions` cron → writes `rank_promotion_log` rows | `rank_ladder_screen.dart` + `promotion_celebration_screen.dart`. |

## Tests pinning the rules here

- `test/contracts/streak_freeze_tile_rendered_test.dart` (a5e3c7: the REAL `RankServiceRecordSheet` rendered against real Hive; the freeze tile reads "FREEZES LEFT n / max IN RESERVE" with the live count and the free/PRO cap, and no "THIS WEEK" anywhere on the sheet. Real Hive writes are AWAITED under `tester.runAsync`: a `put` started inside the fake-async zone never completes and blocks `closeAll` in tearDownAll for ever)
