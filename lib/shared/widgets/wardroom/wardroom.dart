/// Wardroom shared-widget barrel.
///
/// Import this single file to get every Wardroom primitive in one line:
/// ```dart
/// import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';
/// ```
///
/// Grouped by purpose:
/// * **Shell**     — [WardFrame] (screen scaffold + grain overlay)
/// * **Header**    — [WardLetterhead] (+ [WardDivider]),
///                   [WardDispatchHeader], [WardEyebrow], [WardRule]
/// * **Surface**   — [WardCard], [WardAvatar], [WardInsightQuote]
/// * **Action**    — [WardButton], [WardChip], [WardToggle],
///                   [WardUnitToggle], [WardRadioRow]
/// * **Numeric**   — [WardBigNumber], [WardKvRow], [WardStatTile]
/// * **Meter**     — [WardBar], [WardSpark], [WardRing], [WardMultiRing]
/// * **Structure** — [WardTwoEnds], [WardGlassGrid], [WardAchievementStrip],
///                   [WardPhaseDots], [WardPhaseBlock],
///                   [WardSessionRow], [WardSessionTable],
///                   [WardCategorySidebar], [WardDashedBorder]
/// * **Badge**     — [WardSealBadge], [WardRankInsignia]
/// * **Composite** — [WardRankPill]
/// * **Glyph**     — [AnchorGlyph], [CompassRoseGlyph],
///                   [TierChevronsGlyph], [SealGlyph], [RankBarGlyph]
library;

export 'ward_achievement_strip.dart';
export 'ward_avatar.dart';
export 'ward_bar.dart';
export 'ward_big_number.dart';
export 'ward_button.dart';
export 'ward_card.dart';
export 'ward_category_sidebar.dart';
export 'ward_chip.dart';
export 'ward_dashed_border.dart';
export 'ward_dialog.dart';
export 'ward_dispatch_header.dart';
export 'ward_eyebrow.dart';
export 'ward_frame.dart';
export 'ward_freeze_badge.dart';
export 'ward_glass_grid.dart';
export 'ward_glyphs.dart';
export 'ward_insight_quote.dart';
export 'ward_kv_row.dart';
export 'ward_letterhead.dart';
export 'ward_message.dart';
export 'ward_number_input.dart';
export 'ward_phase_block.dart';
export 'ward_phase_dots.dart';
// audit-2026-05-16 E.11 — `rank_chip.dart` + `rank_insignia.dart` DELETED.
// 5 callsites migrated to `WardRankInsignia`; founder approved
// NEEDS_DECISION 1 Option A. Re-introducing either file would be a
// regression — use WardRankInsignia (+ optional `color: AppColors.textMute`
// for the "dimmed" variant) instead.
export 'ward_radio_row.dart';
export 'ward_rail_box.dart';
export 'ward_rank_insignia.dart';
export 'ward_rank_pill.dart';
export 'ward_ring.dart';
export 'ward_rule.dart';
export 'ward_seal_badge.dart';
export 'ward_session_row.dart';
export 'ward_set_chips.dart';
export 'ward_sheet.dart';
export 'ward_shrink_to_box.dart';
export 'ward_spark.dart';
export 'ward_stat_tile.dart';
export 'ward_status_strip.dart';
export 'ward_tab_header.dart';
export 'ward_title_with_badge.dart';
export 'ward_toggle.dart';
export 'ward_two_ends.dart';
export 'ward_unit_toggle.dart';
export 'ward_whole_words.dart';
