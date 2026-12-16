---
bug_id: 5d2f8a
date: 2026-12-16
batch: train-moved-mark (founder phone screenshot, Train week list)
status: fixed
tier: m_fix
blast_radius: feature
related_bugs: []
recurrence: "Not a recurrence. Grepped docs/diagnoses for the day-swap row and 7eebe2 / 3e8b5d: those moved Home's calendar mark; none covers the Train row's width budget."
symptom: |
  Founder, 2026-12-16, phone: on the Train week list, a day that was swapped (MOVED) and is also TODAY shows no workout name. The "MOVED" chip sits where the name should be. Other moved rows cut a long name ("PULL + C...").
concept: day_swap_engine
sot_registry_entry: not_applicable
writers:
  - { file: lib/features/train/widgets/day_swap_row_trailing.dart, method_or_widget: "DaySwapRowTrailing drew a WardChip('⇄ MOVED') of fixed width in the row's trailing slot", line: 64 }
readers:
  - { file: lib/features/train/screens/train/week_rows.dart, method_or_widget: "_buildCompactRow: the name is the only Expanded child of a 48 dp Row, so it receives what the fixed children (36 label, chip, 32 icon, EX, TODAY chip) leave; a 360 dp phone leaves about 9 dp (read from the founder's screenshot, real DM Mono: TODAY chip 54 dp, MOVED chip 68 dp)", line: 264 }
hive_key_prefix: not_applicable
hive_key_formula: "unchanged"
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/contracts/train_moved_mark_beside_name_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Not applicable: display only, reads the row already in daySwapWeekProvider."
forbidden_patterns_checked:
  - { pattern: "⇄ MOVED chip string in lib/", absent: true, scope: "lib/" }
proposed_fix: |
  Founder chose (mockup option 1) the same mark Home's calendar cell uses: a small gold swap_horiz icon beside the name, in place of the chip. New DaySwapMovedMark reads the row's RAW is_swapped (Home's rule, so a moved day that is DONE keeps it, founder 2026-12-16). The mark is display of past state: the kill switch disable_day_swap_train_ui does not hide it, it still hides the ⇅. The ⇅ button is exactly 32 dp (the bare IconButton measured 34) and a day that cannot move draws nothing (a reserved empty 32 dp slot tipped the real 360 dp IN PROGRESS row of train_logged_so_far_behavioral_test.dart into a 0.3 px overflow in CI, so it was removed; a row with no ⇅ has nothing to align), the EX box at least 30 dp (a FIXED 40 first made the real IN PROGRESS row overflow, B-pass finding 1) and the status box at least 78 dp, so the icons line up. The name and mark live in DaySwapNameCell: the name ellipsizes before the mark, and a cell under 24 dp draws nothing because the 20 dp mark cannot shrink (a Row would overflow). DaySwapCopy.movedTag is now unused and was KEPT on purpose: deleting it (lib/core/services/) raised the whole branch to the account tier and its plan-review record; the removal is on the OI board.
regression_test_planned: |
  test/contracts/train_moved_mark_beside_name_test.dart (the REAL DaySwapNameCell and DaySwapRowTrailing beside fixed stand-ins of real-font widths: moved + TODAY at 360 dp keeps an 80+ dp cell and the mark; moved + IN PROGRESS at 360 dp fits; at 320 dp the cell draws nothing and nothing overflows; source pin: week_rows wires DaySwapNameCell, no quoted MOVED string in lib/features/train, comments stripped). test/widgets/day_swap_row_trailing_test.dart group DaySwapMovedMark (planned, completed, never swapped, kill switch). test/widgets/week_rows_kill_switch_test.dart (slot empty with the switch on, swapped planned or completed).
mutation_proof: |
  Rule 21, three mutants, each confirmed applied (grep -c), each restored: (1) DaySwapMovedMark also hides on status == completed: 1 red (the completed-day case); (2) DaySwapNameCell.kMinNameCellWidth 24 -> 0: 2 red (the 320 dp IN PROGRESS case overflows, and the narrow-cell case); (3) the Flexible around the name removed: 1 red (the IN PROGRESS 360 dp case). Not proven: that week_rows.dart's own Row uses these boxes at these widths (the row builder is a private extension method); the layout test composes the real cell and ⇅ slot beside stand-ins, and the source pin covers the wiring for presence only.
  Font caveat (found in the B-pass): flutter test cannot load Google Fonts, so any Text renders in a wide fallback face (a "measured" TODAY chip came out 74.5 dp against 54 on the phone). The layout test therefore uses fixed real-font widths, and the IN PROGRESS chip width (about 98 dp) is an estimate from DM Mono advance widths, not a device reading.
impact_analysis: |
  Client only, Train tab. No stored value, provider, sync or server path changes. Not verified here: the real phone screen (founder device check: a day that is moved and today at 360 dp, and one that is moved and IN PROGRESS). Separate, not changed here: with the IN PROGRESS chip (about 116 dp with its chevron) the name cell is about 55 dp at 360 dp and about 14 dp at 320 dp, moved or not; that is the chip's width, an existing squeeze the founder may want to shorten the chip for.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "week_rows.dart, day_swap_row_trailing.dart; 23 targeted tests green; flutter analyze no warnings in touched files." }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "Reads schedule rows through the existing provider; no write." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "Not involved." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "Not involved." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "No Edge Function changed." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: not_applicable, evidence: "No request changed." }
---

# Train week row: the MOVED chip squeezed the workout name to nothing

The row gave every item a fixed width except the name. A day that was moved and also today needed about 278 dp of fixed items in 287 dp of row, so the name got about 9 dp and showed nothing. The chip is replaced by the small gold ⇄ Home's calendar already uses, drawn beside the name, so the name keeps its width.
