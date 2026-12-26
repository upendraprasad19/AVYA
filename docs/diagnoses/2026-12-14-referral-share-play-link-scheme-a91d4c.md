---
bug_id: a91d4c
date: 2026-12-14
batch: referral-share-play-link (founder re-check of PR 514)
status: fixed
tier: s_fix
blast_radius: feature
related_bugs: [7e3b9d, f2d7b8]
recurrence: "Second fix for the symptom of 7e3b9d, whose cause was incomplete: that doc blamed the share-sheet route, and its fix (WhatsApp's own link) carried the same text and failed the same way. f2d7b8 is unrelated (wrong package id)."
symptom: |
  Founder, 2026-12-14, iPhone, after PR 514: the new "Share on WhatsApp" button still delivered only the Play link. Five test links opened on the same iPhone (api.whatsapp.com/send?text=...) then measured it: plain text arrived whole; short text plus https://play.google.com/store/apps/details?id=... arrived as the link alone; the full new message with that link arrived as the link alone; the same short text with play.google.com/store/apps/details?id=... (no scheme) arrived whole and tappable; short text plus https://icanbefitter.com arrived whole.
concept: referral_invite_message
sot_registry_entry: not_applicable
writers: 
  - { file: lib/features/profile/screens/invite_friends_sheet.dart, method_or_widget: "_playStore (now referralPlayLink) is the link referralInviteMessage puts in the text, for _share and _shareOnWhatsApp alike", line: 183 }
readers: 
  - { file: lib/features/profile/screens/invite_friends_sheet.dart, method_or_widget: "referralWhatsAppUri builds the address WhatsApp reads; the reader that drops the text is WhatsApp for iPhone, outside the repo", line: 583 }
hive_key_prefix: not_applicable
hive_key_formula: "unchanged"
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/contracts/referral_invite_message_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Not applicable: nothing is stored; the message is built from the code already on screen."
forbidden_patterns_checked: 
  - { pattern: "https://play.google.com/store/apps", absent: true, scope: "lib/features/profile/screens/invite_friends_sheet.dart" }
proposed_fix: |
  WhatsApp for iPhone reduces a text to its link when the text holds the Play listing WITH its scheme, on the share-sheet route and on its own link alike (measured above; why it does so is not known, and another https link did not trigger it). The invite message now carries the listing without a scheme (referralPlayLink): the text arrives whole and WhatsApp still shows the address as a link. Second defect found while measuring: the short wa.me address answers with a redirect in which each emoji of the text has become U+FFFD (curl as an iPhone, 2026-12-14); referralWhatsAppUri now uses https://api.whatsapp.com/send?text=, which serves the text unchanged. The "Share on WhatsApp" button of 7e3b9d stays as a direct route.
regression_test_planned: |
  test/contracts/referral_invite_message_test.dart: referralPlayLink equals the scheme-less listing and a message built with it holds no "://" and no "www."; the WhatsApp address starts with https://api.whatsapp.com/send?text= and round-trips the text. test/contracts/referral_unit_c_surfaces_test.dart: the text the real sheet hands the launcher holds no "://" and equals the message built with the scheme-less link. test/contracts/referral_share_play_id_test.dart still matches the listing id against Gradle.
mutation_proof: |
  Rule 21, four mutants of invite_friends_sheet.dart, each an exact-match replace asserted to hit once, none a load error (failing test names read): the scheme restored in referralPlayLink (2 red); www. put in front (2 red); the sheet given its own https literal instead of referralPlayLink (1 red, the widget test); wa.me restored (2 red). File restored and compared byte for byte.
impact_analysis: |
  One product file, client only; the message changes on every platform (the Android app shares the same text). Not verified by any test: that the share-sheet route on the iPhone ("Share My Code", WhatsApp chosen) now keeps the text (the five measurements used WhatsApp's own link), that the full message with emoji behaves like the short test text, and that apps other than WhatsApp make a scheme-less address tappable. Founder re-check.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "referralPlayLink without a scheme, referralWhatsAppUri on api.whatsapp.com; four test files green; four mutants red." }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "No read or write changed." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "Not involved." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "Not involved." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "No Edge Function changed." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: verified, evidence: "Five links measured on the founder\'s iPhone 2026-12-14 (see symptom); wa.me redirect read with curl." }
  - { tier: 12, name: "Client to server contract", status: not_applicable, evidence: "No request changed." }
---

# Referral share: WhatsApp on an iPhone drops the text when it holds the Play link with its scheme

Diagnose `7e3b9d` blamed the browser share sheet and added a button that opens WhatsApp's own link. The founder's re-check showed the same loss through that link. Five test links on the iPhone isolated the trigger: the `https://play.google.com/store/...` address inside the text. The message now carries the listing without `https://`, which arrived whole and tappable in the measurement, and the WhatsApp address moved off `wa.me`, whose redirect corrupts emoji.
