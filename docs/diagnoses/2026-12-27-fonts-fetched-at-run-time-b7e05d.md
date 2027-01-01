---
bug_id: b7e05d
date: 2026-12-27
batch: own-fonts
tier: m_fix
status: fixed
blast_radius: account
symptom: >
  At the first start the app's text changes its shape while the user reads, without a network it keeps the phone's own font, and every bold text is a smeared regular letter (OI-773).
concept: Where the app's three font families come from.
sot_registry_entry: typography_canonical_source
writers:
  - { file: lib/core/theme/typography.dart, method: "AppTypography._dmSans", line: 57 }
  - { file: pubspec.yaml, method: "fonts", line: 142 }
readers:
  - { file: lib/core/theme/app_theme.dart, method_or_widget: "AppTheme.dark", line: 18 }
hive_key_prefix: "none"
hive_key_formula: "none"
sync_methods: []
restore_methods: []
cloud_table: null
cloud_columns: []
contract_test_path: test/core/app_fonts_test.dart
related_bugs: [1f4a8b]
recurrence: >
  1f4a8b brought every DM Sans style into typography.dart; it left the package's fetching and its one weight per family. No entry of the index names either.
ist_handling: "none."
cross_account_guard: "none: no user data."
provider_invalidations: "none."
telemetry_op_types: none.
forbidden_patterns_checked: >
  Nothing under lib/ names google_fonts (Gate 37, renewed). The pickers keep Flutter's own font (responsive_picker_host_test knows the new family's name).
proposed_fix: >
  The files of the three families in assets/fonts, declared in pubspec.yaml; plain TextStyles; the licence texts on the licence page.
regression_test_planned: >
  test/core/app_fonts_test.dart, test/widgets/ward_whole_words_test.dart, test/contracts/no_raw_google_fonts_test.dart, test/contracts/responsive_picker_host_test.dart
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "the tests above; each file's own weight and slant read from it; bold measured wider than regular with the real files." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "none." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "none." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "none." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "none." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "none." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "none." }
  - { tier: 11, name: external_services, status: verified, evidence: "the app asks fonts.gstatic.com for none of its three families any more (Flutter on the web still fetches Roboto there); the files are the ones the package named, checked by their checksums." }
  - { tier: 12, name: client_to_server_contract, status: not_applicable, evidence: "none." }
impact_analysis: >
  Every text of the app. Bold text gets its real shape and is a few percent wider.
---

# Fonts fetched at run time

See the front matter and `docs/plans/own-fonts.md`.

## Breaks

On a copy, over four test files (17 tests; all green without a break). The licence break found nothing to change at first: the test then read only the path in `lib/main.dart`, not the list; it reads the list now.

| Broken | Tests red |
|---|---|
| a weight without a file | 2 |
| a file under another weight | 2 |
| an italic declared upright | 1 |
| a family by another name | 1 |
| a licence not registered | 1 |
| the gate looks for the import only | 1 |
| a word is broken again | 4 |
| shrunk always | 1 |
| its height not shrunk with it | 1 |
| its height in an IntrinsicHeight as if not shrunk | 1 |
| drawn at its full size | 1 |
| Home's card without it | 1 |
| LOG HYDRATION cut | 1 |
| one line for a session | 1 |

After the first plan review (four test files, 24 tests, green without a break):

| Broken | Tests red |
|---|---|
| a licence page without the fonts | 1 |
| one licence for all three | 1 |
| nothing registered | 1 |
| the theme's body text without a family | 1 |
| the theme's titles without a family | 1 |
| an italic face missing | 2 |
| a tap not turned with the drawing | 1 |
| its line not shrunk with it | 1 |
| its line before layout not shrunk | 1 |
| a centred title at the left | 1 |

An extra hundredth of a point of width, added against rounding, stayed green when taken out; 2,196 widths with the real letters broke no word without it, so it is gone.

After the second plan review (two test files), each one test red: two lines on Home's card; no least size; the shrinking a point too late; the size before the layout without the shrinking.

After the code review, eight in a copy (two test files, 13 tests, green without a break), each one test red: Fraunces styles that name DM Sans; the mono without its spacing; DM Sans without its weight; no tabular figures asked for; a gate that reads `lib/core` only; three lines for a session of the week; three lines on Home with large text; the cache rule on another folder. The first five and the last left everything green before.
