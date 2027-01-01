# UI reuse inventory, 2027-01-01

Measured on `a374fdfa6` with an argument-level scan (strings and comments blanked). Paths are under `lib/`, `features/` dropped.

## 1. Messages: 133 `SnackBar(` calls, 35 looks

There is no shared message widget. Look = background / position / text size / weight / text colour / own shape. A call that names no colour gets the theme bar (`app_theme.dart:88`), which is the same as `card` + 12 px. Duration is not part of the look.

| Count | Look | Where |
|---|---|---|
| 41 | card / fixed / 12 / w400 / textPrimary / - | ai_coach/widgets/coach_answer_hold.dart:150 ai_coach/widgets/coach_opening_bubble.dart:72 ai_coach/widgets/coach_opening_bubble.dart:120 ai_coach/widgets/log_confirm_card.dart:84 ai_coach/widgets/tool_confirm_card.dart:66 ai_coach/widgets/tool_confirm_card.dart:84 ai_coach/widgets/tool_confirm_sheet.dart:80 ai_coach/widgets/tool_confirm_sheet.dart:96 auth/services/leave_deleted_account.dart:45 auth/services/sign_out_outcome_notice.dart:32 dev/dev_panel_screen.dart:395 home/widgets/first_week_card.dart:180 home/widgets/missed_question_card.dart:483 home/widgets/session_length_question.dart:72 home/widgets/sick_days_card.dart:91 home/widgets/welcome_back_card.dart:134 nutrition/screens/nutrition_screen.dart:735 nutrition/widgets/edit_macros_sheet.dart:206 nutrition/widgets/move_meal_sheet.dart:169 nutrition/widgets/move_meal_sheet.dart:179 nutrition/widgets/scan_meal_section.dart:485 profile/screens/invite_friends_sheet.dart:206 profile/screens/progress_comparison_screen.dart:82 profile/screens/progress_comparison_screen.dart:88 profile/screens/progress_photos_screen.dart:165 profile/screens/progress_photos_screen.dart:213 profile/screens/progress_photos_screen.dart:221 profile/screens/progress_photos_screen.dart:244 profile/screens/progress_photos_screen.dart:256 profile/screens/progress_photos_screen.dart:271 profile/screens/progress_photos_screen.dart:344 profile/screens/settings_screen.dart:387 profile/services/tape_estimate_offer.dart:113 train/screens/active_workout/completion_sheet.dart:112 train/screens/template_builder_screen.dart:367 train/screens/template_builder_screen.dart:502 train/screens/train/templates_section.dart:162 train/widgets/next_workout_card.dart:113 train/widgets/week_offer_card.dart:139 shared/widgets/paywall_sheet.dart:359 shared/widgets/update_bar.dart:124 |
| 13 | card / fixed / 13 / w400 / textPrimary / - | nutrition/screens/diet_plan_screen.dart:266 nutrition/screens/diet_plan_screen.dart:294 nutrition/screens/diet_plan_screen.dart:314 nutrition/screens/diet_plan_screen.dart:650 nutrition/screens/diet_plan_screen_swap.dart:132 nutrition/screens/diet_plan_screen_swap.dart:390 nutrition/services/diet_strategy_actions.dart:94 nutrition/services/diet_supplements_actions.dart:30 nutrition/widgets/barcode_scan_sheet.dart:209 nutrition/widgets/barcode_scan_sheet.dart:219 nutrition/widgets/custom_food_sheet.dart:835 nutrition/widgets/custom_food_sheet.dart:920 nutrition/widgets/log_food_modes/search_mode_body.dart:265 |
| 11 | card / fixed / 14 / w400 / textPrimary / - | ai_coach/screens/ai_coach/input_bar.dart:208 ai_coach/screens/ai_coach/media_picker.dart:177 nutrition/screens/nutrition_screen.dart:864 nutrition/widgets/ai_breakdown_card.dart:149 nutrition/widgets/cart_auditor_section.dart:166 nutrition/widgets/saved_meals_section.dart:240 nutrition/widgets/scan_meal_section.dart:183 nutrition/widgets/scan_meal_section.dart:420 nutrition/widgets/scan_meal_section.dart:493 profile/screens/notification_settings_screen.dart:422 profile/widgets/stopped_proposals.dart:25 |
| 9 | card / floating / 12 / w400 / textPrimary / - | home/widgets/day_detail_sheet.dart:419 profile/screens/notifications_screen.dart:162 train/screens/active_workout/screen.dart:369 train/screens/active_workout/swap_sheets.dart:12 train/screens/active_workout/swap_sheets.dart:207 train/screens/train/schedule_template.dart:185 train/screens/train/your_exercises_section.dart:90 train/widgets/create_custom_exercise_sheet.dart:516 shared/widgets/paywall_sheet.dart:444 |
| 5 | card / fixed / 14 / w400 / bad / - | ai_coach/screens/ai_coach/chat_area.dart:295 ai_coach/screens/ai_coach/compact_header.dart:197 ai_coach/screens/ai_coach/media_picker.dart:293 ai_coach/screens/ai_coach/media_picker.dart:323 profile/screens/saved_coach_photos_screen.dart:84 |
| 5 | bad / fixed / 12 / w400 / textPrimary / - | profile/services/share_user_data_export.dart:42 train/screens/template_builder_screen.dart:413 train/screens/template_builder_screen.dart:426 train/screens/template_builder_screen.dart:545 train/screens/train/templates_section.dart:177 |
| 4 | card / floating / 14 / w700 / textPrimary / - | home/widgets/weight_log_sheet.dart:189 home/widgets/weight_photo_check_in_row.dart:76 profile/services/imported_weigh_in_shown.dart:23 profile/widgets/body_measurements_sheet.dart:176 |
| 3 | card / fixed / 14 / w600 / textPrimary / - | nutrition/screens/nutrition_screen.dart:743 nutrition/screens/nutrition_screen.dart:926 nutrition/widgets/meals_by_day_section.dart:232 |
| 3 | bad / floating / 12 / w400 / textPrimary / - | onboarding/screens/identity_screen.dart:446 onboarding/screens/identity_screen.dart:466 onboarding/screens/stats_screen.dart:481 |
| 3 | bad / fixed / 12 / w400 / Colors.white / - | onboarding/screens/onboarding_chat_screen.dart:386 profile/screens/edit_profile_screen.dart:2181 profile/screens/edit_profile_screen.dart:2666 |
| 3 | card / floating / 13 / w400 / textPrimary / - | profile/screens/profile/profile_content.dart:153 profile/screens/profile/profile_content.dart:182 train/widgets/phase_generating_card.dart:87 |
| 3 | card / floating / 12 / w700 / textPrimary / - | train/widgets/edit_workout_log_sheet.dart:182 train/widgets/edit_workout_log_sheet.dart:198 train/widgets/edit_workout_log_sheet.dart:252 |
| 2 | const Color(0xFF1a2a1a) / floating / 12 / w600 / Colors.white / - | core/services/razorpay_service.dart:412 core/services/razorpay_service.dart:1055 |
| 2 | const Color(0xFF2a1a1a) / floating / 12 / w400 / Colors.white / - | core/services/razorpay_service.dart:450 core/services/razorpay_service.dart:683 |
| 2 | card / fixed / 14 / w400 / result.isSuccess ? ok : bad / - | ai_coach/screens/ai_coach/screen.dart:364 train/screens/train/planned_expansion.dart:169 |
| 2 | ok / fixed / 14 / w400 / textPrimary / - | home/widgets/water_quick_sheet.dart:88 nutrition/widgets/ai_breakdown_card.dart:131 |
| 2 | outcome.result == UploadResult.success ? successTint : errorTint / floating / 13 / w500 / textPrimary / - | profile/screens/profile/profile_content.dart:162 profile/screens/profile/profile_content.dart:191 |
| 2 | card / floating / 12 / w400 / bad / own shape | train/screens/active_workout/exercise_card.dart:1243 train/screens/graduation_screen.dart:541 |
| 2 | background / floating / 13 / w400 / textPrimary / - | train/widgets/keep_training_phase1_action.dart:68 train/widgets/plan_expired_card.dart:96 |
| 1 | ok / floating / 12 / w400 / Colors.white / own shape | auth/screens/reset_password_screen.dart:78 |
| 1 | toastStyle.background / floating / 12 / w400 / toastStyle.text / own shape | auth/screens/sign_in_screen.dart:225 |
| 1 | info / floating / 14 / w600 / textPrimary / - | home/screens/home_screen.dart:255 |
| 1 | card / floating / 13 / w700 / textPrimary / own shape | nutrition/screens/diet_plan_screen.dart:463 |
| 1 | red / fixed / 12 / w400 / textPrimary / - | nutrition/screens/diet_plan_screen.dart:593 |
| 1 | bad / fixed / 14 / w400 / textPrimary / - | nutrition/widgets/ai_breakdown_card.dart:161 |
| 1 | bad / floating / 12 / w400 / Colors.white / - | onboarding/screens/onboarding_chat_screen.dart:62 |
| 1 | bad / floating / 14 / w400 / textPrimary / - | profile/screens/delete_account_screen.dart:155 |
| 1 | green / fixed / 14 / w400 / Colors.white / - | profile/screens/edit_profile_screen.dart:2143 |
| 1 | ok / fixed / 12 / w400 / Colors.white / - | profile/screens/edit_profile_screen.dart:2645 |
| 1 | card / floating / 14 / w400 / textPrimary / - | profile/screens/profile/profile_content.dart:520 |
| 1 | card / floating / 12 / w400 / warn / own shape | train/screens/active_workout/screen.dart:977 |
| 1 | card / floating / 12 / w400 / accent / - | train/screens/graduation_screen.dart:460 |
| 1 | card / floating / 12 / w400 / accent / own shape | train/screens/graduation_screen.dart:512 |
| 1 | card / floating / 14 / w700 / textPrimary / own shape | train/widgets/swap_picker_sheet.dart:347 |
| 1 | isPro ? ok : card / floating / 12 / w400 / textPrimary / - | shared/widgets/paywall_sheet.dart:415 |

## 2. Bottom sheets: 78 `showModalBottomSheet` calls, 17 option sets

Every tall sheet also passes `useSafeArea: true` (pinned by `sheet_close_ratchet_test.dart`). Radius `AppRadius.card/cardL/cardM` are all 6 px.

| Count | Background / corners / height / extra | Where |
|---|---|---|
| 30 | transparent / no shape / tall | ai_coach/widgets/tool_confirm_sheet.dart:36 auth/widgets/forgot_password_sheet.dart:26 home/widgets/day_detail_sheet.dart:58 home/widgets/pr_snapshot.dart:148 home/widgets/pr_trend_sheet.dart:110 home/widgets/water_quick_sheet.dart:22 home/widgets/weight_log_sheet.dart:29 nutrition/widgets/ai_breakdown_card.dart:358 nutrition/widgets/barcode_scan_sheet.dart:22 nutrition/widgets/custom_food_sheet.dart:42 nutrition/widgets/edit_macros_sheet.dart:141 nutrition/widgets/hydration_sheet.dart:22 nutrition/widgets/log_food_sheet.dart:23 profile/widgets/body_measurements_sheet.dart:38 profile/widgets/health_sync_sheet.dart:28 train/screens/active_workout/exercise_picker_sheet.dart:112 train/screens/active_workout/swap_sheets.dart:31 train/screens/active_workout/swap_sheets.dart:81 train/screens/active_workout/swap_sheets.dart:170 train/screens/template_builder_screen.dart:353 train/screens/template_builder_screen.dart:644 train/screens/train/rest_day_sheet.dart:10 train/screens/train/rest_day_sheet.dart:79 train/screens/train/schedule_template.dart:10 train/screens/train/your_exercises_section.dart:81 train/screens/train/your_exercises_section.dart:112 train/widgets/edit_workout_log_sheet.dart:50 train/widgets/swap_confirm_sheet.dart:39 train/widgets/swap_picker_sheet.dart:41 train/widgets/workout_receipt_sheet.dart:21 |
| 8 | card / radius 22 / tall | ai_coach/widgets/compass_tools_sheet.dart:112 home/widgets/water_quick_sheet.dart:62 profile/screens/profile/profile_content.dart:222 profile/widgets/badges_grid.dart:287 train/screens/train/exercise_preview_sheet.dart:58 train/widgets/advance_choice_sheet.dart:33 train/widgets/readiness_sheet.dart:132 shared/widgets/exercise_plate/exercise_plate_sheet.dart:39 |
| 7 | card / radius AppRadius.card / capped 9/16 | home/widgets/streak_explainer_sheet.dart:28 nutrition/screens/nutrition_screen.dart:593 nutrition/screens/nutrition_screen.dart:673 nutrition/widgets/saved_meals_section.dart:170 profile/screens/profile/pace_detail_sheet.dart:16 profile/widgets/profile_identity.dart:409 profile/widgets/proposal_card.dart:82 |
| 6 | card / radius AppRadius.card / tall | ai_coach/widgets/workout_log_confirm_card.dart:575 nutrition/screens/nutrition_screen.dart:776 profile/screens/invite_friends_sheet.dart:53 profile/widgets/biometric_sync_card.dart:258 profile/widgets/progress_review/free_review_sheet.dart:19 profile/widgets/slim_achievements_card.dart:169 |
| 4 | bg / radius 22 / tall | ai_coach/widgets/compass_form_sheet.dart:31 ai_coach/widgets/log_workout_sheet.dart:229 ai_coach/widgets/swap_exercise_coach_sheet.dart:47 profile/widgets/rank_service_record_sheet.dart:41 |
| 4 | card / radius 16 / tall | nutrition/widgets/history/history_day_sheet.dart:19 nutrition/widgets/meal_day_picker_sheet.dart:23 profile/screens/profile/screen.dart:219 shared/widgets/paywall_sheet_phase_variant.dart:33 |
| 4 | card / no shape / capped 9/16 | profile/screens/progress_comparison_screen.dart:100 profile/screens/progress_photos_screen.dart:287 profile/screens/progress_photos_screen.dart:473 profile/services/photo_check_in_flow.dart:175 |
| 3 | card / no shape / tall | home/widgets/first_week_sheets.dart:15 profile/screens/progress_comparison_screen.dart:108 train/widgets/move_day_sheet.dart:35 |
| 3 | card / radius AppRadius.cardL / tall | nutrition/widgets/diet_plan_food_search_sheet.dart:29 nutrition/widgets/diet_plan_portion_sheet.dart:27 nutrition/widgets/diet_plan_swap_sheet.dart:32 |
| 2 | transparent / no shape / capped 9/16 | ai_coach/screens/ai_coach/media_picker.dart:26 nutrition/widgets/scan_meal_section.dart:204 |
| 1 | transparent / no shape / tall / enableDrag | nutrition/widgets/move_meal_sheet.dart:58 |
| 1 | bg / radius 20 / tall | profile/screens/apply_referral_sheet.dart:16 |
| 1 | card / radius 22 / capped 9/16 | profile/widgets/badges_grid.dart:191 |
| 1 | card / radius 16 / capped 9/16 | train/screens/phase_roadmap_screen.dart:729 |
| 1 | card / radius 20 / tall | train/widgets/week_selector.dart:338 |
| 1 | transparent / no shape / tall / transitionAnimationController | shared/widgets/paywall_sheet.dart:41 |
| 1 | bgRaise / no shape / capped 9/16 | shared/widgets/workout_time_sheet.dart:14 |

### Hand-drawn drag handles: 11 (the shared one is `SheetHandle`, 36x4, `line2`)

- `ai_coach/screens/ai_coach/media_picker.dart:47` 40x4 `textDisabled`
- `ai_coach/widgets/tool_confirm_sheet.dart:132` 40x4 `border`
- `auth/widgets/forgot_password_sheet.dart:224` 38x4 `line2`
- `nutrition/screens/nutrition_screen.dart:605` 36x4 `line2` (same as `SheetHandle`)
- `nutrition/widgets/barcode_scan_sheet.dart:53` 36x4 `border`
- `nutrition/widgets/custom_food_sheet.dart:264` 40x4 `textDisabled`
- `nutrition/widgets/saved_meals_section.dart:185` 40x4 `line2`
- `nutrition/widgets/scan_meal_section.dart:224` 40x4 `line2`
- `profile/widgets/profile_identity.dart:421` 36x4 `line2` (same as `SheetHandle`)
- `train/widgets/exercise_swap_sheet.dart:166` 36x3 `line2`
- `train/widgets/swap_confirm_sheet.dart:91` 36x4 `line2` (same as `SheetHandle`)

## 3. Dialogs: 27 `showDialog` calls, 25 `AlertDialog` + 2 plain `Dialog`

There is no shared dialog.

| Count | Look | Where |
|---|---|---|
| 19 | app background, 6 px corners | auth/services/unsent_before_sign_out.dart:98 home/widgets/session_length_question.dart:81 home/widgets/unfinished_workout_slot.dart:55 nutrition/screens/nutrition_screen.dart:887 nutrition/screens/nutrition_screen.dart:956 nutrition/widgets/custom_food_sheet.dart:865 nutrition/widgets/diet_strategy_confirm_dialog.dart:70 onboarding/widgets/target_weight_dialog.dart:20 profile/screens/edit_profile_screen.dart:2530 profile/screens/profile/privacy_dialog.dart:10 profile/screens/profile/sign_out_dialog.dart:8 profile/widgets/burn_correction_line.dart:183 profile/widgets/target_impact_dialog.dart:66 train/screens/active_workout/finish_dialog.dart:265 train/screens/active_workout/finish_dialog.dart:402 train/screens/train/templates_section.dart:114 train/widgets/create_custom_exercise_sheet.dart:348 train/widgets/edit_workout_log_sheet.dart:825 train/widgets/readiness_sheet.dart:83 |
| 5 | Flutter default: no app background, no app corners | core/router/tab_reset.dart:127 profile/services/tape_estimate_offer.dart:90 profile/widgets/free_body_fat_dialog.dart:7 profile/widgets/free_body_fat_dialog.dart:30 shared/widgets/update_bar.dart:104 |
| 3 | app background, Flutter corners | ai_coach/screens/ai_coach/compact_header.dart:156 profile/screens/progress_photos_screen.dart:315 profile/screens/saved_coach_photos_screen.dart:57 |

## 4. Cards

`BoxDecoration(` appears 551 times in `lib/`; most are chips, buttons, dots and tracks, not cards. The card-shaped groups:

| Count | Style | Relation to `WardCard` | Where |
|---|---|---|---|
| 21 | `card` + `line2` + 6 px | an exact copy of `standard` | ai_coach/widgets/coach_patterns_card.dart:57 ai_coach/widgets/coach_suggested_actions.dart:100 home/widgets/pr_snapshot.dart:48 home/widgets/pr_snapshot.dart:334 nutrition/widgets/meals_by_day_section.dart:152 nutrition/widgets/todays_meals_card.dart:160 nutrition/widgets/your_foods_section.dart:102 onboarding/screens/plan_screen.dart:247 onboarding/screens/plan_screen.dart:339 profile/screens/credits_licenses_screen.dart:66 profile/screens/delete_account_screen.dart:362 profile/screens/settings_screen.dart:215 profile/screens/settings_screen.dart:291 profile/screens/submissions_screen.dart:272 profile/screens/submissions_screen.dart:481 profile/widgets/leaving_section.dart:51 profile/widgets/weekly_report_card.dart:217 train/screens/train/collapsible_section.dart:32 train/widgets/edit_workout_log_sheet.dart:286 train/widgets/hold_roadmap_strip.dart:38 shared/widgets/weight_trend_chart.dart:459 |
| 18 | `card` + `border` line, 6 px | near `standard`: other line colour or corners | home/widgets/measurement_due_banner.dart:39 home/widgets/phase_repeat_nudge_banner.dart:26 home/widgets/restore_issue_banner.dart:36 nutrition/screens/diet_plan_screen.dart:731 nutrition/widgets/diet_plan_totals_row.dart:95 nutrition/widgets/water_tracker.dart:25 profile/screens/reports_screen.dart:537 profile/screens/reports_screen.dart:871 profile/screens/reports_screen.dart:985 profile/widgets/measurements_card.dart:94 profile/widgets/nutrition_on_target_card.dart:42 profile/widgets/readiness_trend_card.dart:54 profile/widgets/stat_card.dart:27 train/widgets/muscle_recovery_map.dart:92 train/widgets/phase_generating_card.dart:104 train/widgets/plan_expired_card.dart:136 shared/widgets/empty_state.dart:34 shared/widgets/loading_skeleton.dart:89 |
| 7 | `card` + gold 33% line, 6 px | near `hero` (`hero` has a lighter background) | home/widgets/first_week_card.dart:205 home/widgets/goal_reached_slot.dart:98 home/widgets/home_notice_card.dart:32 home/widgets/home_question_box.dart:29 home/widgets/referral_credit_slot.dart:48 home/widgets/today_workout_card.dart:195 home/widgets/unfinished_workout_slot.dart:101 |
| 4 | `card` + `border` line, 16 px | near `standard`: other line colour or corners | profile/screens/notification_settings_screen.dart:146 profile/widgets/badges_grid.dart:46 profile/widgets/health_sync_sheet.dart:46 shared/widgets/shareable_card.dart:38 |
| 3 | `card` + `border` line, 12 px | near `standard`: other line colour or corners | dev/dev_panel_screen.dart:661 profile/screens/rank_ladder_screen.dart:322 profile/widgets/rank_service_record_sheet.dart:243 |
| 2 | `card` + `line2`, 12 | near `standard`: other line colour or corners | ai_coach/widgets/log_workout_sheet.dart:487 profile/screens/photo_timeline_viewer.dart:594 |
| 2 | `bgRaise`, no line, 6 px | exact copy of `inset` | home/widgets/recent_food_logs.dart:73 train/widgets/workout_receipt_sheet.dart:64 |
| 2 | `card` + `border` line, 14 px | near `standard`: other line colour or corners | nutrition/widgets/barcode_scan_sheet.dart:453 profile/widgets/rank_service_record_sheet.dart:165 |
| 1 | `card` + `line2`, 6 | near `standard`: other line colour or corners | ai_coach/widgets/promotion_next_step.dart:37 |
| 1 | `card` + `line2`, AppRadius.sharp | near `standard`: other line colour or corners | onboarding/screens/details_screen.dart:588 |

## 5. Shared pieces that exist today

| Piece | File | Uses |
|---|---|---|
| `SheetFrame` | `shared/widgets/sheet_top_bar.dart` | 30 |
| `SheetTopBar` | `shared/widgets/sheet_top_bar.dart` | 19 |
| `ScrollWhenShort` | `shared/widgets/sheet_top_bar.dart` | 4 |
| `SheetBarHeader` | `shared/widgets/sheet_top_bar.dart` | 4 |
| `SheetHandle` | `shared/widgets/sheet_handle.dart` | 3 |
| `WardCard` | `shared/widgets/wardroom/ward_card.dart` | 86 |
| `WardButton` | `shared/widgets/wardroom/ward_button.dart` | 100 |
| `WardRailBox` | `shared/widgets/wardroom/ward_rail_box.dart` | 4 |
| `WardTwoEnds` | `shared/widgets/wardroom/ward_two_ends.dart` | 30 |
| `EmptyState` | `shared/widgets/empty_state.dart` | 8 |
| `ErrorState` | `shared/widgets/error_state.dart` | 13 |
| `HomeNoticeCard` | `features/home/widgets/home_notice_card.dart` | 4 |
| `HomeQuestionBox` | `features/home/widgets/home_question_box.dart` | 2 |

The other Wardroom primitives are listed in `lib/shared/widgets/wardroom/CLAUDE.md`.

The per-sheet table of which sheets draw the shared bar and which draw their own is `_rows` in `test/contracts/sheet_close_ratchet_test.dart`.

## 6. Files that main.dart cannot reach

File, lines, last change, and what still names it. The plan says which stay.

- core/services/hive_field_rename_migrator.dart 129 2026-05-10 | refs: docs/sot_registry.yaml lib/core/services/CLAUDE.md scripts/check_writeservice_only.dart test/safety/hive_field_rename_migrator_test.dart
- core/services/hive_key_migrator.dart 153 2026-05-10 | refs: test/safety/hive_key_migrator_test.dart test/scripts/rule_topic_files_test.dart
- features/ai_coach/widgets/context_chip.dart 31 2026-04-19 | refs: test/scripts/rule_topic_files_test.dart
- features/home/widgets/nutrition_ring.dart 52 2026-04-19 | refs: 
- features/nutrition/widgets/calorie_ring_painter.dart 54 2026-03-24 | refs: test/scripts/rule_topic_files_test.dart
- features/nutrition/widgets/food_item_tile.dart 88 2026-05-21 | refs: docs/sot_registry.yaml
- features/nutrition/widgets/hydration_ring_painter.dart 53 2026-03-24 | refs: 
- features/nutrition/widgets/macro_bar.dart 64 2026-05-21 | refs: docs/sot_registry.yaml test/contracts/two_ended_rows_guard_test.dart test/scripts/rule_topic_files_test.dart
- features/nutrition/widgets/water_tracker.dart 115 2026-05-21 | refs: docs/sot_registry.yaml test/contracts/two_ended_rows_guard_test.dart
- features/profile/widgets/baseline_grid.dart 93 2026-05-21 | refs: docs/sot_registry.yaml test/scripts/rule_topic_files_test.dart
- features/profile/widgets/menu_item.dart 69 2026-05-21 | refs: docs/sot_registry.yaml test/scripts/rule_topic_files_test.dart
- features/profile/widgets/profile_banner.dart 97 2026-06-07 | refs: docs/sot_registry.yaml test/scripts/rule_topic_files_test.dart
- features/profile/widgets/rank_chip_full_width.dart 101 2026-12-26 | refs: test/contracts/count_label_one_or_many_behavioral_test.dart test/contracts/rank_widget_migration_test.dart
- features/profile/widgets/service_record_section.dart 341 2026-12-26 | refs: docs/sot_registry.yaml test/contracts/audit_2026_06_07_batch5_regression_test.dart test/contracts/count_label_one_or_many_behavioral_test.dart test/contracts/deployments_complete_writer_to_reader_test.dart test/contracts/rank_widget_migration_test.dart test/profile/profile_screen_layout_test.dart
- features/profile/widgets/stat_card.dart 50 2026-05-21 | refs: docs/sot_registry.yaml test/scripts/rule_topic_files_test.dart
- features/train/providers/video_render_provider.dart 153 2026-06-13 | refs: docs/sot_registry.yaml scripts/check_edge_function_scope.dart test/contracts/delete_account_fresh_token_test.dart test/contracts/retired_edge_functions_test.dart test/contracts/signed_out_provider_rebuild_behavioral_test.dart test/scripts/rule_topic_files_test.dart
- features/train/widgets/day_card.dart 122 2026-12-26 | refs: docs/sot_registry.yaml test/contracts/athlete_state_registry_test.dart test/contracts/day_of_week_canon_writer_to_reader_test.dart test/contracts/exercise_media_viewer_routing_test.dart test/contracts/exercise_plate_badge_sites_test.dart test/contracts/low_food_days_writer_to_reader_test.dart test/contracts/start_button_inventory_test.dart test/scripts/rule_topic_files_test.dart
- features/train/widgets/exercise_sparkline.dart 127 2026-05-21 | refs: docs/sot_registry.yaml
- features/train/widgets/expandable_day_card.dart 291 2026-12-26 | refs: test/contracts/day_of_week_canon_writer_to_reader_test.dart test/contracts/exercise_media_viewer_routing_test.dart test/contracts/exercise_plate_badge_sites_test.dart
- features/train/widgets/muscle_recovery_map.dart 127 2026-05-21 | refs: docs/sot_registry.yaml test/scripts/rule_topic_files_test.dart
- features/train/widgets/rest_timer.dart 87 2026-04-20 | refs: test/scripts/rule_topic_files_test.dart
- features/train/widgets/rest_timer_modal.dart 175 2026-06-07 | refs: docs/sot_registry.yaml test/scripts/rule_topic_files_test.dart
- features/train/widgets/today_workout_card.dart 89 2026-12-26 | refs: docs/sot_registry.yaml test/contracts/active_workout_resume_guard_behavioral_test.dart test/contracts/audit_2026_06_07_batch5_regression_test.dart test/contracts/first_month_share_card_behavioral_test.dart test/contracts/start_button_inventory_test.dart test/core/app_fonts_test.dart test/home/first_week_card_test.dart test/widgets/first_month_small_fixes_test.dart test/widgets/today_workout_card_macro_column_test.dart test/widgets/today_workout_card_next_session_test.dart test/widgets/today_workout_card_view_card_button_test.dart test/widgets/ward_whole_words_test.dart
- shared/widgets/animated_counter.dart 31 2026-03-24 | refs: 
- shared/widgets/app_logo.dart 47 2026-05-04 | refs: 
- shared/widgets/compact_achievements_row.dart 88 2026-04-12 | refs: test/compact_achievements_row_test.dart
- shared/widgets/pro_locked_overlay.dart 199 2026-11-26 | refs: docs/sot_registry.yaml test/contracts/purchase_literal_inventory_test.dart test/contracts/purchase_surfaces_mode_none_test.dart
- shared/widgets/video_share_button.dart 160 2026-03-28 | refs: test/contracts/progress_photos_not_exported_test.dart
